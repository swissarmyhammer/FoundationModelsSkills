import DotfolderWatchTestSupport
import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The `changes(after:)` subscription and the root `cursor` of the `skills`
/// endpoint: rule 9 of EXTRAS-9, fed from the reloads of the registry.
///
/// A test of one file change uses ``FolderFixture``: a registry over one
/// folder, which watches it by default, thus a write to `SKILL.md` reloads
/// it. A test that needs one reload of several changes, or a reload that
/// changes nothing, uses ``ProviderFixture``: a registry that does not watch,
/// and that rebuilds one time for each ``ProviderFixture/reload()``, whatever
/// the files hold then.
struct SkillsGraphChangesTests {
    // MARK: - Constants

    /// The skill that each fixture holds at the start.
    private static let firstSkillID = "alpha"

    /// The second skill that ``ProviderFixture`` holds at the start.
    private static let secondSkillID = "bravo"

    /// A skill that a test adds.
    private static let addedSkillID = "charlie"

    /// Another skill that a test adds after ``addedSkillID``.
    private static let laterSkillID = "delta"

    /// The code of a cursor that the endpoint cannot resume after.
    private static let resyncCode = "RESYNC_REQUIRED"

    /// A text that is not a cursor.
    private static let notACursor = "not-a-cursor"

    /// The number of changes that the change log keeps in
    /// ``aReaderFarBehindGetsTheNewestChangeOfEachSkill()``: one for each of
    /// its two skills.
    private static let newestChangeCount = 2

    /// The text between the epoch and the sequence number of a cursor of the
    /// toolkit change log, whose wire form is `<epoch>:<sequence>`.
    private static let cursorSeparator: Character = ":"

    // MARK: - added, changed, removed

    /// A new `SKILL.md` in the watched folder gives one event with its id in
    /// `added`.
    @Test func addingASkillFileGivesItsIDInAdded() async throws {
        let fixture = try FolderFixture()
        defer { fixture.remove() }
        let start = try await fixture.liveCursor()

        try ReloadTestSupport.writeSkillFile(id: Self.addedSkillID, in: fixture.root)
        fixture.give(changeOf: Self.addedSkillID)
        let event = try await fixture.endpoint.firstEvent(after: start)

        #expect(event.ids == ChangedIDs(added: [Self.addedSkillID]))
    }

    /// An edit of a `SKILL.md` in the watched folder gives one event with
    /// its id in `changed`.
    @Test func editingASkillFileGivesItsIDInChanged() async throws {
        let fixture = try FolderFixture()
        defer { fixture.remove() }
        let start = try await fixture.liveCursor()

        try ReloadTestSupport.writeSkillFile(id: Self.firstSkillID, in: fixture.root, body: "An edited body.")
        fixture.give(changeOf: "\(Self.firstSkillID)/SKILL.md")
        let event = try await fixture.endpoint.firstEvent(after: start)

        #expect(event.ids == ChangedIDs(changed: [Self.firstSkillID]))
    }

    /// The removal of a skill folder from the watched folder gives one event
    /// with its id in `removed`.
    @Test func removingASkillFolderGivesItsIDInRemoved() async throws {
        let fixture = try FolderFixture()
        defer { fixture.remove() }
        let start = try await fixture.liveCursor()

        try FileManager.default.removeItem(at: fixture.root.appendingPathComponent(Self.firstSkillID))
        fixture.give(changeOf: Self.firstSkillID)
        let event = try await fixture.endpoint.firstEvent(after: start)

        #expect(event.ids == ChangedIDs(removed: [Self.firstSkillID]))
    }

    /// A skill that its `enabled` key turns off is still a skill of the
    /// endpoint, thus turning it off changes it and removes nothing.
    @Test func turningASkillOffGivesItsIDInChanged() async throws {
        let fixture = try FolderFixture()
        defer { fixture.remove() }
        let start = try await fixture.liveCursor()

        try ReloadTestSupport.writeSkillFile(
            id: Self.firstSkillID, in: fixture.root, extraFrontmatter: "enabled: false\n")
        fixture.give(changeOf: "\(Self.firstSkillID)/SKILL.md")
        let event = try await fixture.endpoint.firstEvent(after: start)

        #expect(event.ids == ChangedIDs(changed: [Self.firstSkillID]))
    }

    // MARK: - One event for each reload

    /// One reload of several changes gives one event that lists each of
    /// them, and no second event.
    @Test func oneReloadOfSeveralChangesGivesOneEvent() async throws {
        let fixture = try ProviderFixture()
        defer { fixture.remove() }
        let start = try await fixture.endpoint.cursor()

        try ReloadTestSupport.writeSkillFile(id: Self.addedSkillID, in: fixture.root)
        try ReloadTestSupport.writeSkillFile(id: Self.firstSkillID, in: fixture.root, body: "An edited body.")
        try FileManager.default.removeItem(at: fixture.root.appendingPathComponent(Self.secondSkillID))
        fixture.reload()
        let event = try await fixture.endpoint.firstEvent(after: start)

        #expect(
            event.ids
                == ChangedIDs(
                    added: [Self.addedSkillID], changed: [Self.firstSkillID], removed: [Self.secondSkillID]))
        #expect(try await fixture.endpoint.cursor() == event.cursor)
    }

    /// A rebuild that changes no skill gives no event: the first event after it is the one of the next rebuild that
    /// changes a skill.
    @Test func aReloadWithNoDifferenceGivesNoEvent() async throws {
        let fixture = try ProviderFixture()
        defer { fixture.remove() }
        let start = try await fixture.endpoint.cursor()

        fixture.reload()
        fixture.registry.reload()
        try ReloadTestSupport.writeSkillFile(id: Self.addedSkillID, in: fixture.root)
        fixture.reload()
        let event = try await fixture.endpoint.firstEvent(after: start)

        #expect(event.ids == ChangedIDs(added: [Self.addedSkillID]))
    }

    /// A registry that does not watch gets one change log entry after a
    /// write and one `reload()`.
    @Test func aWriteAndReloadOnARegistryThatDoesNotWatchGivesOneEvent() async throws {
        let fixture = try FolderFixture(watched: false)
        defer { fixture.remove() }
        let start = try await fixture.endpoint.cursor()

        try ReloadTestSupport.writeSkillFile(id: Self.addedSkillID, in: fixture.root)
        fixture.registry.reload()
        let event = try await fixture.endpoint.firstEvent(after: start)

        #expect(event.ids == ChangedIDs(added: [Self.addedSkillID]))
        #expect(try await fixture.endpoint.cursor() == event.cursor)
    }

    // MARK: - Resume after a cursor

    /// `changes(after:)` gives only the events after the cursor.
    @Test func changesAfterACursorGivesOnlyTheLaterEvents() async throws {
        let fixture = try ProviderFixture()
        defer { fixture.remove() }
        let start = try await fixture.endpoint.cursor()
        try ReloadTestSupport.writeSkillFile(id: Self.addedSkillID, in: fixture.root)
        fixture.reload()
        let earlier = try await fixture.endpoint.firstEvent(after: start)

        try ReloadTestSupport.writeSkillFile(id: Self.laterSkillID, in: fixture.root)
        fixture.reload()
        let later = try await fixture.endpoint.firstEvent(after: earlier.cursor)

        #expect(later.ids == ChangedIDs(added: [Self.laterSkillID]))
    }

    /// A reader that is far behind gets only the newest change of each
    /// skill, in the order of the reloads, and no `RESYNC_REQUIRED`: the edit
    /// of a skill takes the place of its add.
    @Test func aReaderFarBehindGetsTheNewestChangeOfEachSkill() async throws {
        let fixture = try ProviderFixture()
        defer { fixture.remove() }
        let start = try await fixture.endpoint.cursor()
        try ReloadTestSupport.writeSkillFile(id: Self.addedSkillID, in: fixture.root)
        fixture.reload()
        let added = try await fixture.endpoint.firstEvent(after: start)
        try ReloadTestSupport.writeSkillFile(id: Self.addedSkillID, in: fixture.root, body: "An edited body.")
        fixture.reload()
        let edited = try await fixture.endpoint.firstEvent(after: added.cursor)
        try ReloadTestSupport.writeSkillFile(id: Self.laterSkillID, in: fixture.root)
        fixture.reload()
        _ = try await fixture.endpoint.firstEvent(after: edited.cursor)

        let events = try await fixture.endpoint.events(Self.newestChangeCount, after: start)

        #expect(
            events.map(\.ids) == [ChangedIDs(changed: [Self.addedSkillID]), ChangedIDs(added: [Self.laterSkillID])])
    }

    // MARK: - RESYNC_REQUIRED

    /// A text that is not a cursor gives `RESYNC_REQUIRED`.
    @Test func aTextThatIsNotACursorGivesResyncRequired() async throws {
        let fixture = try ProviderFixture()
        defer { fixture.remove() }

        let codes = try await fixture.endpoint.codes(after: Self.notACursor)

        #expect(codes == [Self.resyncCode])
    }

    /// A cursor of another endpoint instance has another epoch, and gives
    /// `RESYNC_REQUIRED`.
    @Test func aCursorOfAnotherEpochGivesResyncRequired() async throws {
        let fixture = try ProviderFixture()
        defer { fixture.remove() }
        let other = Endpoint(graph: try SkillsGraph(registry: fixture.registry))

        let codes = try await fixture.endpoint.codes(after: try await other.cursor())

        #expect(codes == [Self.resyncCode])
    }

    /// A cursor after the newest event gives `RESYNC_REQUIRED`.
    @Test func aCursorAfterTheNewestEventGivesResyncRequired() async throws {
        let fixture = try ProviderFixture()
        defer { fixture.remove() }
        let newest = try await fixture.endpoint.cursor()

        let codes = try await fixture.endpoint.codes(after: try Self.cursor(after: newest))

        #expect(codes == [Self.resyncCode])
    }

    // MARK: - Lifetime

    /// The task that feeds the change log holds no reference to the endpoint,
    /// thus the endpoint goes away with its last holder, also over a registry
    /// that reloads.
    @Test func theEndpointOfAReloadingRegistryIsReleased() throws {
        let fixture = try ProviderFixture()
        defer { fixture.remove() }
        weak var released: SkillsGraph?

        do {
            let graph = try SkillsGraph(registry: fixture.registry)
            released = graph
        }

        #expect(released == nil)
    }

    // MARK: - The diff

    /// The diff of two snapshots lists each added, changed and removed id,
    /// sorted.
    @Test func theDiffListsEachKindOfChangeSorted() {
        let previous = ["b": 1, "c": 1, "x": 1, "y": 1]
        let next = ["a": 1, "b": 2, "c": 2, "d": 1]

        let event = SkillChangeFeed.changes(from: previous, to: next)

        #expect(event == ChangedIDs(added: ["a", "d"], changed: ["b", "c"], removed: ["x", "y"]))
    }

    /// The diff of two equal snapshots is no event.
    @Test func theDiffOfEqualSnapshotsIsNoEvent() {
        let snapshot = ["a": 1, "b": 2]

        #expect(SkillChangeFeed.changes(from: snapshot, to: snapshot) == nil)
    }

    // MARK: - Helpers

    /// Gives a cursor after another one: the same epoch, and the next
    /// sequence number.
    ///
    /// The cursor is opaque to a client. This test reads the wire form of
    /// the toolkit change log, `<epoch>:<sequence>`, only to make a cursor
    /// that no event has yet.
    ///
    /// - Parameter cursor: The cursor.
    /// - Returns: The cursor of the next sequence number.
    /// - Throws: A failure of `#require` when the text is not of that form.
    private static func cursor(after cursor: String) throws -> String {
        let separator = try #require(cursor.lastIndex(of: cursorSeparator))
        let sequence = try #require(UInt64(cursor[cursor.index(after: separator)...]))
        return "\(cursor[..<separator])\(cursorSeparator)\(sequence + 1)"
    }

    /// One event of the `changes` subscription.
    private struct ChangeEvent {
        /// The cursor that resumes after the event.
        let cursor: String

        /// The ids of the event.
        let ids: ChangedIDs

        /// Reads the event of a response.
        ///
        /// - Parameter text: The JSON text of the response.
        /// - Throws: A failure of `#require` when the response has no event.
        init(response text: String) throws {
            let event = try GraphQLTestSupport.changeEvent(in: text)
            cursor = try #require(event["cursor"] as? String)
            _ = try #require(event["at"] as? String)
            ids = Self.ids(of: event)
        }

        /// Reads the ids of an event object.
        ///
        /// - Parameter event: The event object.
        /// - Returns: The ids.
        private static func ids(of event: [String: Any]) -> ChangedIDs {
            ChangedIDs(
                added: event["added"] as? [String] ?? [], changed: event["changed"] as? [String] ?? [],
                removed: event["removed"] as? [String] ?? [])
        }
    }

    /// The endpoint under test, with the calls that the tests make.
    private struct Endpoint {
        /// The selection of each field of a `SkillChange`.
        private static let eventFields = "cursor at added changed removed"

        /// The endpoint.
        let graph: SkillsGraph

        /// Queries the root `cursor`.
        ///
        /// - Returns: The cursor of the newest event.
        /// - Throws: An error of the endpoint, or a failure of `#require`.
        func cursor() async throws -> String {
            try await GraphQLTestSupport.cursor(of: graph)
        }

        /// Gives the first event after a cursor.
        ///
        /// The subscription `changes(after:)` replays an event that the change
        /// log already has, and else waits for the next one, thus the test
        /// waits for the event itself and not for a time.
        ///
        /// - Parameter start: The cursor to resume after.
        /// - Returns: The first event after the cursor.
        /// - Throws: An error of the endpoint, or a failure of `#require`.
        func firstEvent(after start: String) async throws -> ChangeEvent {
            try await ChangeEvent(
                response: GraphQLTestSupport.firstChangesResponse(after: start, selection: Self.eventFields, in: graph))
        }

        /// Gives the first events after a cursor, in the order of the
        /// subscription.
        ///
        /// - Parameters:
        ///   - count: The number of events to read.
        ///   - start: The cursor to resume after.
        /// - Returns: The events. The list is shorter than `count` when the
        ///   subscription ends first.
        /// - Throws: An error of the endpoint, or a failure of `#require`.
        func events(_ count: Int, after start: String) async throws -> [ChangeEvent] {
            let query = "subscription { changes(after: \"\(start)\") { \(Self.eventFields) } }"
            let stream = try await graph.subscribe(query: query, variables: [:], operationName: nil, viewer: nil)
            return try await stream.prefix(count).reduce(into: []) { events, response in
                events.append(try ChangeEvent(response: response))
            }
        }

        /// Gives the error codes of a subscription after a cursor.
        ///
        /// - Parameter cursor: The cursor to resume after.
        /// - Returns: The `extensions.code` of each error of the first
        ///   response.
        /// - Throws: An error of the endpoint, or a failure of `#require`.
        func codes(after cursor: String) async throws -> [String] {
            try await GraphQLTestSupport.codes(
                of: GraphQLTestSupport.firstChangesResponse(after: cursor, selection: "cursor", in: graph))
        }
    }

    /// A temporary folder with ``firstSkillID``, a registry over it, and the
    /// endpoint over that registry.
    private struct FolderFixture {
        /// The temporary layer root.
        let root: URL

        /// The registry under the endpoint.
        let registry: SkillsRegistry

        /// The endpoint under test.
        let endpoint: Endpoint

        /// The fake watch of the root, or `nil` for a registry that does not
        /// watch.
        let watch: ReloadTestSupport.GivenWatch?

        /// Writes the skill into a new root, and builds the endpoint.
        ///
        /// - Parameter watched: Whether the registry watches the root, with
        ///   the events that the test gives. The default is `true`.
        /// - Throws: Whatever the directory, the file write, or the schema
        ///   builder throws.
        init(watched: Bool = true) throws {
            root = try WatcherTestSupport.makeTempDirectory()
            try ReloadTestSupport.writeSkillFile(id: SkillsGraphChangesTests.firstSkillID, in: root)
            let watch = watched ? ReloadTestSupport.GivenWatch() : nil
            self.watch = watch
            registry = SkillsRegistry(roots: [root], mode: .open, watch: watch.map { .service($0.service) } ?? .none)
            endpoint = Endpoint(graph: try SkillsGraph(registry: registry))
        }

        /// Makes the watch live, and gives the cursor after the read of the
        /// live batch.
        ///
        /// The live batch reads the catalog again; it changes nothing, thus
        /// the change log has no event of it.
        ///
        /// - Returns: The cursor of the newest event.
        /// - Throws: An error of the endpoint.
        func liveCursor() async throws -> String {
            await watch?.makeLive(of: registry)
            return try await endpoint.cursor()
        }

        /// Sends the change of a path below the root.
        ///
        /// - Parameter relativePath: The changed file or folder, relative to
        ///   the root.
        func give(changeOf relativePath: String) {
            watch?.events.sendChange(ofLayerRoot: root, relativePaths: [relativePath])
        }

        /// Deletes the temporary root.
        func remove() {
            try? FileManager.default.removeItem(at: root)
        }
    }

    /// A temporary folder with ``firstSkillID`` and ``secondSkillID``, a
    /// registry over it that reloads one time for each ``reload()``, and the
    /// endpoint over that registry.
    ///
    /// The registry does not watch the folder. A fake marketplace provider
    /// with no layer backs it, and each update of the provider runs the same
    /// rebuild that a file change runs. Thus several file changes give one
    /// reload, and a rebuild with no file change gives no reload.
    private struct ProviderFixture {
        /// The temporary layer root.
        let root: URL

        /// The provider whose updates reload the registry.
        let provider = FakeMarketplaceProvider(layers: [])

        /// The registry under the endpoint.
        let registry: SkillsRegistry

        /// The endpoint under test.
        let endpoint: Endpoint

        /// Writes the skills into a new root, and builds the endpoint.
        ///
        /// - Throws: Whatever the directory, a file write, or the schema
        ///   builder throws.
        init() throws {
            root = try WatcherTestSupport.makeTempDirectory()
            try ReloadTestSupport.writeSkillFile(id: SkillsGraphChangesTests.firstSkillID, in: root)
            try ReloadTestSupport.writeSkillFile(id: SkillsGraphChangesTests.secondSkillID, in: root)
            var stack = DotfolderStack(name: "skills", workingDirectory: root, environment: [:])
            stack.layers = [DotfolderStack.Layer(source: .project, root: root)]
            registry = SkillsRegistry(marketplaces: provider, stack: stack, mode: .open, watch: .none)
            endpoint = Endpoint(graph: try SkillsGraph(registry: registry))
        }

        /// Reloads the registry one time.
        func reload() {
            provider.publish(layers: [])
        }

        /// Deletes the temporary root.
        func remove() {
            try? FileManager.default.removeItem(at: root)
        }
    }
}
