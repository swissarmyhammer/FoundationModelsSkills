import Dispatch
import Foundation
import Testing

@testable import FoundationModelsSkills

/// The cost of a rebuild of the catalog, which TestudoApp and ACPAgent
/// measured (a starved cooperative pool, 324 tests over their time limit):
/// the lock of a rebuild holds no check of a template, and the requests that
/// come while a rebuild runs give ONE more rebuild. Each test counts; no test
/// waits for a time.
struct SkillsRebuildCostTests {
    /// The ids of the skills whose body has a tag: each check of them lexes.
    private static let taggedIDs = ["tagged-a", "tagged-b", "tagged-c"]

    /// The count of the requests that come while the first rebuild is held.
    private static let heldRequests = 10

    /// A registry over three bodies with a tag.
    private struct Fixture {
        let root: URL
        let registry: SkillsRegistry

        init() throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            for id in SkillsRebuildCostTests.taggedIDs {
                try ReloadTestSupport.writeSkillFile(id: id, in: root, body: "Hello {{ hostname }}.")
            }
            registry = SkillsRegistry(roots: [root], mode: .open)
        }

        func remove() {
            LayerFixtureSupport.removeDirectories([root])
        }
    }

    /// No rebuild and no fingerprint check a template (the build of the
    /// registry neither), and the lock holds only the compare, the swap and
    /// the publication.
    @Test func theLockOfARebuildHoldsNoCheckOfATemplate() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let lexesBefore = fixture.registry.syntaxLexCount

        fixture.registry.reload()
        try ReloadTestSupport.writeSkillFile(id: "tagged-d", in: fixture.root, body: "Bye {{ hostname }}.")
        fixture.registry.reload()

        #expect(lexesBefore == 0)
        #expect(fixture.registry.syntaxLexCount == lexesBefore)
        #expect(fixture.registry.lexesInsideRebuildLock == 0)
        #expect(fixture.registry.reloadPublicationCount == 1)
    }

    /// The requests that come while a rebuild runs give one more rebuild:
    /// the first rebuild is held until ten more requests wait, and then the
    /// eleven requests make two rebuilds, not eleven.
    @Test func theRequestsThatComeDuringARebuildGiveOneMoreRebuild() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let release = DispatchSemaphore(value: 0)
        let held = LockedCounter()
        fixture.registry.setBeforeQueuedRebuild {
            held.add()
            if held.value == 1 { release.wait() }
        }
        let rebuildsBefore = fixture.registry.rebuildCount

        await withTaskGroup(of: Void.self) { group in
            group.addTask { await fixture.registry.requestRebuild() }
            while held.value == 0 { await Task.yield() }
            for _ in 0..<Self.heldRequests {
                group.addTask { await fixture.registry.requestRebuild() }
            }
            while fixture.registry.waitingRebuildRequests < Self.heldRequests { await Task.yield() }
            release.signal()
        }

        #expect(fixture.registry.rebuildCount - rebuildsBefore == 2)
    }

    /// The processor cost of the queued rebuilds is bounded for the process:
    /// fifty registries ask for a rebuild at the same time, each one gets
    /// its rebuild, and at most one queued rebuild ran at one time.
    @Test func fiftyRegistriesShareOneRebuildAtATime() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { LayerFixtureSupport.removeDirectories([root]) }
        try ReloadTestSupport.writeSkillFile(id: "shared", in: root, body: "Hello {{ hostname }}.")
        let registries = (0..<Self.registryCount).map { _ in SkillsRegistry(roots: [root], mode: .open) }

        await withTaskGroup(of: Void.self) { group in
            for registry in registries {
                group.addTask { await registry.requestRebuild() }
            }
        }

        #expect(registries.allSatisfy { $0.rebuildCount == 1 })
        #expect(SkillsRegistry.mostQueuedRebuildsAtOneTime == 1)
    }

    /// The count of the registries of the test of the bound.
    private static let registryCount = 50
}
