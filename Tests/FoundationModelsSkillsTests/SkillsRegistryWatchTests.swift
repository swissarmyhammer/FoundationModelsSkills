import DotfolderWatchTestSupport
import Foundation
import FoundationModelsExtras
import InMemoryTracing
import Testing

@testable import FoundationModelsSkills

/// The folder watch of a registry, with the changes that the test gives
/// (`GivenDotfolderEvents`) and no real FSEvents stream, debounce or time.
///
/// The registry reads its catalog first, then starts the watch. The proof
/// of a layer (`.live`) gives a change that reads the whole layer, thus a
/// change in the time between the read and the start of the watch is in the
/// catalog. Each change gives exactly one rebuild.
struct SkillsRegistryWatchTests {
    /// A layer root, a registry that watches it with fake events, and the
    /// tracer that counts its rebuilds.
    private struct Fixture {
        /// The temporary folder of the test, which `remove()` deletes.
        let parent: URL
        let root: URL
        let watch = ReloadTestSupport.GivenWatch()
        let tracer = InMemoryTracer()
        let registry: SkillsRegistry

        /// The changes of the test.
        var events: GivenDotfolderEvents {
            watch.events
        }

        /// Makes the fixture.
        ///
        /// - Parameters:
        ///   - skillIDs: The skills to write into the root before the
        ///     registry reads it.
        ///   - rootComponents: The path of the root below the temporary
        ///     folder. With components, the root does not exist until
        ///     `makeRoot(withSkill:)`. The default is the temporary folder.
        init(skillIDs: [String], rootComponents: [String] = []) throws {
            parent = try WatcherTestSupport.makeTempDirectory()
            root = rootComponents.reduce(parent) { url, component in
                url.appendingPathComponent(component, isDirectory: true)
            }
            for id in skillIDs {
                try ReloadTestSupport.writeSkillFile(id: id, in: root)
            }
            registry = SkillsRegistry(
                layers: [DotfolderStack.Layer(source: .project, root: root)], mode: .open, policy: RenderPolicy(),
                watch: .service(watch.service), telemetry: SkillsTracing.Telemetry(tracer: tracer))
        }

        /// Makes the watch of the root live, and returns when the registry
        /// read each change that the proof gave: a proof can give two
        /// changes, and a later read of a change must not get the second one.
        func makeLive() async {
            await watch.makeLive(of: registry)
        }

        /// Makes the root with one skill in one step, and sends its creation.
        func makeRoot(withSkill id: String) throws {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try ReloadTestSupport.writeSkillFile(id: id, in: root)
            events.sendCreation(ofLayerRoot: root)
        }

        /// The number of rebuilds: the catalog-load spans less the one of
        /// the read at construction.
        var rebuildCount: Int {
            tracer.finishedSpans.filter { $0.operationName == SkillsTracing.SpanName.catalogLoad }.count - 1
        }

        func remove() {
            try? FileManager.default.removeItem(at: parent)
        }
    }

    /// A skill that is written after the first read and before the watch is
    /// live is in the catalog when the watch is live, with no other event.
    ///
    /// A second skill, with its own event, comes after. Thus a registry that
    /// does not read again on the `.live` batch publishes the two skills
    /// together, and the test fails with no wait for a time.
    @Test func aSkillWrittenBeforeTheWatchIsLiveIsInTheCatalog() async throws {
        let fixture = try Fixture(skillIDs: ["first"])
        defer { fixture.remove() }
        var published = fixture.registry.onReload.makeAsyncIterator()

        try ReloadTestSupport.writeSkillFile(id: "in-the-window", in: fixture.root)
        await fixture.makeLive()
        let atLive = try #require(await published.next())

        try ReloadTestSupport.writeSkillFile(id: "after", in: fixture.root)
        fixture.events.sendChange(ofLayerRoot: fixture.root, relativePaths: ["after"])
        let afterChange = try #require(await published.next())

        #expect(atLive.map(\.id).sorted() == ["first", "in-the-window"])
        #expect(afterChange.map(\.id).sorted() == ["after", "first", "in-the-window"])
        #expect(Array(await fixture.registry.watchStates.values) == [DotfolderWatchState.live])
    }

    /// Each change gives exactly one rebuild: a change of a file deep in a
    /// skill folder, and a change of the edit of a skill. The rebuilds that
    /// the proof gave are counted before the first of these changes.
    ///
    /// A reference file is not part of the catalog, thus its rebuild finds
    /// the same catalog and publishes nothing. The test waits for the signal
    /// of each change (`watchBatchesRead`) before it writes the next change,
    /// thus no rebuild reads a later change.
    @Test func eachBatchGivesExactlyOneRebuild() async throws {
        let fixture = try Fixture(skillIDs: ["deep-skill"])
        defer { fixture.remove() }
        let references = fixture.root.appendingPathComponent("deep-skill/references", isDirectory: true)
        try FileManager.default.createDirectory(at: references, withIntermediateDirectories: true)
        var published = fixture.registry.onReload.makeAsyncIterator()

        await fixture.makeLive()
        var batches = fixture.registry.watchBatchesRead.makeAsyncIterator()
        let afterLive = fixture.rebuildCount
        let notes = references.appendingPathComponent("notes.md")
        try "Reference text.\n".write(to: notes, atomically: true, encoding: .utf8)
        fixture.events.sendChange(ofLayerRoot: fixture.root, relativePaths: ["deep-skill/references/notes.md"])
        _ = await batches.next()
        let afterNotes = fixture.rebuildCount
        try ReloadTestSupport.writeSkillFile(id: "deep-skill", in: fixture.root, descriptionSuffix: "edited")
        fixture.events.sendChange(ofLayerRoot: fixture.root, relativePaths: ["deep-skill/SKILL.md"])
        _ = await batches.next()
        let edited = try #require(await published.next())

        #expect([afterNotes, fixture.rebuildCount] as [Int] == [afterLive + 1, afterLive + 2])
        #expect(edited.first?.description.contains("edited") == true)
    }

    // MARK: - A layer root that does not exist yet

    /// The path of a layer root that does not exist yet, two levels below
    /// the temporary folder.
    private static let missingRootComponents = ["project", ".skills"]

    /// A layer root that does not exist when the registry starts, and that
    /// is made later with a skill in one step, gives that skill.
    @Test func aMissingRootThatIsMadeLaterGivesItsSkills() async throws {
        let fixture = try Fixture(skillIDs: [], rootComponents: Self.missingRootComponents)
        defer { fixture.remove() }
        var published = fixture.registry.onReload.makeAsyncIterator()
        #expect(fixture.registry.metadata().isEmpty)

        await fixture.registry.awaitWatchStart()
        try fixture.makeRoot(withSkill: "late")
        let appeared = try #require(await published.next())

        #expect(appeared.map(\.id) == ["late"])
    }

    /// A layer root that is removed gives an empty catalog, and the same
    /// root made again gives its new skill.
    @Test func aRootThatIsRemovedAndMadeAgainIsWatchedAgain() async throws {
        let fixture = try Fixture(skillIDs: [], rootComponents: Self.missingRootComponents)
        defer { fixture.remove() }
        var published = fixture.registry.onReload.makeAsyncIterator()

        await fixture.registry.awaitWatchStart()
        try fixture.makeRoot(withSkill: "first")
        let made = try #require(await published.next())
        try FileManager.default.removeItem(at: fixture.root)
        fixture.events.sendChange(ofLayerRoot: fixture.root, relativePaths: [""])
        let removed = try #require(await published.next())
        try fixture.makeRoot(withSkill: "second")
        let madeAgain = try #require(await published.next())

        #expect(made.map(\.id) == ["first"])
        #expect(removed.isEmpty)
        #expect(madeAgain.map(\.id) == ["second"])
    }

    /// A registry with no watch service starts no watch, and has no watch
    /// state.
    @Test func aRegistryWithNoWatchServiceHasNoWatchState() async throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let registry = SkillsRegistry(roots: [root], mode: .open, watch: .none)

        #expect(await registry.watchStates.isEmpty)
        #expect(!registry.isFollowingChanges)
    }

    /// A watch that cannot start names each layer root with the text of the
    /// failure, and the catalog still loads. A watch that runs, and a
    /// registry with no watch, have no failure.
    @Test func aWatchThatCannotStartNamesEachRootInWatchFailures() async throws {
        let roots = try (0..<2).map { _ in try WatcherTestSupport.makeTempDirectory() }
        defer { LayerFixtureSupport.removeDirectories(roots) }
        try ReloadTestSupport.writeSkillFile(id: "still-loaded", in: roots[0])
        let refusing = ReloadTestSupport.GivenWatch()
        refusing.events.refuseStreamStarts()
        let running = ReloadTestSupport.GivenWatch()

        let failed = SkillsRegistry(roots: roots, mode: .open, watch: .service(refusing.service))
        let live = SkillsRegistry(roots: roots, mode: .open, watch: .service(running.service))
        let unwatched = SkillsRegistry(roots: roots, mode: .open, watch: .none)
        await failed.awaitWatchStart()
        await running.makeLive(of: live)

        let failures = await failed.watchFailures
        #expect(failures.map(\.folder.path) == roots.map(\.path).sorted())
        #expect(failures.allSatisfy { !$0.reason.isEmpty })
        #expect(failed.metadata().map(\.id) == ["still-loaded"])
        #expect(await live.watchFailures.isEmpty)
        #expect(await unwatched.watchFailures.isEmpty)
    }

    /// The watch of N roots is ONE watch of the stack of the roots: the
    /// stream starts one time, not one time for each root.
    @Test
    func theWatchOfThreeRootsStartsTheStreamOneTime() async throws {
        let roots = try (0..<3).map { _ in try HotReloadTestSupport.makeTempDirectory() }
        defer { LayerFixtureSupport.removeDirectories(roots) }
        for (index, root) in roots.enumerated() {
            try ReloadTestSupport.writeSkillFile(id: "skill-\(index)", in: root)
        }
        let watch = ReloadTestSupport.GivenWatch()

        let registry = SkillsRegistry(roots: roots, mode: .open, watch: .service(watch.service))
        await watch.makeLive(of: registry)

        #expect(watch.events.streamStartCount == 1)
        #expect(roots.allSatisfy { watch.events.newestStreamWatches(layerRoot: $0) })
    }
}
