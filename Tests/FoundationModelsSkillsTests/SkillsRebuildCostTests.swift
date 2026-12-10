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
            registry = SkillsRegistry(roots: [root], mode: .open, watch: .none)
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

    /// The count of the rebuilds that read the step before a queued rebuild.
    private static let stepReads = 50

    /// The step that each queued rebuild runs keeps its call depth: each
    /// read of the step from its lock calls the same closure, with no new
    /// wrapper (`/tmp/sah-shared/NOTES-for-lanes.md`, note 76). A closure
    /// held bare in a generic `Mutex` gets one more pair of reabstraction
    /// thunks on each read, thus its call depth grows by 2 for each read,
    /// and the free of the chain can overflow the stack.
    @Test func theStepBeforeAQueuedRebuildKeepsItsCallDepth() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let depths = Recorder<Int>()
        fixture.registry.setBeforeQueuedRebuild { depths.record(Thread.callStackSymbols.count) }

        for _ in 0..<Self.stepReads {
            await fixture.registry.requestRebuild()
        }

        let recorded = depths.recorded
        try #require(recorded.count == Self.stepReads, "\(recorded.count) reads")
        #expect(Set(recorded).count == 1, "the call depths: \(recorded)")
    }

    /// The requests that come while a rebuild runs give one more rebuild:
    /// the first rebuild is held until ten more requests wait, and then the
    /// eleven requests make two rebuilds, not eleven.
    @Test func theRequestsThatComeDuringARebuildGiveOneMoreRebuild() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let release = DispatchSemaphore(value: 0)
        let held = LockedCounter()
        fixture.registry.setBeforeQueuedRebuild { Self.holdFirstRebuild(count: held, release: release) }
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
        let registries = (0..<Self.registryCount).map { _ in SkillsRegistry(roots: [root], mode: .open, watch: .none) }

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

    /// The step before each queued rebuild of a registry that a test holds:
    /// it counts the rebuild, and it holds the FIRST one until the test
    /// signals `release`. The shared queue waits for it at that time.
    ///
    /// - Parameters:
    ///   - count: The count of the queued rebuilds of the registry.
    ///   - release: The signal of the test that lets the first rebuild go on.
    private static func holdFirstRebuild(count: LockedCounter, release: DispatchSemaphore) {
        count.add()
        if count.value == 1 {
            release.wait()
        }
    }

    /// A registry whose first queued rebuild is held until the test releases
    /// it: it holds the one shared queue of the process.
    private struct HeldQueue {
        let fixture: Fixture
        let release = DispatchSemaphore(value: 0)
        let started = LockedCounter()

        init() throws {
            fixture = try Fixture()
            let (release, started) = (release, started)
            fixture.registry.setBeforeQueuedRebuild {
                SkillsRebuildCostTests.holdFirstRebuild(count: started, release: release)
            }
        }
    }

    /// The measure of the queue: while one rebuild holds the queue, ten
    /// more registries ask for a rebuild, and the depth counts them; the
    /// wait and the time of a rebuild are measured.
    @Test func theMeasureOfTheQueueCountsItsDepthAndItsWait() async throws {
        let held = try HeldQueue()
        defer { held.fixture.remove() }
        let others = (0..<Self.heldRequests).map { _ in SkillsRegistry(roots: [held.fixture.root], mode: .open, watch: .none) }
        let rebuildsBefore = SkillsRegistry.rebuildQueueMeasure.rebuilds

        await withTaskGroup(of: Void.self) { group in
            group.addTask { await held.fixture.registry.requestRebuild() }
            while held.started.value == 0 { await Task.yield() }
            for registry in others {
                group.addTask { await registry.requestRebuild() }
            }
            while SkillsRegistry.rebuildQueueMeasure.depth < Self.heldRequests { await Task.yield() }
            held.release.signal()
        }

        let measure = SkillsRegistry.rebuildQueueMeasure
        #expect(measure.mostDepth >= Self.heldRequests)
        #expect(measure.rebuilds - rebuildsBefore >= Self.heldRequests + 1)
        #expect(measure.longestWait > .zero && measure.longestRebuild > .zero)
    }

    /// A stop drops the queued rebuild of its registry that did not start:
    /// it does not wait for the rebuild that holds the queue, and the dropped
    /// rebuild never runs.
    @Test func aStopDropsAQueuedRebuildAndDoesNotWaitForTheQueue() async throws {
        let held = try HeldQueue()
        defer { held.fixture.remove() }
        let stopped = SkillsRegistry(roots: [held.fixture.root], mode: .open, watch: .none)

        let holder = Task { await held.fixture.registry.requestRebuild() }
        while held.started.value == 0 { await Task.yield() }
        let request = Task { await stopped.requestRebuild() }
        while stopped.waitingRebuildRequests == 0 { await Task.yield() }
        await stopped.stopWatching()
        await request.value
        held.release.signal()
        await holder.value
        await held.fixture.registry.requestRebuild()

        #expect(stopped.rebuildCount == 0)
    }
}
