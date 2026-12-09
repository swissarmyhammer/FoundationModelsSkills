import Foundation
import FoundationModels
import FoundationModelsMetadataRegistry
import Operations
import Testing

@testable import FoundationModelsSkills

/// The explicit, named hot-reload end-to-end case (an acceptance criterion,
/// not incidental coverage).
///
/// Drives a REAL `MetadataSearcher` through `SkillSearchAgent` (never a
/// searcher mock), GPU-free via a counting `FakeEmbedder` -- mirroring
/// `FoundationModelsMetadataRegistry`'s own `HotReloadTests`/`FakeEmbedder`
/// pattern (`../FoundationModelsMetadataRegistry/Tests/FoundationModelsMetadataRegistryTests/HotReloadTests.swift`).
/// This wiring -- `SkillsRegistry.onReload` forwarded into
/// `SkillSearchAgent.update(items:)` -- is exactly the seam that is the
/// *caller's* responsibility, not something either type
/// does automatically; this test is also the one place that seam is
/// exercised end to end.
///
/// A `charlie` skill (`preload: true`, `disable-model-invocation: true`)
/// rides alongside `alpha`/`bravo` across steps 1-3, so `preloadedBodies()`
/// is genuinely exercised through an add/edit/remove -- not merely asserted
/// empty because nothing in the scenario was ever preloaded. The index has
/// each skill, thus `charlie` is in it too, and a search of the model does not
/// give it. An edit of its body does not change the text of the index.
///
/// The registry watches the root with the events that the test gives
/// (`ReloadTestSupport.GivenWatch`). Each step gives the event of its
/// changes, waits for the signal that the registry read the batch, and then
/// gives each published value to the agent (`ReloadTestSupport.SearchAgentFeed`).
/// The embed catch-up gives its own signals: `EmbedGate.waitUntilBlocked()`
/// and `MetadataSearcher.waitForEmbeddings()`. No step waits for a time.
struct HotReloadTests {
    // MARK: - The five hot-reload steps, in one deterministic scenario

    @Test
    func hotReloadEndToEndFiveStepScenario() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "alpha", in: root, descriptionSuffix: "v1")

        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        let embedGate = EmbedGate()
        let embedder = FakeEmbedder(vectorLength: 2, gate: embedGate)
        let diagnostics = Recorder<MetadataDiagnostic>()
        // `signals:` with no cosine matters beyond "this scenario never asserts
        // on cosine ranking" (already true before this change): step 1
        // deliberately closes `embedGate` around a catalog-item re-embed to
        // observe it mid-flight, and a concurrent `search` call's own cosine
        // scoring would otherwise call `embedder.embed(texts:)` a *second* time
        // for the query -- on the same gate the test's own code is still
        // awaiting the search to return before it can open. The
        // cosine signal here would self-deadlock step 1 against itself.
        let searcher = MetadataSearcher(
            items: registry.metadata().filter(\.isModelVisible),
            signals: [.bm25, .trigram],
            embedder: embedder,
            onDiagnostic: { diagnostics.record($0) }
        )
        let agent = SkillSearchAgent(searcher: searcher)
        var scenario = Scenario(
            root: root, watch: watch, feed: ReloadTestSupport.SearchAgentFeed(from: registry, to: agent))
        await watch.makeLive(root, of: registry)

        let tool = try SkillsTool.make(
            context: try SkillsToolContext(registry: registry, searchAgent: agent, mode: registry.mode))
        let schemaBefore = String(describing: tool.parameters)

        let preloadedAfterAdd = try await Self.stepOneAdd(
            scenario: &scenario, searcher: searcher, diagnostics: diagnostics, embedGate: embedGate, tool: tool)
        let preloadedAfterEdit = try await Self.stepTwoEdit(
            scenario: &scenario, searcher: searcher, embedder: embedder)
        let preloadedAfterRemove = try await Self.stepThreeRemove(scenario: &scenario, tool: tool)
        try await Self.stepFourVisibilityFlip(scenario: &scenario, tool: tool)
        try await Self.stepFivePreloadAndListing(
            registry: registry, tool: tool, schemaBefore: schemaBefore, preloadedAfterAdd: preloadedAfterAdd,
            preloadedAfterEdit: preloadedAfterEdit, preloadedAfterRemove: preloadedAfterRemove)
    }

    // MARK: - Selection tier: a scripted LanguageModel, GPU-free, post-reload

    /// Closes the other hot-reload gap distinct from the deterministic scenario
    /// above: that scenario's searcher is always `.retrieval`-mode (a
    /// `FakeEmbedder`, no model at all). This case gives the selection tier a
    /// `ScriptedLanguageModel` and drives one `.selection`-mode search before
    /// a reload and one after. The instructions of the second call must name
    /// the new skill `bravo` as a candidate. Thus `MetadataSearcher.update(items:)`
    /// rebuilt the candidate prefix of the tier on a real content change, and
    /// the tier did not use a stale prefix.
    @Test
    func selectionTierSearchesThroughAScriptedModelAfterReload() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "alpha", in: root, descriptionSuffix: "v1")

        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        let model = ScriptedLanguageModel(#"{"ids":["alpha"]}"#, #"{"ids":["bravo"]}"#)
        let searcher = MetadataSearcher(
            items: registry.metadata().filter(\.isModelVisible), mode: .selection,
            selection: SelectionConfig(model: model))
        let agent = SkillSearchAgent(searcher: searcher)
        var scenario = Scenario(
            root: root, watch: watch, feed: ReloadTestSupport.SearchAgentFeed(from: registry, to: agent))
        await watch.makeLive(root, of: registry)

        let preReloadMatches = try await agent.search(query: "anything", limit: 5)
        #expect(preReloadMatches.map(\.id) == ["alpha"])
        #expect(model.calls.count == 1)

        try ReloadTestSupport.writeSkillFile(id: "bravo", in: root, descriptionSuffix: "v1")
        try await scenario.readChanges()
        ReloadTestSupport.expectPublications(1, of: registry)

        let postReloadMatches = try await agent.search(query: "anything", limit: 5)
        #expect(postReloadMatches.map(\.id) == ["bravo"])
        #expect(model.calls.count == 2)
        let postReloadInstructions = try #require(model.calls.last?.instructions)
        #expect(
            postReloadInstructions.contains("\nid: bravo\n"),
            "a real content change must rebuild the candidate prefix of the tier")
    }

    // MARK: - Step 1: add

    /// Adds a new `SKILL.md` (plus a `preload: true` sibling, `charlie`),
    /// confirms exactly one `update(items:)` call reaches the searcher, that
    /// the new id is immediately keyword-searchable *while the async cosine
    /// catch-up is still genuinely pending* (not merely asserted before an
    /// unenforced race), and that the catch-up eventually reports
    /// `.embedCatchUp(pending:total:)`.
    ///
    /// The pending window is made deterministic by `embedGate`: closed
    /// before the write, so `FakeEmbedder.embed(texts:)` blocks the very first
    /// time the catch-up of `MetadataSearcher.update(items:)` reaches it --
    /// `EmbedGate.waitUntilBlocked()` returns when that block has genuinely
    /// started. `update(items:)` returned before, thus the keyword/trigram
    /// rebuild already happened, per `update(items:)`'s own documented
    /// ordering. This method's own search then runs while the embed is still
    /// pending. After the gate opens, `MetadataSearcher.waitForEmbeddings()`
    /// returns when the catch-up is done, thus its diagnostic is recorded.
    ///
    /// - Parameters:
    ///   - scenario: The registry, its watch, and the feed of the agent.
    ///   - searcher: The searcher of the agent, which signals the end of
    ///     the catch-up.
    ///   - diagnostics: Tallies every `MetadataDiagnostic` the searcher emits.
    ///   - embedGate: Gates `FakeEmbedder.embed(texts:)` to make the pending
    ///     window deterministic.
    ///   - tool: The fused `skills` tool to dispatch through.
    /// - Returns: `registry.preloadedBodies()`, captured right after this
    ///   step's reload settles -- `charlie`'s v1 body should already be
    ///   present.
    private static func stepOneAdd(
        scenario: inout Scenario, searcher: MetadataSearcher<SkillMetadata>,
        diagnostics: Recorder<MetadataDiagnostic>, embedGate: EmbedGate, tool: SkillsCatalogTool
    ) async throws -> String {
        let baseline = scenario.registry.reloadPublicationCount
        await embedGate.close()
        try ReloadTestSupport.writeSkillFile(id: "bravo", in: scenario.root, descriptionSuffix: "v1")
        try ReloadTestSupport.writeSkillFile(
            id: "charlie", in: scenario.root, descriptionSuffix: "v1",
            extraFrontmatter: "preload: true\ndisable-model-invocation: true\n",
            body: "Preload payload v1 for charlie.")
        try await scenario.readChanges()
        ReloadTestSupport.expectPublications(baseline + 1, of: scenario.registry)

        await embedGate.waitUntilBlocked()

        let searchAnswer = try await tool.call(
            arguments: GeneratedContent(properties: ["op": "search skills", "query": "bravo"]))
        #expect(
            SkillLineReader.ids(in: searchAnswer).contains("bravo"),
            "keyword/trigram search must succeed on a newly added item while its embed catch-up is still pending")

        // This read uses no embedder, thus the closed gate does not hold it.
        let preloadedAfterAdd = await scenario.registry.preloadedBodies()

        await embedGate.open()
        await searcher.waitForEmbeddings()

        let caughtUp = diagnostics.recorded.contains { diagnostic in
            if case .embedCatchUp(_, let total) = diagnostic { return total == 3 }
            return false
        }
        #expect(caughtUp, "expected an .embedCatchUp diagnostic covering each catalog item")

        return preloadedAfterAdd
    }

    // MARK: - Step 2: edit

    /// Edits `bravo`'s description and `charlie`'s preloaded body, confirming
    /// that only these two items re-embed, because the index has the
    /// description and the body of each skill, then re-writes `bravo` with
    /// identical content, confirming that the rebuild finds the same catalog
    /// and gives no `update(items:)` call and zero further re-embeds.
    ///
    /// `MetadataSearcher.update(items:)` returns before the re-embed, thus
    /// the step waits for `MetadataSearcher.waitForEmbeddings()` before it
    /// reads the count of the embedder.
    ///
    /// - Parameters:
    ///   - scenario: The registry, its watch, and the feed of the agent.
    ///   - searcher: The searcher of the agent, which signals the end of
    ///     the re-embed.
    ///   - embedder: The counting embedder to assert re-embed counts against.
    /// - Returns: `registry.preloadedBodies()`, captured right after this
    ///   step's reload settles -- `charlie`'s v2 body should have replaced
    ///   v1.
    private static func stepTwoEdit(
        scenario: inout Scenario, searcher: MetadataSearcher<SkillMetadata>, embedder: FakeEmbedder
    ) async throws -> String {
        let baseline = scenario.registry.reloadPublicationCount
        let countBeforeEdit = embedder.embeddedTextCount

        try ReloadTestSupport.writeSkillFile(id: "bravo", in: scenario.root, descriptionSuffix: "v2")
        try ReloadTestSupport.writeSkillFile(
            id: "charlie", in: scenario.root, descriptionSuffix: "v1",
            extraFrontmatter: "preload: true\ndisable-model-invocation: true\n",
            body: "Preload payload v2 for charlie.")
        try await scenario.readChanges()
        ReloadTestSupport.expectPublications(baseline + 1, of: scenario.registry)
        await searcher.waitForEmbeddings()
        let countAfterRealEdit = embedder.embeddedTextCount
        #expect(
            countAfterRealEdit == countBeforeEdit + 2,
            "only the item with a new description and the item with a new body should re-embed"
        )

        let preloadedAfterEdit = await scenario.registry.preloadedBodies()
        #expect(preloadedAfterEdit.contains("Preload payload v2 for charlie."))
        #expect(!preloadedAfterEdit.contains("Preload payload v1 for charlie."))

        try ReloadTestSupport.writeSkillFile(id: "bravo", in: scenario.root, descriptionSuffix: "v2")
        try await scenario.readChanges()
        ReloadTestSupport.expectPublications(baseline + 1, of: scenario.registry)
        await searcher.waitForEmbeddings()
        #expect(embedder.embeddedTextCount == countAfterRealEdit, "a no-op touch (unchanged content) must not re-embed")

        return preloadedAfterEdit
    }

    // MARK: - Step 3: remove

    /// Removes `alpha` and `charlie`, confirming `alpha`'s id disappears
    /// from `search skills` and from the query `skills` of the endpoint, that
    /// `use skill` against it draws
    /// the corrective naming the closest usable ids, and that `charlie`'s
    /// preloaded body no longer survives in `preloadedBodies()`.
    ///
    /// - Parameters:
    ///   - scenario: The registry, its watch, and the feed of the agent.
    ///   - tool: The fused `skills` tool to dispatch through.
    /// - Returns: `registry.preloadedBodies()`, captured right after this
    ///   step's reload settles -- `charlie`'s body should be entirely gone.
    private static func stepThreeRemove(scenario: inout Scenario, tool: SkillsCatalogTool) async throws -> String {
        let baseline = scenario.registry.reloadPublicationCount
        try FileManager.default.removeItem(at: scenario.root.appendingPathComponent("alpha", isDirectory: true))
        try FileManager.default.removeItem(at: scenario.root.appendingPathComponent("charlie", isDirectory: true))
        try await scenario.readChanges()
        ReloadTestSupport.expectPublications(baseline + 1, of: scenario.registry)

        let searchAnswer = try await tool.call(
            arguments: GeneratedContent(properties: ["op": "search skills", "query": "alpha"]))
        #expect(!SkillLineReader.ids(in: searchAnswer).contains("alpha"))

        let listedIDs = try await GraphQLTestSupport.reply(to: "{ skills { items { id } } }", of: tool)
            .items(at: "skills").compactMap { $0["id"] as? String }
        #expect(!listedIDs.isEmpty, "the list must still hold a skill, or the check below proves nothing")
        #expect(!listedIDs.contains("alpha"))

        let useAnswer = try await tool.call(
            arguments: GeneratedContent(properties: ["op": "use skill", "id": "alpha"]))
        #expect(useAnswer.contains("not currently usable"))
        #expect(useAnswer.contains("bravo"), "the corrective should name the closest still-usable id")

        let preloadedAfterRemove = await scenario.registry.preloadedBodies()
        #expect(
            !preloadedAfterRemove.contains("Preload payload"),
            "a removed preload: true skill's body must never survive in preloadedBodies()")

        return preloadedAfterRemove
    }

    // MARK: - Step 4: visibility flip on reload

    /// Adds `disable-model-invocation: true` to `bravo`'s frontmatter,
    /// confirming the model-visible subset forwarded to `update(items:)`
    /// shrinks -- `bravo` becomes unusable on every model-facing op even
    /// though it still exists on disk.
    ///
    /// - Parameters:
    ///   - scenario: The registry, its watch, and the feed of the agent.
    ///   - tool: The fused `skills` tool to dispatch through.
    private static func stepFourVisibilityFlip(scenario: inout Scenario, tool: SkillsCatalogTool) async throws {
        let baseline = scenario.registry.reloadPublicationCount
        try ReloadTestSupport.writeSkillFile(
            id: "bravo", in: scenario.root, descriptionSuffix: "v2",
            extraFrontmatter: "disable-model-invocation: true\n")
        try await scenario.readChanges()
        ReloadTestSupport.expectPublications(baseline + 1, of: scenario.registry)

        let searchAnswer = try await tool.call(
            arguments: GeneratedContent(properties: ["op": "search skills", "query": "bravo"]))
        #expect(!SkillLineReader.ids(in: searchAnswer).contains("bravo"))

        let useAnswer = try await tool.call(
            arguments: GeneratedContent(properties: ["op": "use skill", "id": "bravo"]))
        #expect(useAnswer.contains("not currently usable"))
    }

    // MARK: - Step 5: preload + listing refresh, schema stability

    /// Confirms `preloadedBodies()` and `commandListing()` both reflect the
    /// scenario's cumulative changes, that `preloadedBodies()` genuinely
    /// tracked `charlie`'s add/edit/remove across steps 1-3 (not merely
    /// empty because nothing was ever preloaded), and that the fused tool's
    /// schema is byte-identical to what it was before any of the four
    /// preceding steps ran -- the schema, with its plain string `id` field,
    /// is fixed when the tool is made, and a hot reload never changes it.
    ///
    /// - Parameters:
    ///   - registry: The registry under test.
    ///   - tool: The fused `skills` tool the schema is read from.
    ///   - schemaBefore: The tool's schema description captured before step 1.
    ///   - preloadedAfterAdd: `registry.preloadedBodies()`, captured right
    ///     after step 1's reload settled.
    ///   - preloadedAfterEdit: `registry.preloadedBodies()`, captured right
    ///     after step 2's reload settled.
    ///   - preloadedAfterRemove: `registry.preloadedBodies()`, captured
    ///     right after step 3's reload settled.
    private static func stepFivePreloadAndListing(
        registry: SkillsRegistry, tool: SkillsCatalogTool, schemaBefore: String,
        preloadedAfterAdd: String, preloadedAfterEdit: String, preloadedAfterRemove: String
    ) async throws {
        // `bravo` is now `disable-model-invocation: true` -- user-invocable
        // but not model-visible -- so it still appears on the user-facing
        // `commandListing()`. `alpha` was removed in step 3 and must appear
        // nowhere.
        let listing = registry.commandListing()
        #expect(listing.contains { $0.id == "bravo" })
        #expect(!listing.contains { $0.id == "alpha" })

        // The preload half, actually exercised: each snapshot below was
        // captured right after its own step's reload settled, proving
        // `preloadedBodies()` tracked `charlie`'s add, then edit, then
        // removal -- not merely that it's empty because nothing in the
        // scenario was ever preloaded.
        #expect(preloadedAfterAdd.contains("Preload payload v1 for charlie."))
        #expect(preloadedAfterEdit.contains("Preload payload v2 for charlie."))
        #expect(!preloadedAfterEdit.contains("Preload payload v1 for charlie."))
        #expect(!preloadedAfterRemove.contains("Preload payload"))

        let preloaded = await registry.preloadedBodies()
        #expect(!preloaded.contains("alpha"), "a removed skill's body must never survive in preloadedBodies()")
        #expect(
            !preloaded.contains("Preload payload"),
            "the removed preload: true skill must not reappear by the end of the scenario")

        let schemaAfter = String(describing: tool.parameters)
        #expect(schemaAfter == schemaBefore, "a hot reload must never change the fused tool's schema")
    }

    // MARK: - The scenario

    /// The watched root of a scenario, the watch that gives its events, and
    /// the feed that gives each `onReload` value of the registry to the
    /// search agent -- the wiring a real host is responsible for, exercised
    /// here end to end.
    private struct Scenario {
        /// The watched temp root.
        let root: URL

        /// The watch of `root`, with the events that the test gives.
        let watch: ReloadTestSupport.GivenWatch

        /// Gives each `onReload` value of the registry to the agent.
        var feed: ReloadTestSupport.SearchAgentFeed

        /// The registry under test.
        var registry: SkillsRegistry { feed.registry }

        /// Gives the event of the changes below `root`, waits until the
        /// registry read the batch, and gives each value that the rebuild
        /// published to the agent. When the call returns, the agent has the
        /// new catalog.
        ///
        /// - Throws: A failure of `#require` when the stream of the registry
        ///   ended.
        mutating func readChanges() async throws {
            await watch.read(changeAt: root, of: registry)
            try await feed.forwardEachPublication()
        }
    }
}
