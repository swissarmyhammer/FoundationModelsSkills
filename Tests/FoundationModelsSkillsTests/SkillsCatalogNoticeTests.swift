import Foundation
import FoundationModels
import FoundationModelsMetadataRegistry
import Testing
import ULID

@testable import FoundationModelsSkills

/// Tests for the catalog-change notice of the `skills` tool.
///
/// A host mounts the tool on a session with `ToolMounting.makeWrapped`, and
/// the session joins the `CatalogNoticeBoard` of the tool. On each registry
/// reload that changes the listed catalog, the `SkillsCatalogNoticeFollower`
/// posts one `CatalogChangeNotice` to the board. The sink of each live session
/// gets it. The description and the schema of the tool never change.
///
/// Most cases drive a real watched registry: a skill file lands on disk, and
/// the sink of the session is the whole proof. No case builds an embedder or
/// a model session.
struct SkillsCatalogNoticeTests {
    // MARK: - Constants

    /// The skill every case writes before it builds a tool.
    private static let seededSkillID = "alpha"

    /// The skill the first reload of a case adds.
    private static let firstAddedSkillID = "bravo"

    /// The skill the second reload of a case adds.
    private static let secondAddedSkillID = "charlie"

    /// The frontmatter line that hides a skill from the model.
    private static let hiddenFrontmatter = "disable-model-invocation: true\n"

    /// The frontmatter line that turns a skill off.
    private static let disabledFrontmatter = "enabled: false\n"

    /// The notices of the off-then-on case: one when the skill turns off,
    /// and one when it turns on again.
    private static let offThenOnNoticeCount = 2

    /// The body a body-only edit writes. The description stays the same.
    private static let editedBody = "An edited body, which the list never shows."

    /// The op of the run that starts a child session, in the child case.
    private static let childStartOp = "use skill"

    // MARK: - One notice for a visible change

    @Test
    func aReloadThatAddsAVisibleSkillPostsOneNoticeThatNamesItUnderNew() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let session = Session()
        session.mount(fixture.tool)

        try await Self.expectExactlyOneNotice(on: session, root: fixture.root, refresh: fixture.registry.reload) {
            try ReloadTestSupport.writeSkillFile(id: Self.firstAddedSkillID, in: fixture.root)
        }
        let notice = try #require(await session.sink.notices.first)
        #expect(notice.kind == .skills)
        #expect(notice.added.map(\.name) == [Self.firstAddedSkillID])
        #expect(notice.text.contains("New: `\(Self.firstAddedSkillID)`"))
    }

    // MARK: - A write through the tool

    /// `addSkill` of the endpoint writes the file and reloads the registry,
    /// and the watcher of the registry sees the same file. The two give one
    /// reload, thus the session gets exactly one notice.
    @Test
    func oneWriteThroughTheEndpointOfAWatchedRegistryPostsExactlyOneNotice() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let watch = ReloadTestSupport.GivenWatch()
        let registry = SkillsRegistry(
            layers: [DotfolderStack.Layer(source: .user, root: root)], mode: .open, watch: .service(watch.service))
        let tool = try await SkillsTool.make(registry: registry)
        let session = Session()
        session.mount(tool)
        await watch.makeLive(of: registry)
        // This iterator starts after the live batch, thus it gives only the
        // batches of the writes below.
        var batches = registry.watchBatchesRead.makeAsyncIterator()
        // The watch sees each change below the root: the event of each write,
        // and then the signal that its batch was read.
        let giveEvent = {
            watch.events.sendChange(ofLayerRoot: root, relativePaths: [""])
        }

        try await Self.expectExactlyOneNotice(on: session, root: root, refresh: giveEvent) {
            let reply = try await GraphQLTestSupport.reply(
                to: GraphQLTestSupport.addSkillDocument(
                    id: Self.firstAddedSkillID,
                    content: ReloadTestSupport.skillFileContents(id: Self.firstAddedSkillID)),
                of: tool, viewer: GraphQLTestSupport.person)
            // The wait for the notice has no end when the write is refused, thus the write must pass first.
            try #require(reply.codes.isEmpty, "the add gave \(reply.codes)")
            // `addSkill` reloads the registry itself; the watch then sees the
            // same file in its own batch, which must give no second notice.
            watch.events.sendChange(ofLayerRoot: root, relativePaths: [Self.firstAddedSkillID])
            _ = await batches.next()
        }
    }

    // MARK: - The enabled key

    @Test
    func turningASkillOffThenOnPostsRemovedThenNew() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let session = Session()
        session.mount(fixture.tool)

        try ReloadTestSupport.writeSkillFile(
            id: Self.seededSkillID, in: fixture.root, extraFrontmatter: Self.disabledFrontmatter)
        fixture.registry.reload()
        _ = await session.notices(reaching: 1)
        try ReloadTestSupport.writeSkillFile(id: Self.seededSkillID, in: fixture.root)
        fixture.registry.reload()
        let notices = await session.notices(reaching: Self.offThenOnNoticeCount)

        #expect(notices.map { $0.removed.map(\.name) } == [[Self.seededSkillID], []])
        #expect(notices.map { $0.added.map(\.name) } == [[], [Self.seededSkillID]])
        #expect(notices.first?.text.contains("Removed: `\(Self.seededSkillID)`") == true)
        #expect(notices.last?.text.contains("New: `\(Self.seededSkillID)`") == true)
    }

    // MARK: - No notice for a change the list does not show

    @Test
    func aBodyOnlyEditPostsNoNotice() async throws {
        try await Self.expectNoNotice { root in
            try ReloadTestSupport.writeSkillFile(id: Self.seededSkillID, in: root, body: Self.editedBody)
        }
    }

    @Test
    func aReloadThatAddsAHiddenSkillPostsNoNotice() async throws {
        try await Self.expectNoNotice { root in
            try ReloadTestSupport.writeSkillFile(
                id: Self.firstAddedSkillID, in: root, extraFrontmatter: Self.hiddenFrontmatter)
        }
    }

    // MARK: - Each notice is diffed against the catalog before it

    @Test
    func twoReloadsPostTwoNoticesEachDiffedAgainstTheCatalogBeforeIt() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let session = Session()
        session.mount(fixture.tool)
        let expected = [[Self.firstAddedSkillID], [Self.secondAddedSkillID]]

        try ReloadTestSupport.writeSkillFile(id: Self.firstAddedSkillID, in: fixture.root)
        fixture.registry.reload()
        _ = await session.notices(reaching: 1)
        try ReloadTestSupport.writeSkillFile(id: Self.secondAddedSkillID, in: fixture.root)
        fixture.registry.reload()
        let notices = await session.notices(reaching: expected.count)

        #expect(notices.map { $0.added.map(\.name) } == expected)
        #expect(notices.allSatisfy { $0.removed.isEmpty && $0.changed.isEmpty })
    }

    // MARK: - The tool definition stays the same

    @Test
    func aReloadLeavesTheDescriptionAndTheParametersByteIdentical() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let session = Session()
        session.mount(fixture.tool)
        let description = fixture.tool.description
        let parameters = try Self.encoded(fixture.tool.parameters)

        try ReloadTestSupport.writeSkillFile(id: Self.firstAddedSkillID, in: fixture.root)
        fixture.registry.reload()
        _ = await session.notices(reaching: 1)

        #expect(Data(fixture.tool.description.utf8) == Data(description.utf8))
        #expect(try Self.encoded(fixture.tool.parameters) == parameters)
    }

    // MARK: - Which sessions get the notice

    @Test
    func aRootAndAChildSessionEachGetTheNoticeAndAClosedSessionGetsNone() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let root = Session()
        root.mount(fixture.tool)
        let child = root.makeChild()
        child.mount(fixture.tool)
        let closed = Session()
        closed.mount(fixture.tool)
        closed.registry.close()

        try ReloadTestSupport.writeSkillFile(id: Self.firstAddedSkillID, in: fixture.root)
        fixture.registry.reload()
        let rootNotices = await root.notices(reaching: 1)
        let childNotices = await child.notices(reaching: 1)

        #expect(rootNotices.map { $0.added.map(\.name) } == [[Self.firstAddedSkillID]])
        #expect(childNotices == rootNotices)
        #expect(await closed.sink.notices.isEmpty)
        #expect(fixture.tool.catalogNoticeBoard.sessionIDs == [root.registry.sessionID, child.registry.sessionID])
    }

    // MARK: - The race of a late mount

    /// Pins the race of a session that mounts the tool after a reload.
    ///
    /// The tool lists the catalog of the time it was made. A reload that
    /// lands before a session mounts the tool reaches only the sessions that
    /// joined before it. The late session thus never hears of that reload.
    /// Its next notice is diffed against the catalog of that reload, not
    /// against the catalog of the description.
    @Test
    func aSessionThatMountsAfterAReloadMissesItsNoticeAndGetsTheNextOne() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let early = Session()
        early.mount(fixture.tool)
        try ReloadTestSupport.writeSkillFile(id: Self.firstAddedSkillID, in: fixture.root)
        fixture.registry.reload()
        _ = await early.notices(reaching: 1)

        let late = Session()
        late.mount(fixture.tool)
        try ReloadTestSupport.writeSkillFile(id: Self.secondAddedSkillID, in: fixture.root)
        fixture.registry.reload()
        let earlyNotices = await early.notices(reaching: [Self.firstAddedSkillID, Self.secondAddedSkillID].count)
        let lateNotices = await late.notices(reaching: 1)

        #expect(fixture.tool.skillIDs == [Self.seededSkillID])
        #expect(lateNotices.map { $0.added.map(\.name) } == [[Self.secondAddedSkillID]])
        #expect(earlyNotices.last == lateNotices.first)
    }

    // MARK: - The follower stops with its last reference

    @Test
    func aReleasedFollowerPostsNoMoreNotices() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: Self.seededSkillID, in: root)
        let registry = SkillsRegistry(roots: [root], mode: .open, watch: .none)
        let seed = registry.metadata()
        let (reloads, publish) = AsyncStream.makeStream(of: [SkillMetadata].self)
        let (termination, terminate) = AsyncStream.makeStream(of: Never.self)
        publish.onTermination = { _ in terminate.finish() }
        let session = Session()
        let board: CatalogNoticeBoard

        do {
            let follower = SkillsCatalogNoticeFollower(
                reloads: reloads, seed: seed, visibilityPredicate: { $0.isModelVisible })
            board = follower.board
            let tool = try SkillsTool.make(
                context: try SkillsToolContext(
                    registry: registry,
                    searchAgent: SkillSearchAgent(searcher: MetadataSearcher(items: seed, mode: .retrieval)),
                    mode: registry.mode,
                    catalogNoticeFollower: follower))
            session.mount(tool)
            publish.yield(seed + [Self.visibleSkill(Self.firstAddedSkillID)])
            #expect(await session.notices(reaching: 1).count == 1)
        }

        publish.yield(seed + [Self.visibleSkill(Self.secondAddedSkillID)])
        for await _ in termination {}

        #expect(await session.sink.notices.count == 1, "a released follower must post no more notices")
        #expect(board.sessionIDs == [session.registry.sessionID])
    }

    // MARK: - Assembly

    @Test func aRegistryThatDoesNotWatchGetsANoticeFollowerOnTheBoardOfItsContext() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: Self.seededSkillID, in: root)

        let unwatched = try await Self.makeContext(registry: SkillsRegistry(roots: [root], mode: .open, watch: .none))

        let follower = try #require(unwatched.catalogNoticeFollower)
        #expect(follower.board === unwatched.catalogNoticeBoard)
    }

    @Test func aHostThatPumpsTheSearchAgentItselfStillGetsANoticeFollower() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: Self.seededSkillID, in: root)

        let context = try await Self.makeContext(
            registry: SkillsRegistry(roots: [root], mode: .open, watch: .service(ReloadTestSupport.GivenWatch().service)),
            followReloads: false)

        #expect(context.reloadFollower == nil)
        #expect(context.catalogNoticeFollower != nil, "followReloads names the search agent, not the notices")
    }

    @Test func eachToolOfAContextGetsTheBoardOfThatContext() throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: Self.seededSkillID, in: root)
        let context = try ResourceTestSupport.makeContext(roots: [root])

        let first = try SkillsTool.make(context: context)
        let second = try SkillsTool.make(context: context)

        #expect(first.catalogNoticeBoard === context.catalogNoticeBoard)
        #expect(second.catalogNoticeBoard === context.catalogNoticeBoard)
    }

    // MARK: - Helpers

    /// Runs `trigger`, and asserts that `session` then gets exactly one
    /// notice and no second one.
    ///
    /// After the first notice the function adds `secondAddedSkillID`, and
    /// waits for that notice. The notices come in order, thus a second notice
    /// that names only that skill proves that `trigger` posted one notice.
    ///
    /// - Parameters:
    ///   - session: The session that mounted the tool. Its sink holds no
    ///     notice before the call.
    ///   - root: The root of the tool.
    ///   - refresh: Makes the registry read a change: `reload()`, or the
    ///     event of the fake watch. It runs after `trigger` and after the
    ///     second write.
    ///   - trigger: The change under test.
    /// - Throws: Whatever `trigger` or the file write throws.
    private static func expectExactlyOneNotice(
        on session: Session, root: URL, refresh: () -> Void, after trigger: () async throws -> Void
    ) async throws {
        try await trigger()
        refresh()
        #expect(await session.notices(reaching: 1).count == 1)

        try ReloadTestSupport.writeSkillFile(id: secondAddedSkillID, in: root)
        refresh()
        let notices = await session.notices(reaching: noticeCountWithTheSecondSkill)
        #expect(notices.count == noticeCountWithTheSecondSkill)
        #expect(notices.last?.added.map(\.name) == [secondAddedSkillID])
    }

    /// The notices of one change under test and of the add of
    /// `secondAddedSkillID` after it.
    private static let noticeCountWithTheSecondSkill = 2

    /// Builds a tool over a watched registry, applies `change` to its root,
    /// and asserts that the change posts no notice.
    ///
    /// The case first waits for the reload of `change` on a stream of its
    /// own. It then adds `secondAddedSkillID`, and waits for that notice. The
    /// follower reads the reloads in order, thus the one notice proves that
    /// the reload of `change` posted nothing.
    ///
    /// - Parameter change: Writes the change under test into the root.
    /// - Throws: Whatever `change`, the fixture, or a file write throws.
    private static func expectNoNotice(after change: (URL) throws -> Void) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let session = Session()
        session.mount(fixture.tool)

        try change(fixture.root)
        fixture.registry.reload()
        try ReloadTestSupport.writeSkillFile(id: Self.secondAddedSkillID, in: fixture.root)
        fixture.registry.reload()
        let notices = await session.notices(reaching: 1)

        #expect(notices.map { $0.added.map(\.name) } == [[Self.secondAddedSkillID]])
        #expect(notices.allSatisfy { $0.removed.isEmpty && $0.changed.isEmpty })
    }

    /// Builds the metadata row of a skill that the model sees.
    ///
    /// - Parameter id: The skill id. The description names it.
    /// - Returns: The metadata row.
    private static func visibleSkill(_ id: String) -> SkillMetadata {
        SkillMetadata(id: id, description: "Does \(id).", isModelVisible: true)
    }

    /// Encodes `schema` with sorted keys, thus two equal schemas give the
    /// same bytes.
    ///
    /// - Parameter schema: The schema to encode.
    /// - Returns: The JSON bytes of the schema.
    /// - Throws: Whatever `JSONEncoder.encode(_:)` throws.
    private static func encoded(_ schema: GenerationSchema) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(schema)
    }

    /// Assembles a `SkillsToolContext` the way every `SkillsTool` factory
    /// does, with the retrieval tier and no embedder.
    ///
    /// - Parameters:
    ///   - registry: The registry the assembled context wraps.
    ///   - followReloads: Whether the assembly builds a reload follower for
    ///     the search agent. Defaults to `true`, the factories' own default.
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

    // MARK: - Fixtures

    /// A temporary root that holds `seededSkillID`, a watched registry over
    /// it, and the factory tool over that registry.
    private struct Fixture {
        /// The temporary layer root.
        let root: URL

        /// The watched registry over `root`.
        let registry: SkillsRegistry

        /// The tool the keyword-only factory builds over `registry`.
        let tool: SkillsCatalogTool

        /// Writes `seededSkillID` into a new root, and builds the registry
        /// and the tool.
        ///
        /// - Throws: Whatever the directory, the file write, or the factory
        ///   throws.
        init() async throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            try ReloadTestSupport.writeSkillFile(id: SkillsCatalogNoticeTests.seededSkillID, in: root)
            // No watcher: each test calls `reload()` after a change, which
            // rebuilds before it returns, the same rebuild as a batch of the
            // folder watch.
            registry = SkillsRegistry(roots: [root], mode: .open, watch: .none)
            tool = try await SkillsTool.make(registry: registry)
        }

        /// Deletes the temporary root.
        func remove() {
            try? FileManager.default.removeItem(at: root)
        }
    }

    /// A session sink that keeps each catalog notice, in post order.
    private actor NoticeSink: OperationEventSink, CatalogNoticeSink {
        /// Each notice, in post order.
        private(set) var notices: [CatalogChangeNotice] = []

        /// The waits of `waitUntil(count:)`: the count, and the wait to
        /// resume when the sink holds that many notices.
        private var waiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

        /// Returns when the sink holds a minimum of `count` notices. The post
        /// of a notice resumes it, thus the wait has no time limit.
        ///
        /// - Parameter count: The number of notices to wait for.
        func waitUntil(count: Int) async {
            guard notices.count < count else { return }
            await withCheckedContinuation { continuation in waiters.append((count, continuation)) }
        }

        /// Drops `event`: these cases read only the notices.
        ///
        /// - Parameter event: The event.
        func post(event: OperationEvent) {}

        /// Keeps `notice`.
        ///
        /// - Parameter notice: The notice.
        func post(catalogNotice notice: CatalogChangeNotice) {
            notices.append(notice)
            let ready = waiters.filter { $0.count <= notices.count }
            waiters.removeAll { $0.count <= notices.count }
            for waiter in ready {
                waiter.continuation.resume()
            }
        }
    }

    /// One session: its registry, its run plane, its sink and its mount site.
    private struct Session {
        /// The work registry of the session. A close makes it leave the board.
        let registry: WorkRegistry

        /// The run plane of the session.
        let runPlane: RunPlane

        /// The session sink, which keeps each notice.
        let sink: NoticeSink

        /// The mount site of the session.
        let site: MountSite

        /// Makes a root session with a new id.
        init() {
            let sessionID = ULID()
            registry = WorkRegistry(sessionID: sessionID)
            runPlane = RunPlane(userPresence: .interactive, workRegistry: registry)
            sink = NoticeSink()
            site = MountSite(sessionID: sessionID, runPlane: runPlane, sink: sink, inlineSettleGrace: GraphQLTestSupport.hostSettleGrace, correctiveRetryCap: nil, personNoticeSink: DroppingPersonNoticeSink())
        }

        /// Makes a session from its parts.
        ///
        /// - Parameters:
        ///   - registry: The work registry of the session.
        ///   - runPlane: The run plane of the session.
        ///   - sink: The session sink.
        ///   - site: The mount site of the session.
        private init(registry: WorkRegistry, runPlane: RunPlane, sink: NoticeSink, site: MountSite) {
            self.registry = registry
            self.runPlane = runPlane
            self.sink = sink
            self.site = site
        }

        /// Makes a child session of this session, the way a call of this
        /// session starts a subagent.
        ///
        /// - Returns: The child session.
        func makeChild() -> Session {
            let context = ToolContext(
                sessionID: registry.sessionID, runPlane: runPlane, sink: sink, tool: SkillsTool.toolName,
                op: SkillsCatalogNoticeTests.childStartOp, completionToken: RunPlane.makeCompletionToken(),
                isCancelled: { false }, inlineSettleGrace: GraphQLTestSupport.hostSettleGrace, correctiveRetryCap: nil, personNoticeSink: DroppingPersonNoticeSink())
            let childID = ULID()
            let childRegistry = WorkRegistry(sessionID: childID)
            let childRunPlane = RunPlane(userPresence: .interactive, workRegistry: childRegistry)
            let childSink = NoticeSink()
            let childSite = context.childSite(sessionID: childID, runPlane: childRunPlane, sink: childSink)
            return Session(registry: childRegistry, runPlane: childRunPlane, sink: childSink, site: childSite)
        }

        /// Mounts `tool` on this session, as a host does at session start.
        ///
        /// - Parameter tool: The tool to mount.
        func mount(_ tool: any Tool) {
            _ = ToolMounting.makeWrapped(tool: tool, site: site, configuration: .synchronous)
        }

        /// Waits until the sink holds at least `count` notices: the post of
        /// a notice ends the wait, with no time limit.
        ///
        /// - Parameter count: The number of notices to wait for.
        /// - Returns: The notices the sink holds at the end of the wait.
        func notices(reaching count: Int) async -> [CatalogChangeNotice] {
            await sink.waitUntil(count: count)
            return await sink.notices
        }
    }
}
