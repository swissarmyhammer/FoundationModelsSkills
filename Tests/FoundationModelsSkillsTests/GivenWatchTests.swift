import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// Tests of `ReloadTestSupport.GivenWatch`, the helper that the reload suites
/// use to make a watch live and to read a change.
struct GivenWatchTests {
    /// The number of changes of the layer that come before the proof of the
    /// layer: the batches that a proof can come with, for example when the
    /// watcher did not write the first marker of the folder yet.
    private static let earlyChangeCount = 3

    /// The path of the change that the test sends after the watch is live.
    private static let probePath = "probe"

    /// A watch that is live has read every change that came before its end:
    /// the first change that a later subscription gets is the change that the
    /// test sends after it, and not a batch of the proof or an earlier change.
    @Test func theFirstChangeReadAfterMakeLiveIsTheNextChangeOfTheTest() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(
            layers: [DotfolderStack.Layer(source: .project, root: root)], mode: .open,
            watch: .service(watch.service))
        await registry.awaitWatchStart()
        for _ in 0..<Self.earlyChangeCount {
            watch.events.sendChange(ofLayerRoot: root, relativePaths: ["early"])
        }
        await watch.makeLive(of: registry)

        var batches = registry.watchBatchesRead.makeAsyncIterator()
        watch.events.sendChange(ofLayerRoot: root, relativePaths: [Self.probePath])

        #expect(await batches.next()?.relativePaths == [Self.probePath])
    }
}
