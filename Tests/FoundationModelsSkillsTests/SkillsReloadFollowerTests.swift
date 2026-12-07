import Foundation
import FoundationModels
import FoundationModelsMetadataRegistry
import Operations
import Testing

@testable import FoundationModelsSkills

/// Tests for `SkillsReloadFollower` and the `followReloads:` parameter the
/// three `SkillsTool` factories carry.
///
/// `HotReloadTests` drives the same reload seam with the host loop written
/// out by hand, because that is what a host had to write before this
/// follower existed. This suite drives the seam with no host loop at all:
/// the tool comes out of a factory, a skill file lands on disk, and the
/// tool's own `search skills` answer is the whole proof.
///
/// Every case is GPU-free. No case builds an embedder or a session, thus the
/// searcher every case reads runs keyword retrieval only.
struct SkillsReloadFollowerTests {
    // MARK: - Constants

    /// How long a case waits for a watcher-driven reload to reach the
    /// assembled tool. Generous against the 200 ms grouping latency of
    /// `ReloadTestSupport.folderWatcher`, thus scheduler and filesystem-event jitter never fails a
    /// case (mirrors `HotReloadTests.expectedSignalTimeout`).
    private static let reloadTimeout: Duration = .seconds(10)

    /// The skill every case writes into its temporary root before it builds
    /// a tool, thus no case ever assembles over an empty catalog.
    private static let seededSkillID = "alpha"

    /// The skill the reload cases add or remove after the tool is built.
    private static let reloadedSkillID = "bravo"

    // MARK: - A skill added after the tool was built

    @Test(.timeLimit(.minutes(1)))
    func theFactoryToolFindsASkillWrittenAfterTheToolWasBuilt() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: Self.seededSkillID, in: root)

        let tool = try await SkillsTool.make(registry: SkillsRegistry(roots: [root], mode: .open, folderWatcher: ReloadTestSupport.folderWatcher))
        try ReloadTestSupport.writeSkillFile(id: Self.reloadedSkillID, in: root)

        let answer = try await Self.searchOnceReloaded(through: tool, query: Self.reloadedSkillID) {
            Self.lists(Self.reloadedSkillID, in: $0)
        }

        #expect(
            Self.lists(Self.reloadedSkillID, in: answer),
            "the factory must follow the registry's reloads itself, with no host loop between")
    }

    // MARK: - A skill whose directory is removed

    @Test(.timeLimit(.minutes(1)))
    func theFactoryToolDropsASkillWhoseDirectoryIsRemoved() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: Self.seededSkillID, in: root)
        try ReloadTestSupport.writeSkillFile(id: Self.reloadedSkillID, in: root)

        let tool = try await SkillsTool.make(registry: SkillsRegistry(roots: [root], mode: .open, folderWatcher: ReloadTestSupport.folderWatcher))
        let seeded = try await Self.searchText(through: tool, query: Self.reloadedSkillID)
        #expect(
            Self.lists(Self.reloadedSkillID, in: seeded),
            "the seeded catalog must carry the skill this case removes, or the case proves nothing")

        try FileManager.default.removeItem(
            at: root.appendingPathComponent(Self.reloadedSkillID, isDirectory: true))

        let answer = try await Self.searchOnceReloaded(through: tool, query: Self.reloadedSkillID) {
            !Self.lists(Self.reloadedSkillID, in: $0)
        }

        #expect(!Self.lists(Self.reloadedSkillID, in: answer))
    }

    // MARK: - Which registry gets a follower

    @Test func theFollowerStandsOnARegistryThatDoesNotWatch() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: Self.seededSkillID, in: root)

        let unwatched = try await Self.makeContext(registry: SkillsRegistry(roots: [root], mode: .open, folderWatcher: nil))

        #expect(unwatched.reloadFollower != nil, "reload() rebuilds a registry that does not watch")
    }

    @Test func askingForNoFollowedReloadsLeavesTheFollowerNil() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: Self.seededSkillID, in: root)

        let context = try await Self.makeContext(
            registry: SkillsRegistry(roots: [root], mode: .open, folderWatcher: ReloadTestSupport.folderWatcher), followReloads: false)

        #expect(context.reloadFollower == nil, "a host that pumps the stream itself must get no follower")
    }

    // MARK: - The forwarding task stops with its follower

    /// Shows that no forwarding task outlives its follower.
    ///
    /// The end of the forwarding task ends the reload stream, and the stream
    /// tells it with `onTermination`. The case drops its last reference and
    /// waits for that signal.
    ///
    /// A forwarding task that captured `self` would keep its follower alive
    /// for ever, `deinit` would never run, and the signal would never come.
    /// The time limit then fails this case.
    @Test(.timeLimit(.minutes(1)))
    func releasingTheLastReferenceStopsTheForwardingTask() async throws {
        let agent = SkillSearchAgent(searcher: MetadataSearcher<SkillMetadata>(items: [], mode: .retrieval))
        let (reloads, publish) = AsyncStream.makeStream(of: [SkillMetadata].self)
        let (termination, terminate) = AsyncStream.makeStream(of: Never.self)
        publish.onTermination = { _ in terminate.finish() }

        do {
            let follower = SkillsReloadFollower(reloads: reloads, agent: agent)
            publish.yield([
                SkillMetadata(id: Self.reloadedSkillID, description: "Does bravo.", isModelVisible: true)
            ])
            let matches = await ReloadTestSupport.poll(
                { (try? await agent.search(query: Self.reloadedSkillID, limit: 1)) ?? [] },
                until: { !$0.isEmpty }, timeout: Self.reloadTimeout)
            #expect(
                matches.map(\.id) == [Self.reloadedSkillID],
                "the forwarding task must forward while its follower lives")
            withExtendedLifetime(follower) {}
        }

        for await _ in termination {}
        guard case .terminated = publish.yield([]) else {
            Issue.record("a released follower must take no further reload")
            return
        }
    }

    // MARK: - Assembly

    /// Assembles a `SkillsToolContext` the way every `SkillsTool` factory
    /// does, with the retrieval tier and no embedder.
    ///
    /// - Parameters:
    ///   - registry: The registry the assembled context wraps.
    ///   - followReloads: Whether the assembly builds a follower. Defaults
    ///     to `true`, the factories' own default.
    /// - Returns: The assembled context.
    /// - Throws: Whatever `SkillsTool.makeContext` throws for the mode of
    ///   `registry`.
    private static func makeContext(
        registry: SkillsRegistry, followReloads: Bool = true
    ) async throws -> SkillsToolContext {
        try await SkillsTool.makeContext(
            registry: registry,
            mode: .retrieval,
            embedder: nil,
            selection: nil,
            followReloads: followReloads,
            visibilityPredicate: { $0.isModelVisible },
            sandboxProbe: .fixed(false))
    }

    // MARK: - Dispatch

    /// Dispatches one `search skills` operation through `tool`.
    ///
    /// - Parameters:
    ///   - tool: The assembled `skills` tool to dispatch through.
    ///   - query: The search query.
    /// - Returns: The plain text answer of the operation.
    /// - Throws: Whatever `OperationTool.call(arguments:)` throws.
    private static func searchText(
        through tool: SkillsCatalogTool, query: String
    ) async throws -> String {
        try await tool.call(arguments: GeneratedContent(properties: ["op": "search skills", "query": query]))
    }

    /// Dispatches `search skills` until its answer satisfies `isSatisfied` or
    /// `reloadTimeout` elapses, then dispatches one final time and gives
    /// back that answer.
    ///
    /// The final dispatch is the one the caller asserts on, and it lets a
    /// dispatch failure reach the caller instead of reading as a reload that
    /// never landed.
    ///
    /// - Parameters:
    ///   - tool: The assembled `skills` tool to dispatch through.
    ///   - query: The search query.
    ///   - isSatisfied: Whether an answer shows the awaited reload landed.
    /// - Returns: The final answer.
    /// - Throws: Whatever `OperationTool.call(arguments:)` throws.
    private static func searchOnceReloaded(
        through tool: SkillsCatalogTool, query: String, until isSatisfied: (String) -> Bool
    ) async throws -> String {
        _ = await ReloadTestSupport.poll(
            { (try? await Self.searchText(through: tool, query: query)) ?? "" },
            until: isSatisfied,
            timeout: Self.reloadTimeout)
        return try await Self.searchText(through: tool, query: query)
    }

    /// Tells whether a plain `search skills` answer lists the skill `id`.
    ///
    /// The check reads the skill lines of the answer. Thus text elsewhere in
    /// the answer, for example the query in the heading, never counts as a
    /// match.
    ///
    /// - Parameters:
    ///   - id: The skill id to look for.
    ///   - answer: The plain text of one `search skills` answer.
    /// - Returns: `true` when a skill line of `answer` has the id `id`.
    private static func lists(_ id: String, in answer: String) -> Bool {
        SkillLineReader.ids(in: answer).contains(id)
    }
}
