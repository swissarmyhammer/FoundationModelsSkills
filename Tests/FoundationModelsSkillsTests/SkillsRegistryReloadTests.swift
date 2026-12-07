import Foundation
import FoundationModelsExtras
import InMemoryTracing
import Synchronization
import Testing

@testable import FoundationModelsSkills

/// Tests for `SkillsRegistry`'s reloadable half: a registry rebuilds the
/// catalog once for each batch of its folder watch and for each `reload()`,
/// the rebuild swaps the catalog atomically so a concurrent reader never
/// observes a half-built catalog, `onReload` publishes the refreshed
/// `[SkillMetadata]` exactly once per rebuild that changes the catalog,
/// `folderWatcher: nil` performs no watching at all, and the watcher's
/// lifecycle is owned by the registry -- stopped once the registry (and
/// every copy of it) is deinitialized.
///
/// A registry that watches gets a watcher over the events that the test
/// gives (`ReloadTestSupport.GivenWatch`). The test gives the event of each
/// change and waits for the signal that the registry read its batch. The
/// count of the publications (`ReloadTestSupport.expectPublications`) is
/// then final. No test waits for a time.
struct SkillsRegistryReloadTests {
    // MARK: - Editing triggers exactly one rebuild and one onReload publication

    @Test func editingASkillFileTriggersExactlyOneRebuildAndOneOnReloadPublicationWithRefreshedMetadata()
        async throws
    {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "editable-skill", in: root, descriptionSuffix: "before edit")

        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        await watch.makeLive(root, of: registry)

        var published = registry.onReload.makeAsyncIterator()
        try ReloadTestSupport.writeSkillFile(id: "editable-skill", in: root, descriptionSuffix: "after edit")
        await watch.read(changeAt: root, of: registry)
        ReloadTestSupport.expectPublications(1, of: registry)

        let latest = try #require(await published.next())
        let entry = try #require(latest.first { $0.id == "editable-skill" })
        #expect(entry.description.contains("after edit"))
        #expect(!entry.description.contains("before edit"))
    }

    // MARK: - Reload refreshes preloadedBodies() and diagnostics

    /// Closes a coverage gap distinct from every other test in this file:
    /// none of them ever asserts on `preloadedBodies()` or `diagnostics`
    /// after a reload, only on `metadata()`/`commandListing()`/`call(id:
    /// arguments:)`. Drives a `preload: true` skill through an edit (content
    /// change) and confirms `preloadedBodies()` tracks it, then introduces an
    /// unrelated broken sibling (missing `description:`) and confirms
    /// `diagnostics` reflects the new generation -- without disturbing the
    /// still-valid preloaded skill -- then removes the preloaded skill and
    /// confirms its body is gone.
    @Test func reloadRefreshesPreloadedBodiesAndDiagnostics() async throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(
            id: "preload-skill", in: root, extraFrontmatter: "preload: true\n", body: "Preload body v1.")

        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        #expect(await registry.preloadedBodies().contains("Preload body v1."))
        #expect(registry.diagnostics.isEmpty)
        await watch.makeLive(root, of: registry)

        // Edit: preloadedBodies() picks up the new content, not the old.
        try ReloadTestSupport.writeSkillFile(
            id: "preload-skill", in: root, extraFrontmatter: "preload: true\n", body: "Preload body v2.")
        await watch.read(changeAt: root, of: registry)
        ReloadTestSupport.expectPublications(1, of: registry)
        #expect(await registry.preloadedBodies().contains("Preload body v2."))
        #expect(!(await registry.preloadedBodies().contains("Preload body v1.")))
        #expect(registry.diagnostics.isEmpty, "a well-formed preloaded skill's reload must raise no diagnostics")

        // Introduce a broken sibling (no `description:`) alongside the
        // preloaded skill: diagnostics must reflect the new generation, and
        // the unrelated preloaded skill's own body must be untouched.
        try Self.writeSkillFileMissingDescription(id: "broken-skill", in: root)
        await watch.read(changeAt: root, of: registry)
        ReloadTestSupport.expectPublications(2, of: registry)
        #expect(registry.diagnostics.contains { $0.skillID == "broken-skill" })
        #expect(
            await registry.preloadedBodies().contains("Preload body v2."),
            "an unrelated broken sibling must not disturb the preloaded skill's own body")

        // Remove: preloadedBodies() drops it entirely.
        try FileManager.default.removeItem(at: root.appendingPathComponent("preload-skill", isDirectory: true))
        await watch.read(changeAt: root, of: registry)
        ReloadTestSupport.expectPublications(3, of: registry)
        #expect(!(await registry.preloadedBodies().contains("Preload body")))
    }

    /// Distinct from `reloadRefreshesPreloadedBodiesAndDiagnostics`'s broken
    /// sibling (missing `description:`, a `.warning`): this one's YAML is
    /// genuinely unparseable, the `.skip` severity path
    /// (`DiagnosticsRenderingTests.skipDiagnosticForUnparseableYAMLStillCarriesProvenance`
    /// pins the same fixture shape at construction time) -- proving the
    /// skip diagnostic surfaces post-reload too, not just at construction.
    @Test func reloadIntroducingAGenuinelyMalformedYAMLSkillSurfacesASkipDiagnostic() async throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "well-formed-skill", in: root)

        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        #expect(registry.diagnostics.isEmpty)
        await watch.makeLive(root, of: registry)

        try Self.writeSkillFileWithUnparseableYAML(id: "malformed-skill", in: root)
        await watch.read(changeAt: root, of: registry)
        ReloadTestSupport.expectPublications(1, of: registry)

        let skipDiagnostic = try #require(registry.diagnostics.first { $0.skillID == "malformed-skill" })
        #expect(skipDiagnostic.severity == .skip)
        #expect(registry.metadata().contains { $0.id == "well-formed-skill" })
        #expect(!registry.metadata().contains { $0.id == "malformed-skill" })
    }

    // MARK: - call(id:arguments:) reflects the post-reload catalog (TOCTOU regression)

    /// Coverage motivated by the TOCTOU fix in `call(id:arguments:)`: the
    /// earlier
    /// implementation read the catalog once to look up `id` and again to
    /// build `UnknownSkillError.validIDs`, so a reload racing between those
    /// two reads could observe two different catalog generations. That fix
    /// itself is a lock-design property, not something a single-threaded
    /// test can reproduce (nothing races *during* the `call()` below --
    /// `onReload` only publishes once `catalogBox.replace(...)` has already
    /// completed, so the catalog is settled by the time this test reads
    /// it). What this test *does* prove, and what was previously
    /// unverified end-to-end: after a completed reload, `call(id:
    /// arguments:)` reflects the new catalog generation -- it returns the
    /// *new* body, not a stale one cached from before the rebuild. The
    /// concurrency stress test below,
    /// `concurrentReadersNeverObserveAPartialCatalogDuringARebuildBurst()`,
    /// is what exercises reads racing an in-flight rebuild.
    @Test func callAfterAReloadReturnsTheNewBodyNotTheStaleOne() async throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "callable-skill", in: root, body: "v1")

        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        await watch.makeLive(root, of: registry)

        try ReloadTestSupport.writeSkillFile(id: "callable-skill", in: root, body: "v2")
        await watch.read(changeAt: root, of: registry)
        ReloadTestSupport.expectPublications(1, of: registry)

        let body = try await registry.call(id: "callable-skill")
        #expect(body.contains("v2"))
        #expect(!body.contains("v1"))
    }

    // MARK: - Add / remove propagate to metadata() and commandListing()

    @Test func addingASkillDirectoryPropagatesToMetadataAndCommandListing() async throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "existing-skill", in: root, descriptionSuffix: "v1")

        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        await watch.makeLive(root, of: registry)

        try ReloadTestSupport.writeSkillFile(id: "new-skill", in: root, descriptionSuffix: "v1")
        await watch.read(changeAt: root, of: registry)
        ReloadTestSupport.expectPublications(1, of: registry)

        #expect(Set(registry.metadata().map(\.id)) == ["existing-skill", "new-skill"])
        #expect(Set(registry.commandListing().map(\.id)) == ["existing-skill", "new-skill"])
    }

    @Test func removingASkillDirectoryPropagatesToMetadataAndCommandListing() async throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "surviving-skill", in: root, descriptionSuffix: "v1")
        try ReloadTestSupport.writeSkillFile(id: "doomed-skill", in: root, descriptionSuffix: "v1")

        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        await watch.makeLive(root, of: registry)

        try FileManager.default.removeItem(at: root.appendingPathComponent("doomed-skill", isDirectory: true))
        await watch.read(changeAt: root, of: registry)
        ReloadTestSupport.expectPublications(1, of: registry)

        #expect(Set(registry.metadata().map(\.id)) == ["surviving-skill"])
        #expect(Set(registry.commandListing().map(\.id)) == ["surviving-skill"])
    }

    // MARK: - Concurrent readers never observe a partial catalog

    /// The number of skills that the rebuild burst edits in turn.
    private static let stressSkillCount = 5

    /// The number of tasks that read the catalog during the rebuild burst.
    private static let concurrentReaderCount = 8

    /// The number of edits of the rebuild burst. Each edit is followed by one
    /// `reload()`.
    private static let burstRebuildCount = 15

    /// Readers read the catalog again and again while a writer edits a skill
    /// and calls `reload()` for each edit. No read sees a torn catalog.
    ///
    /// The readers stop when the writer sets its flag, not at a time. Each
    /// edit changes a description, thus each `reload()` publishes one value.
    @Test func concurrentReadersNeverObserveAPartialCatalogDuringARebuildBurst() async throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let knownIDs = (0..<Self.stressSkillCount).map { "stress-\($0)" }
        for id in knownIDs {
            try ReloadTestSupport.writeSkillFile(id: id, in: root, descriptionSuffix: "v1")
        }

        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: nil)
        let writerFinished = Atomic<Bool>(false)

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<Self.concurrentReaderCount {
                group.addTask {
                    await Self.readUntilWriterFinished(registry: registry, writerFinished: writerFinished)
                }
            }
            group.addTask {
                defer { writerFinished.store(true, ordering: .releasing) }
                for iteration in 0..<Self.burstRebuildCount {
                    let mutatedID = knownIDs[iteration % knownIDs.count]
                    try ReloadTestSupport.writeSkillFile(id: mutatedID, in: root, descriptionSuffix: "rev\(iteration)")
                    registry.reload()
                }
            }
            try await group.waitForAll()
        }
        ReloadTestSupport.expectPublications(Self.burstRebuildCount, of: registry)
    }

    /// Reads `registry`'s catalog again and again until the writer finished,
    /// asserting that every read observes a complete, self-consistent
    /// catalog generation -- never a torn one straddling a concurrent
    /// rebuild.
    ///
    /// Each read is followed by `Task.yield()`, thus the readers do not keep
    /// the threads of the pool from the writer.
    ///
    /// Extracted out of `concurrentReadersNeverObserveAPartialCatalogDuringARebuildBurst()`'s
    /// `addTask` closure so that closure's body is a single call rather than
    /// a nested loop, keeping the test within this project's 3-level nesting
    /// limit.
    ///
    /// - Parameters:
    ///   - registry: The registry to read from.
    ///   - writerFinished: Set by the writer when its last `reload()`
    ///     returned.
    private static func readUntilWriterFinished(registry: SkillsRegistry, writerFinished: borrowing Atomic<Bool>)
        async
    {
        repeat {
            let ids = registry.metadata().map(\.id)
            #expect(Set(ids).count == ids.count, "duplicate ids indicate a torn catalog read")
            #expect(ids.allSatisfy { $0.hasPrefix("stress-") })
            _ = registry.commandListing()
            _ = registry.diagnostics
            await Task.yield()
        } while !writerFinished.load(ordering: .acquiring)
    }

    // MARK: - folderWatcher: nil performs no watching

    @Test func watchDefaultsToFalseWhenOmitted() throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "static-skill", in: root, descriptionSuffix: "v1")

        let registry = SkillsRegistry(roots: [root], mode: .open)

        #expect(!registry.isFollowingChanges)
    }

    /// A registry with no watcher keeps its catalog when a skill changes on
    /// the disk. A `reload()` then reads the edit, thus the edit was on the
    /// disk and only the watch was absent.
    @Test func watchFalseEditingATempFileChangesNothing() throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "static-skill", in: root, descriptionSuffix: "before edit")

        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: nil)
        try ReloadTestSupport.writeSkillFile(id: "static-skill", in: root, descriptionSuffix: "after edit")

        let entry = try #require(registry.metadata().first { $0.id == "static-skill" })
        #expect(entry.description.contains("before edit"))
        #expect(!entry.description.contains("after edit"))
        ReloadTestSupport.expectPublications(0, of: registry)
        registry.reload()
        let reloaded = try #require(registry.metadata().first { $0.id == "static-skill" })
        #expect(reloaded.description.contains("after edit"))
    }

    // MARK: - reload()

    /// `reload()` reads the disk before it returns, thus a skill written
    /// before the call is in `metadata()` right after it.
    @Test func reloadPutsAWrittenSkillIntoMetadataBeforeItReturns() throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: nil)

        try ReloadTestSupport.writeSkillFile(id: "written-skill", in: root)
        registry.reload()

        #expect(registry.metadata().map(\.id) == ["written-skill"])
    }

    /// A registry that does not watch still publishes on `onReload`: one
    /// write and one `reload()` give exactly one value.
    @Test func watchFalseWriteAndReloadPublishExactlyOnce() throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(
            id: "editable-skill", in: root, descriptionSuffix: "before edit")
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: nil)

        try ReloadTestSupport.writeSkillFile(
            id: "editable-skill", in: root, descriptionSuffix: "after edit")
        registry.reload()

        ReloadTestSupport.expectPublications(1, of: registry)
    }

    /// On a registry that watches, the explicit `reload()` of a write and the
    /// watcher batch of the same write give one value, not two: the second
    /// rebuild finds no difference and publishes nothing.
    @Test func watchTrueWriteAndReloadPublishExactlyOnce() async throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(
            id: "editable-skill", in: root, descriptionSuffix: "before edit")
        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        await watch.makeLive(root, of: registry)

        try ReloadTestSupport.writeSkillFile(
            id: "editable-skill", in: root, descriptionSuffix: "after edit")
        registry.reload()
        await watch.read(changeAt: root, of: registry)

        ReloadTestSupport.expectPublications(1, of: registry)
    }

    /// A `reload()` with no change on disk publishes nothing.
    @Test func reloadWithNoChangeOnDiskPublishesNothing() throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "static-skill", in: root)
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: nil)

        registry.reload()

        ReloadTestSupport.expectPublications(0, of: registry)
    }

    /// The number of `reload()` calls that
    /// `concurrentReloadsAndAWatcherRebuildEndWithTheNewestCatalog` runs at
    /// the same time as the watcher rebuild.
    private static let concurrentReloadCount = 8

    /// Many `reload()` calls at the same time as the watcher rebuild of one
    /// write give one value, and the catalog after them holds the write.
    @Test func concurrentReloadsAndAWatcherRebuildEndWithTheNewestCatalog() async throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(
            id: "raced-skill", in: root, descriptionSuffix: "before edit")
        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        await watch.makeLive(root, of: registry)

        try ReloadTestSupport.writeSkillFile(
            id: "raced-skill", in: root, descriptionSuffix: "after edit")
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await watch.read(changeAt: root, of: registry) }
            for _ in 0..<Self.concurrentReloadCount {
                group.addTask { registry.reload() }
            }
        }
        ReloadTestSupport.expectPublications(1, of: registry)

        let entry = try #require(registry.metadata().first { $0.id == "raced-skill" })
        #expect(entry.description.contains("after edit"))
    }

    // MARK: - Late root creation: end-to-end through the registry

    @Test func aRootThatDidNotExistAtConstructionSurfacesItsSkillOnceCreated() async throws {
        let privateDirectory = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: privateDirectory) }
        let lateRoot = privateDirectory.appendingPathComponent("skills-arrive-later", isDirectory: true)

        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: [lateRoot], mode: .open, folderWatcher: watch.watcher)
        #expect(registry.metadata().isEmpty)
        var batches = registry.watchBatchesRead.makeAsyncIterator()
        _ = await watch.events.nextMarker()

        try ReloadTestSupport.writeSkillFile(id: "late-arrival", in: lateRoot, descriptionSuffix: "v1")
        watch.events.give(creationOf: lateRoot)
        _ = await batches.next()
        ReloadTestSupport.expectPublications(1, of: registry)

        #expect(registry.metadata().map(\.id) == ["late-arrival"])
    }

    // MARK: - Multi-consumer fan-out: no shared-stream tick stealing

    /// The number of edits, each with one `reload()`, of
    /// `twoConcurrentConsumersBothObserveEveryReloadInAFiveReloadBurst`.
    private static let fanOutReloadCount = 5

    /// `onReload` and `commandUpdates` each get every value of a burst of
    /// reloads: neither one takes a value of the other.
    ///
    /// The release of the registry ends both streams, thus the test counts
    /// every value that each stream gave, with no wait for a value that must
    /// not come.
    @Test func twoConcurrentConsumersBothObserveEveryReloadInAFiveReloadBurst() async throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "burst-skill", in: root, descriptionSuffix: "v0")

        var registry: SkillsRegistry? = SkillsRegistry(roots: [root], mode: .open, folderWatcher: nil)
        let onReloadStream = try #require(registry?.onReload)
        let commandUpdatesStream = try #require(registry?.commandUpdates)

        for iteration in 1...Self.fanOutReloadCount {
            try ReloadTestSupport.writeSkillFile(id: "burst-skill", in: root, descriptionSuffix: "v\(iteration)")
            registry?.reload()
        }
        registry = nil

        let onReloadCount = await Self.elementCount(of: onReloadStream)
        let commandUpdatesCount = await Self.elementCount(of: commandUpdatesStream)
        #expect(onReloadCount == Self.fanOutReloadCount, "onReload observed \(onReloadCount) reloads")
        #expect(
            commandUpdatesCount == Self.fanOutReloadCount, "commandUpdates observed \(commandUpdatesCount) reloads")
    }

    /// A `commandUpdates` subscription made after a reload gets each later
    /// reload, and the earlier subscription gets both.
    @Test func aLateCommandUpdatesSubscriberReceivesSubsequentTicks() async throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "late-subscriber-skill", in: root, descriptionSuffix: "v0")

        var registry: SkillsRegistry? = SkillsRegistry(roots: [root], mode: .open, folderWatcher: nil)
        let earlyStream = try #require(registry?.commandUpdates)

        try ReloadTestSupport.writeSkillFile(id: "late-subscriber-skill", in: root, descriptionSuffix: "v1")
        registry?.reload()

        // A fresh subscription, registered only now -- after the first
        // reload already happened -- must still observe every reload from
        // this point forward, independent of `earlyStream`.
        let lateStream = try #require(registry?.commandUpdates)

        try ReloadTestSupport.writeSkillFile(id: "late-subscriber-skill", in: root, descriptionSuffix: "v2")
        registry?.reload()
        registry = nil

        #expect(await Self.elementCount(of: lateStream) == 1)
        #expect(await Self.elementCount(of: earlyStream) == 2)
    }

    /// The release of a registry that watches finishes each `onReload` and
    /// `commandUpdates` subscription. A subscription that did not finish
    /// keeps its count from returning.
    @Test func everySubscriberFinishesCleanlyOnRegistryDeinitNoLeakedContinuations() async throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "deinit-fanout-skill", in: root, descriptionSuffix: "v0")

        var registry: SkillsRegistry? = SkillsRegistry(
            roots: [root], mode: .open, folderWatcher: ReloadTestSupport.GivenWatch().watcher)
        let onReloadStream = try #require(registry?.onReload)
        let commandUpdatesStream = try #require(registry?.commandUpdates)
        registry = nil

        #expect(await Self.elementCount(of: onReloadStream) == 0)
        #expect(await Self.elementCount(of: commandUpdatesStream) == 0)
    }

    // MARK: - Watcher lifecycle owned by the registry

    /// The release of a registry stops its watch: the batch of a later
    /// change publishes nothing, and the stream ends.
    @Test func deinitStopsTheWatcherAndDeliversNoFurtherOnReloadPublicationsAfterward() async throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "short-lived-skill", in: root, descriptionSuffix: "v1")

        let watch = ReloadTestSupport.GivenWatch()
        var registry: SkillsRegistry? = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        await watch.makeLive(root, of: try #require(registry))
        let stream = try #require(registry?.onReload)
        registry = nil

        try ReloadTestSupport.writeSkillFile(id: "short-lived-skill", in: root, descriptionSuffix: "v2")
        watch.events.give(changeAt: root)

        // The stream ends with the registry, thus the loop ends too.
        for await metadata in stream {
            Issue.record("a released registry must publish nothing, got \(metadata)")
        }
    }

    // MARK: - Multi-consumer fan-out test helpers

    /// Counts the values of `stream` until it finishes.
    ///
    /// - Parameter stream: A stream that finishes, for example the stream of
    ///   a released registry.
    /// - Returns: The number of values.
    private static func elementCount<Element>(of stream: AsyncStream<Element>) async -> Int {
        await stream.reduce(0) { count, _ in count + 1 }
    }

    // MARK: - Test helpers

    /// Writes `id/SKILL.md` directly under `directory` with no `description:`
    /// at all, creating the skill's own subdirectory first if it does not
    /// already exist -- `SkillValidator`'s `missingDescriptionDiagnostic`
    /// rule draws a `.warning` diagnostic for this (excluded from the
    /// model-facing surface, kept user-invocable and still loaded), a cheap,
    /// deliberate way to raise a diagnostic without hiding the skill
    /// entirely. Not folded into `ReloadTestSupport.writeSkillFile`, whose
    /// `skillFileContents` always emits a `description:` line -- this
    /// fixture's entire point is to omit it.
    ///
    /// - Parameters:
    ///   - id: The skill id -- both the subdirectory name and the
    ///     frontmatter's `name:` field.
    ///   - directory: The root to write under.
    /// - Throws: Whatever `FileManager.createDirectory` or `String.write`
    ///   throws.
    private static func writeSkillFileMissingDescription(id: String, in directory: URL) throws {
        try Self.writeSkillFileWithRawContents("---\nname: \(id)\n---\nBody text for \(id).\n", id: id, in: directory)
    }

    /// Writes `id/SKILL.md` directly under `directory` with genuinely
    /// unparseable YAML frontmatter (an unterminated flow sequence), the
    /// same shape
    /// `DiagnosticsRenderingTests.skipDiagnosticForUnparseableYAMLStillCarriesProvenance`
    /// pins at construction time -- `SkillValidator`'s `.skipped` outcome
    /// draws a `.skip` diagnostic and the skill is excluded from the
    /// catalog entirely, unlike `writeSkillFileMissingDescription`'s
    /// `.warning` (well-formed YAML, merely missing a field).
    ///
    /// - Parameters:
    ///   - id: The skill id -- both the subdirectory name and the
    ///     frontmatter's `name:` field.
    ///   - directory: The root to write under.
    /// - Throws: Whatever `FileManager.createDirectory` or `String.write`
    ///   throws.
    private static func writeSkillFileWithUnparseableYAML(id: String, in directory: URL) throws {
        try Self.writeSkillFileWithRawContents(
            "---\nname: [unterminated\n---\nBody text for \(id).\n", id: id, in: directory)
    }

    /// Writes `id/SKILL.md` directly under `directory` with `contents`
    /// verbatim, creating the skill's own subdirectory first if it does not
    /// already exist -- the shared workhorse
    /// `writeSkillFileMissingDescription` and
    /// `writeSkillFileWithUnparseableYAML` both build on, so each stays a
    /// one-line description of its own fixture shape.
    ///
    /// - Parameters:
    ///   - contents: The complete `SKILL.md` file contents, frontmatter
    ///     fence included.
    ///   - id: The skill id -- the subdirectory name.
    ///   - directory: The root to write under.
    /// - Throws: Whatever `FileManager.createDirectory` or `String.write`
    ///   throws.
    private static func writeSkillFileWithRawContents(_ contents: String, id: String, in directory: URL) throws {
        let skillDirectory = directory.appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: skillDirectory, withIntermediateDirectories: true)
        try contents.write(to: skillDirectory.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    }
}
