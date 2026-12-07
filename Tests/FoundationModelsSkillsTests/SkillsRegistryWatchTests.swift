import FolderWatch
import FolderWatchTestSupport
import Foundation
import FoundationModelsExtras
import InMemoryTracing
import Testing

@testable import FoundationModelsSkills

/// The folder watch of a registry, with the events that the test gives
/// (`GivenFolderEvents`) and no real FSEvents stream, debounce or time.
///
/// The registry reads its catalog first, then starts the watch. The first
/// batch of a root that FSEvents proves (`.live`) reads the catalog again,
/// thus a change in the time between the read and the start of the watch is
/// in the catalog. Each batch gives exactly one rebuild.
struct SkillsRegistryWatchTests {
    /// A root with one skill, a registry that watches it with fake events,
    /// and the tracer that counts its rebuilds.
    private struct Fixture {
        let root: URL
        let events = GivenFolderEvents()
        let tracer = InMemoryTracer()
        let registry: SkillsRegistry

        init(skillIDs: [String]) throws {
            root = try WatcherTestSupport.makeTempDirectory()
            for id in skillIDs {
                try ReloadTestSupport.writeSkillFile(id: id, in: root)
            }
            let watcher = FolderWatcher(
                events: events, groupingLatency: SkillsRegistry.defaultGroupingLatency, clock: GivenClock())
            registry = SkillsRegistry(
                layers: [DotfolderStack.Layer(source: .project, root: root)], mode: .open, policy: RenderPolicy(),
                folderWatcher: watcher, telemetry: SkillsTracing.Telemetry(tracer: tracer))
        }

        /// Makes the watch of the root live: waits for the marker of the
        /// watcher, and gives its event.
        func makeLive() async {
            _ = await events.nextMarker()
            events.give(markerOf: root)
        }

        /// The number of rebuilds: the catalog-load spans less the one of
        /// the read at construction.
        var rebuildCount: Int {
            tracer.finishedSpans.filter { $0.operationName == SkillsTracing.SpanName.catalogLoad }.count - 1
        }

        func remove() {
            try? FileManager.default.removeItem(at: root)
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
        fixture.events.give(changeAt: fixture.root.appendingPathComponent("after"))
        let afterChange = try #require(await published.next())

        #expect(atLive.map(\.id).sorted() == ["first", "in-the-window"])
        #expect(afterChange.map(\.id).sorted() == ["after", "first", "in-the-window"])
        #expect(Array(fixture.registry.watchStates.values) == [FolderWatchState.live])
    }

    /// Each batch gives exactly one rebuild: the `.live` batch, a batch of a
    /// file deep in a skill folder, and a batch of the edit of a skill.
    ///
    /// A reference file is not part of the catalog, thus its rebuild finds
    /// the same catalog and publishes nothing. The test waits for the signal
    /// of each batch (`watchBatchesRead`) before it writes the next change,
    /// thus no rebuild reads a change of a later batch.
    @Test func eachBatchGivesExactlyOneRebuild() async throws {
        let fixture = try Fixture(skillIDs: ["deep-skill"])
        defer { fixture.remove() }
        let references = fixture.root.appendingPathComponent("deep-skill/references", isDirectory: true)
        try FileManager.default.createDirectory(at: references, withIntermediateDirectories: true)
        var batches = fixture.registry.watchBatchesRead.makeAsyncIterator()
        var published = fixture.registry.onReload.makeAsyncIterator()

        await fixture.makeLive()
        _ = await batches.next()
        let afterLive = fixture.rebuildCount
        let notes = references.appendingPathComponent("notes.md")
        try "Reference text.\n".write(to: notes, atomically: true, encoding: .utf8)
        fixture.events.give(changeAt: notes)
        _ = await batches.next()
        let afterNotes = fixture.rebuildCount
        try ReloadTestSupport.writeSkillFile(id: "deep-skill", in: fixture.root, descriptionSuffix: "edited")
        fixture.events.give(changeAt: fixture.root.appendingPathComponent("deep-skill/SKILL.md"))
        _ = await batches.next()
        let edited = try #require(await published.next())

        #expect([afterLive, afterNotes, fixture.rebuildCount] as [Int] == [1, 2, 3])
        #expect(edited.first?.description.contains("edited") == true)
    }

    // MARK: - A layer root that does not exist yet

    /// A registry over a layer root that does not exist yet, two levels
    /// below a temporary folder, with fake events.
    private struct MissingRootFixture {
        let parent: URL
        let root: URL
        let events = GivenFolderEvents()
        let registry: SkillsRegistry

        init() throws {
            parent = try WatcherTestSupport.makeTempDirectory()
            root = parent.appendingPathComponent("project/.skills", isDirectory: true)
            let watcher = FolderWatcher(
                events: events, groupingLatency: SkillsRegistry.defaultGroupingLatency, clock: GivenClock())
            registry = SkillsRegistry(
                layers: [DotfolderStack.Layer(source: .project, root: root)], mode: .open, policy: RenderPolicy(),
                folderWatcher: watcher, telemetry: SkillsTracing.Telemetry())
        }

        /// Makes the root with one skill in one step, and gives the event of
        /// its creation.
        func makeRoot(withSkill id: String) throws {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try ReloadTestSupport.writeSkillFile(id: id, in: root)
            events.give(creationOf: root)
        }

        func remove() {
            try? FileManager.default.removeItem(at: parent)
        }
    }

    /// A layer root that does not exist when the registry starts, and that
    /// is made later with a skill in one step, gives that skill.
    @Test func aMissingRootThatIsMadeLaterGivesItsSkills() async throws {
        let fixture = try MissingRootFixture()
        defer { fixture.remove() }
        var published = fixture.registry.onReload.makeAsyncIterator()
        #expect(fixture.registry.metadata().isEmpty)

        _ = await fixture.events.nextMarker()
        try fixture.makeRoot(withSkill: "late")
        let appeared = try #require(await published.next())

        #expect(appeared.map(\.id) == ["late"])
    }

    /// A layer root that is removed gives an empty catalog, and the same
    /// root made again gives its new skill.
    @Test func aRootThatIsRemovedAndMadeAgainIsWatchedAgain() async throws {
        let fixture = try MissingRootFixture()
        defer { fixture.remove() }
        var published = fixture.registry.onReload.makeAsyncIterator()

        _ = await fixture.events.nextMarker()
        try fixture.makeRoot(withSkill: "first")
        let made = try #require(await published.next())
        _ = await fixture.events.nextMarker()
        try FileManager.default.removeItem(at: fixture.root)
        fixture.events.give(removalOf: fixture.root)
        let removed = try #require(await published.next())
        _ = await fixture.events.nextMarker()
        try fixture.makeRoot(withSkill: "second")
        let madeAgain = try #require(await published.next())

        #expect(made.map(\.id) == ["first"])
        #expect(removed.isEmpty)
        #expect(madeAgain.map(\.id) == ["second"])
    }

    /// A registry with no watcher starts no watch, and has no watch state.
    @Test func aRegistryWithNoWatcherHasNoWatchState() throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let registry = SkillsRegistry(roots: [root], mode: .open)

        #expect(registry.watchStates.isEmpty)
        #expect(!registry.isFollowingChanges)
    }
}
