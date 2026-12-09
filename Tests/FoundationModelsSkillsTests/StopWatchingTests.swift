import Foundation
import Testing

@testable import FoundationModelsSkills

/// Tests of `SkillsRegistry.stopWatching()`.
///
/// Each registry watches with the events that the test gives
/// (`ReloadTestSupport.GivenWatch`). Each wait is on a signal of the
/// registry. No test waits on a clock.
struct StopWatchingTests {
    /// Gives the ids of a catalog.
    private static func ids(_ metadata: [SkillMetadata]) -> [String] {
        metadata.map(\.id).sorted()
    }

    /// Two watched registries on one folder: after a stop of one, a new skill
    /// reaches the control registry but not the stopped registry.
    @Test
    func stoppedRegistryIgnoresANewSkillThatTheControlRegistrySees() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "alpha", in: root)

        let stoppedWatch = ReloadTestSupport.GivenWatch()
        let controlWatch = ReloadTestSupport.GivenWatch()
        let stopped = SkillsRegistry(roots: [root], mode: .open, folderWatcher: stoppedWatch.watcher)
        let control = SkillsRegistry(roots: [root], mode: .open, folderWatcher: controlWatch.watcher)
        await stoppedWatch.makeLive(root, of: stopped)
        await controlWatch.makeLive(root, of: control)
        #expect(stopped.isFollowingChanges)
        #expect(control.isFollowingChanges)

        await stopped.stopWatching()
        #expect(!stopped.isFollowingChanges)
        let before = Self.ids(stopped.metadata())
        #expect(before == ["alpha"])

        // The stop waited for the end of the watch, thus the event of the
        // stopped watch reaches no rebuild.
        try ReloadTestSupport.writeSkillFile(id: "bravo", in: root)
        stoppedWatch.events.give(changeAt: root)
        await controlWatch.read(changeAt: root, of: control)

        #expect(Self.ids(control.metadata()) == ["alpha", "bravo"])
        #expect(Self.ids(stopped.metadata()) == before)
        ReloadTestSupport.expectPublications(0, of: stopped)
        #expect(!stopped.isFollowingChanges)
    }

    /// A second call does nothing, the current skills stay readable, and an
    /// explicit `reload()` after the stop reads the new skill but does not
    /// start the watcher again.
    @Test
    func secondStopDoesNothingAndReloadStillWorks() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "alpha", in: root)

        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        await watch.makeLive(root, of: registry)
        await registry.stopWatching()
        await registry.stopWatching()
        #expect(!registry.isFollowingChanges)
        #expect(Self.ids(registry.metadata()) == ["alpha"])

        try ReloadTestSupport.writeSkillFile(id: "bravo", in: root)
        registry.reload()

        #expect(Self.ids(registry.metadata()) == ["alpha", "bravo"])
        #expect(!registry.isFollowingChanges)
    }

    /// A registry with `folderWatcher: nil` and no provider follows no change, and
    /// the call does nothing.
    @Test
    func unwatchedRegistryStopDoesNothing() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "alpha", in: root)

        let registry = SkillsRegistry(roots: [root], mode: .open)
        #expect(!registry.isFollowingChanges)
        await registry.stopWatching()
        #expect(!registry.isFollowingChanges)
        #expect(Self.ids(registry.metadata()) == ["alpha"])
    }

    /// A watch that comes back after a stop began is stopped by its task, and
    /// the stop does not wait for it: the stop returns while the watch is
    /// held before the registry keeps it, and then the late watch is stopped.
    @Test
    func aStopDoesNotWaitForALateWatchAndTheLateWatchIsStopped() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "alpha", in: root)
        let (opened, open) = AsyncStream<Void>.makeStream()
        let held = LockedCounter()
        let rootPath = root.resolvingSymlinksInPath().path
        SkillsRegistry.setBeforeKeepOfAWatch { watched in
            guard watched.resolvingSymlinksInPath().path == rootPath else { return }
            held.add()
            for await _ in opened { break }
        }
        defer { SkillsRegistry.setBeforeKeepOfAWatch(nil) }
        let watch = ReloadTestSupport.GivenWatch()
        let lateBefore = SkillsRegistry.lateWatchesStopped

        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        while held.value == 0 { await Task.yield() }
        await registry.stopWatching()
        open.yield()
        open.finish()
        while SkillsRegistry.lateWatchesStopped == lateBefore { await Task.yield() }

        #expect(!registry.isFollowingChanges)
        #expect(registry.reloadPublicationCount == 0)
    }

    /// A request for a rebuild after a stop runs no rebuild: the stop closed
    /// the rebuild queue of the registry. `reload()` still reads the layers.
    @Test
    func aRequestAfterAStopRunsNoRebuild() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "alpha", in: root)
        let registry = SkillsRegistry(roots: [root], mode: .open)

        await registry.stopWatching()
        await registry.requestRebuild()

        #expect(registry.rebuildCount == 0)
        registry.reload()
        #expect(registry.rebuildCount == 1)
    }

    /// A stop does not wait for the stop of its watches: it returns while
    /// the stop of the watch is held, and the watch stops after it. The
    /// measure counts the stop and the stop of the watches.
    @Test
    func aStopDoesNotWaitForTheStopOfItsWatches() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "alpha", in: root)
        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: [root], mode: .open, folderWatcher: watch.watcher)
        await watch.makeLive(root, of: registry)
        let (opened, open) = AsyncStream<Void>.makeStream()
        let held = LockedCounter()
        let rootPath = root.resolvingSymlinksInPath().path
        SkillsRegistry.setBeforeWatchStop { folders in
            guard folders.contains(where: { $0.resolvingSymlinksInPath().path == rootPath }) else { return }
            held.add()
            for await _ in opened { break }
        }
        defer { SkillsRegistry.setBeforeWatchStop(nil) }
        let before = SkillsRegistry.stopMeasure

        await registry.stopWatching()
        let afterStop = SkillsRegistry.stopMeasure
        while held.value == 0 { await Task.yield() }
        open.yield()
        open.finish()
        while SkillsRegistry.stopMeasure.watchStops == afterStop.watchStops { await Task.yield() }

        #expect(afterStop.stops > before.stops)
        #expect(!registry.isFollowingChanges)
    }
}
