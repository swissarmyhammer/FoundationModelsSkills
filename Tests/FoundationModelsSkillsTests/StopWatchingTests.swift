import Foundation
import Testing

@testable import FoundationModelsSkills

/// Tests of `SkillsRegistry.stopWatching()`.
///
/// Each registry watches with the changes that the test gives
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
        let stopped = SkillsRegistry(roots: [root], mode: .open, watch: .service(stoppedWatch.service))
        let control = SkillsRegistry(roots: [root], mode: .open, watch: .service(controlWatch.service))
        await stoppedWatch.makeLive(of: stopped)
        await controlWatch.makeLive(of: control)
        #expect(stopped.isFollowingChanges)
        #expect(control.isFollowingChanges)

        await stopped.stopWatching()
        #expect(!stopped.isFollowingChanges)
        let before = Self.ids(stopped.metadata())
        #expect(before == ["alpha"])

        // The stop waited for the end of the watch, thus the event of the
        // stopped watch reaches no rebuild.
        try ReloadTestSupport.writeSkillFile(id: "bravo", in: root)
        stoppedWatch.events.sendChange(ofLayerRoot: root, relativePaths: [""])
        await controlWatch.read(changeOf: root, of: control)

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
        let registry = SkillsRegistry(roots: [root], mode: .open, watch: .service(watch.service))
        await watch.makeLive(of: registry)
        await registry.stopWatching()
        await registry.stopWatching()
        #expect(!registry.isFollowingChanges)
        #expect(Self.ids(registry.metadata()) == ["alpha"])

        try ReloadTestSupport.writeSkillFile(id: "bravo", in: root)
        registry.reload()

        #expect(Self.ids(registry.metadata()) == ["alpha", "bravo"])
        #expect(!registry.isFollowingChanges)
    }

    /// A registry with the watch `.none` and no provider follows no change, and
    /// the call does nothing.
    @Test
    func unwatchedRegistryStopDoesNothing() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "alpha", in: root)

        let registry = SkillsRegistry(roots: [root], mode: .open, watch: .none)
        #expect(!registry.isFollowingChanges)
        await registry.stopWatching()
        #expect(!registry.isFollowingChanges)
        #expect(Self.ids(registry.metadata()) == ["alpha"])
    }

    /// A stop waits for a watch whose start is in progress, and that watch
    /// is stopped before the stop returns: the stop runs while the start of
    /// the stream is held, the start is then released, and after the stop
    /// the watcher watches no folder, with no wait for a signal.
    @Test
    func aStopWaitsForALateWatchAndTheLateWatchIsStopped() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: "alpha", in: root)
        let watch = ReloadTestSupport.GivenWatch(holdingFirstStreamStart: true)
        defer { watch.events.releaseFirstStreamStart() }

        let registry = SkillsRegistry(roots: [root], mode: .open, watch: .service(watch.service))
        await watch.events.waitForHeldFirstStreamStart()
        let stop = Task { await registry.stopWatching() }
        watch.events.releaseFirstStreamStart()
        await stop.value

        #expect(watch.events.watchedFolderCount == 0)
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
        let registry = SkillsRegistry(roots: [root], mode: .open, watch: .none)

        await registry.stopWatching()
        await registry.requestRebuild()

        #expect(registry.rebuildCount == 0)
        registry.reload()
        #expect(registry.rebuildCount == 1)
    }

    /// A stop returns when its watches have stopped: right after the call,
    /// the watcher watches no folder of the registry, with no wait for a
    /// signal. The measure counts the stop and the stop of the watches.
    @Test
    func aStopReturnsWhenItsWatchesHaveStopped() async throws {
        let roots = try (0..<3).map { _ in try HotReloadTestSupport.makeTempDirectory() }
        defer { for root in roots { try? FileManager.default.removeItem(at: root) } }
        for root in roots { try ReloadTestSupport.writeSkillFile(id: "alpha", in: root) }
        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(roots: roots, mode: .open, watch: .service(watch.service))
        await watch.makeLive(of: registry)
        #expect(watch.events.watchedFolderCount > 0)
        let before = SkillsRegistry.stopMeasure

        await registry.stopWatching()
        let after = SkillsRegistry.stopMeasure

        #expect(watch.events.watchedFolderCount == 0)
        #expect(after.stops > before.stops)
        #expect(after.watchStops > before.watchStops)
        #expect(!registry.isFollowingChanges)
    }

    /// A watched registry that is released with no stop leaves no watched
    /// folder: the release of its watch stops it. The test waits for the
    /// count of the watched folders, with a time limit.
    @Test(.timeLimit(.minutes(1)))
    func aReleasedRegistryLeavesNoWatchedFolder() async throws {
        let roots = try (0..<3).map { _ in try HotReloadTestSupport.makeTempDirectory() }
        defer { for root in roots { try? FileManager.default.removeItem(at: root) } }
        for root in roots { try ReloadTestSupport.writeSkillFile(id: "alpha", in: root) }
        let watch = ReloadTestSupport.GivenWatch()
        var registry: SkillsRegistry? = SkillsRegistry(roots: roots, mode: .open, watch: .service(watch.service))
        await watch.makeLive(of: try #require(registry))
        #expect(watch.events.watchedFolderCount > 0)

        registry = nil
        while watch.events.watchedFolderCount > 0 { await Task.yield() }

        #expect(watch.events.watchedFolderCount == 0)
    }
}
