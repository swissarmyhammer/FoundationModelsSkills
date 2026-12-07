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
}
