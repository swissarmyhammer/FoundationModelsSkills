import FolderWatch
import FolderWatchTestSupport
import Foundation
import FoundationModelsExtras
import FoundationModelsSkills
import Testing

/// Shared reload/watcher test-support helpers for `HotReloadTests` and
/// `SkillsRegistryReloadTests`: the count-only event tally, the forwarding
/// of one reload stream into a search agent, the generic deadline-polling
/// loop, the "exactly one event" assertion, and the `SKILL.md` fixture-writing helpers -- each
/// previously reimplemented in parallel across the two files (review
/// findings, 2026-07-29 21:57).
///
/// The marketplace suites also use the `SKILL.md` helpers, so that the test
/// target has one builder of `SKILL.md` text.
enum ReloadTestSupport {
    /// The grouping latency of the real folder watcher of the tests that
    /// still wait on a real watch: 200 ms.
    ///
    /// OPEN POINT (coordinator, 2026-12-07): this value has no source. It is
    /// the quiet period of the earlier `DotfolderWatcher`, a choice and no
    /// measurement. FolderWatch is to give one default with a measurement as
    /// its source. The tests with a real watch move to `GivenFolderEvents`
    /// (a card after this one); the fake events need no real latency.
    static let groupingLatency = Duration.milliseconds(groupingLatencyMilliseconds)

    /// The milliseconds of ``groupingLatency``: the open point above.
    private static let groupingLatencyMilliseconds = 200

    /// The one real folder watcher of the tests, as a host has one.
    static let folderWatcher = FolderWatcher(groupingLatency: groupingLatency)

    /// A folder watcher whose events the test gives (`GivenFolderEvents`),
    /// with a clock that the test owns: no real FSEvents stream and no wait
    /// for a time.
    struct GivenWatch {
        /// The events of the test.
        let events = GivenFolderEvents()

        /// The watcher to give a registry.
        let watcher: FolderWatcher

        init() {
            watcher = FolderWatcher(events: events, groupingLatency: ReloadTestSupport.groupingLatency, clock: GivenClock())
        }

        /// Makes the watch of `root` live: waits for the marker of the
        /// watcher, and gives its event. The registry then reads again.
        ///
        /// - Parameter root: The watched root.
        func makeLive(_ root: URL) async {
            _ = await events.nextMarker()
            events.give(markerOf: root)
        }
    }

    // MARK: - Event tally

    /// Counts the events that a subscription observed.
    ///
    /// ``settle(_:of:in:)`` adds and removes a marker skill. The two events
    /// of the marker are not in `count`.
    actor EventTally {
        /// The number of observed events, without the events of the marker.
        private(set) var count = 0

        /// Whether the last observed event had the marker skill.
        private(set) var showsMarker = false

        /// Records one more observed event.
        ///
        /// - Parameter skillIDs: The ids of the skills that the event gives.
        func record(skillIDs: [String]) {
            let hasMarker = skillIDs.contains(markerSkillID)
            if hasMarker == showsMarker {
                count += 1
            } else {
                showsMarker = hasMarker
            }
        }
    }

    /// Starts a background task that iterates `stream`
    /// and records one event into `tally` per element.
    ///
    /// The caller evaluates `stream` on its own thread -- `registry.onReload`
    /// or `registry.commandUpdates` passed as the argument -- so the
    /// subscription is registered before the task is created. A subscription
    /// made inside the task registers only when the task first runs, and
    /// under a loaded cooperative pool that can be later than the watcher's
    /// first publication; the publication is then lost, and every wait on
    /// it times out.
    ///
    /// - Parameters:
    ///   - stream: The already-subscribed stream to iterate.
    ///   - tally: The tally each element is recorded into.
    /// - Returns: The subscription task; the caller cancels it once done
    ///   observing.
    static func tally(_ stream: AsyncStream<[SkillMetadata]>, into tally: EventTally) -> Task<Void, Never> {
        Task {
            for await metadata in stream { await tally.record(skillIDs: metadata.map(\.id)) }
        }
    }

    /// Starts a background task that records one event into `tally` for each
    /// list of slash commands, as ``tally(_:into:)`` does for the metadata.
    ///
    /// - Parameters:
    ///   - stream: The already-subscribed stream to iterate, or `nil` for a
    ///     stream that is absent, which records nothing.
    ///   - tally: The tally each element is recorded into.
    /// - Returns: The subscription task; the caller cancels it once done
    ///   observing.
    static func tally(_ stream: AsyncStream<[SlashCommand]>?, into tally: EventTally) -> Task<Void, Never> {
        Task {
            guard let stream else { return }
            for await commands in stream { await tally.record(skillIDs: commands.map(\.name)) }
        }
    }

    /// Starts a background task that iterates `stream`, forwards each
    /// published metadata list into `agent.update(items:)`, and records one
    /// event into `tally` for each forward -- the wiring that a real host is
    /// responsible for.
    ///
    /// The caller evaluates `stream` on its own thread, for the reason
    /// ``tally(_:into:)`` gives.
    ///
    /// `HotReloadTests` and `MarketplaceEndToEndTests` both prove that one
    /// change gives the searcher exactly one `update(items:)` call, thus the
    /// helper is here and not in one of the two suites.
    ///
    /// - Parameters:
    ///   - stream: The already-subscribed reload stream to iterate.
    ///   - agent: The search agent each publication is forwarded to.
    ///   - tally: The tally each forward is recorded into.
    /// - Returns: The subscription task; the caller cancels it once done
    ///   observing.
    static func forward(
        _ stream: AsyncStream<[SkillMetadata]>, to agent: SkillSearchAgent, recordingInto tally: EventTally
    ) -> Task<Void, Never> {
        Task {
            for await metadata in stream {
                await agent.update(items: metadata)
                await tally.record(skillIDs: metadata.map(\.id))
            }
        }
    }

    // MARK: - Generic polling

    /// The number of milliseconds of ``pollPeriod``. The literal is named
    /// here, because a literal inside the `.milliseconds(_:)` call is a
    /// magic number.
    private static let pollPeriodMilliseconds = 10

    /// How long ``poll(_:until:timeout:)`` waits between two reads of the
    /// value. Short against every timeout that a caller gives, thus a wait
    /// ends soon after the value it waits for arrives.
    private static let pollPeriod: Duration = .milliseconds(pollPeriodMilliseconds)

    /// Polls `getter`'s result until `predicate` accepts it or `timeout`
    /// elapses.
    ///
    /// - Parameters:
    ///   - getter: Reads the current value to test.
    ///   - predicate: Whether the current value satisfies the wait.
    ///   - timeout: How long to keep polling before giving up.
    /// - Returns: The last observed value, whether or not it satisfied
    ///   `predicate`.
    static func poll<T>(_ getter: () async -> T, until predicate: (T) -> Bool, timeout: Duration) async -> T {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        var current = await getter()
        while !predicate(current), ContinuousClock.now < deadline {
            try? await Task.sleep(for: pollPeriod)
            current = await getter()
        }
        return current
    }

    /// Waits until the root `cursor` of an endpoint moves past a cursor.
    ///
    /// The root `cursor` changes when the change log takes an event, thus a
    /// subscription after `start` then replays that event with no wait.
    ///
    /// - Parameters:
    ///   - start: The cursor that the wait must see move.
    ///   - cursor: Reads the root `cursor` of the endpoint.
    /// - Returns: The newest cursor, which is not `start`.
    /// - Throws: A failure of `#require` when the cursor does not move in
    ///   ``expectedSignalTimeout``.
    @discardableResult
    static func newestCursor(after start: String, reading cursor: () async throws -> String) async throws -> String {
        let newest = await poll(
            { (try? await cursor()) ?? start }, until: { newest in newest != start }, timeout: expectedSignalTimeout)
        try #require(newest != start)
        return newest
    }

    /// The number of seconds of ``expectedSignalTimeout``. The literal is
    /// named here, because a literal inside the `.seconds(_:)` call is a
    /// magic number.
    private static let expectedSignalTimeoutSeconds = 10

    /// How long a wait gives an expected publication before it treats the
    /// absence as a failure. The value is generous against the scheduler
    /// jitter of a loaded parallel run.
    ///
    /// `HotReloadTests` and `SkillsRegistryReloadTests` read this one value,
    /// thus neither suite holds a private copy of it.
    static let expectedSignalTimeout: Duration = .seconds(expectedSignalTimeoutSeconds)

    /// Waits until `tally` holds a minimum of `count` events.
    ///
    /// - Parameters:
    ///   - tally: The tally to read.
    ///   - count: The number of events to wait for. The default is one.
    static func expectEvent(_ tally: EventTally, reaching count: Int = 1) async {
        let reached = await poll({ await tally.count }, until: { $0 >= count }, timeout: expectedSignalTimeout)
        #expect(reached >= count)
    }

    /// Asserts that exactly one new event lands on `tally` after `baseline`.
    ///
    /// The function waits for the event, and then for ``settle(_:of:in:)``.
    /// Thus the count is final when the function reads it, and no case waits a
    /// fixed time for an event that must not come.
    ///
    /// - Parameters:
    ///   - tally: The tally to assert against.
    ///   - baseline: The count observed before the action under test. The
    ///     default is `0`, for a tally that the action started empty.
    ///   - registry: The registry that gives the events.
    ///   - root: The root of a layer of `registry`.
    /// - Throws: Whatever ``settle(_:of:in:)`` throws.
    static func expectExactlyOneEvent(
        _ tally: EventTally, since baseline: Int = 0, of registry: SkillsRegistry, in root: URL
    ) async throws {
        await expectEvent(tally, reaching: baseline + 1)
        try await settle([tally], of: registry, in: root)
        #expect(await tally.count == baseline + 1)
    }

    /// Asserts that no new event lands on `tally` after `baseline`.
    ///
    /// - Parameters:
    ///   - tally: The tally to assert against.
    ///   - baseline: The count observed before the action under test. The
    ///     default is `0`, for a tally that the action started empty.
    ///   - registry: The registry that gives the events.
    ///   - root: The root of a layer of `registry`.
    /// - Throws: Whatever ``settle(_:of:in:)`` throws.
    static func expectNoEvent(
        _ tally: EventTally, since baseline: Int = 0, of registry: SkillsRegistry, in root: URL
    ) async throws {
        try await settle([tally], of: registry, in: root)
        #expect(await tally.count == baseline)
    }

    /// The id of the skill that ``settle(_:of:in:)`` adds and removes.
    static let markerSkillID = "settle-marker"

    /// Waits until each tally holds every event of the files that are in the
    /// layers now.
    ///
    /// The first `reload()` publishes each difference that is on the disk. A
    /// rebuild that finds no difference publishes nothing, thus a late signal
    /// of the watcher gives no event after it. The function then adds a marker
    /// skill, and waits until each tally saw it. A stream gives its events in
    /// order, thus each tally then holds all the events before the marker. At
    /// the end the function removes the marker, and waits for that event too.
    ///
    /// The marker comes into the root, and goes out of it, with one rename.
    /// Thus no rebuild finds a part of it. It is hidden from the model, thus
    /// no search of the model gives it.
    ///
    /// - Parameters:
    ///   - tallies: The tallies that follow `registry`.
    ///   - registry: The registry that gives the events.
    ///   - root: The root of a layer of `registry`.
    /// - Throws: The error of a file operation.
    static func settle(_ tallies: [EventTally], of registry: SkillsRegistry, in root: URL) async throws {
        let outside = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: outside) }
        try writeSkillFile(
            id: markerSkillID, in: outside, extraFrontmatter: "disable-model-invocation: true\n")
        let outsideMarker = outside.appendingPathComponent(markerSkillID, isDirectory: true)
        let marker = root.appendingPathComponent(markerSkillID, isDirectory: true)

        registry.reload()
        try FileManager.default.moveItem(at: outsideMarker, to: marker)
        registry.reload()
        await expectMarker(true, on: tallies)
        try FileManager.default.moveItem(at: marker, to: outsideMarker)
        registry.reload()
        await expectMarker(false, on: tallies)
    }

    /// Waits until the last event of each tally has, or does not have, the
    /// marker skill.
    ///
    /// - Parameters:
    ///   - isShown: Whether the last event must have the marker.
    ///   - tallies: The tallies to read.
    private static func expectMarker(_ isShown: Bool, on tallies: [EventTally]) async {
        for tally in tallies {
            let shows = await poll(
                { await tally.showsMarker }, until: { $0 == isShown }, timeout: expectedSignalTimeout)
            #expect(shows == isShown)
        }
    }

    /// Writes a change that a registry which does not watch `root` must not
    /// see, and waits until a watcher of `root` saw it.
    ///
    /// The function makes a control registry that watches `root`. The reload
    /// of the control registry is the signal that the change of the disk
    /// reached a watcher. The caller then reads its own registry.
    ///
    /// - Parameters:
    ///   - root: The root that the control registry watches.
    ///   - change: Writes one change of a skill into `root`.
    /// - Throws: Whatever `change` throws.
    static func waitForAControlWatcher(of root: URL, after change: () throws -> Void) async throws {
        let control = SkillsRegistry(roots: [root], mode: .open, folderWatcher: ReloadTestSupport.folderWatcher)
        let tally = EventTally()
        let subscription = Self.tally(control.onReload, into: tally)
        defer { subscription.cancel() }
        try change()
        await expectEvent(tally)
        withExtendedLifetime(control) {}
    }

    // MARK: - Fixture file helpers

    /// Builds a minimal but structurally valid `SKILL.md` for `id`.
    ///
    /// - Parameters:
    ///   - id: The skill id the frontmatter's `name:` field carries.
    ///   - descriptionSuffix: Text appended to `description:`, so successive
    ///     calls with different suffixes produce distinguishable metadata.
    ///     Defaults to empty.
    ///   - extraFrontmatter: Additional raw frontmatter lines (each already
    ///     newline-terminated) inserted before the closing `---`, or empty
    ///     for none. Defaults to empty.
    ///   - body: The body text, or `nil` for the default `"Body text for
    ///     \(id)."`.
    /// - Returns: The `SKILL.md` file contents.
    static func skillFileContents(
        id: String, descriptionSuffix: String = "", extraFrontmatter: String = "", body: String? = nil
    ) -> String {
        "---\nname: \(id)\ndescription: reload fixture \(descriptionSuffix)\n\(extraFrontmatter)---\n"
            + "\(body ?? "Body text for \(id).")\n"
    }

    /// Writes `id/SKILL.md` directly under `directory`, creating the skill's
    /// own subdirectory first if it does not already exist.
    ///
    /// - Parameters:
    ///   - id: The skill id -- both the subdirectory name and the
    ///     frontmatter's `name:` field.
    ///   - directory: The root to write under.
    ///   - descriptionSuffix: Forwarded to
    ///     `skillFileContents(id:descriptionSuffix:extraFrontmatter:body:)`.
    ///     Defaults to empty.
    ///   - extraFrontmatter: Forwarded to
    ///     `skillFileContents(id:descriptionSuffix:extraFrontmatter:body:)`.
    ///     Defaults to empty.
    ///   - body: Forwarded to
    ///     `skillFileContents(id:descriptionSuffix:extraFrontmatter:body:)`.
    ///     Defaults to `nil`.
    /// - Throws: Whatever `FileManager.createDirectory` or `String.write`
    ///   throws.
    static func writeSkillFile(
        id: String, in directory: URL, descriptionSuffix: String = "", extraFrontmatter: String = "",
        body: String? = nil
    ) throws {
        let skillDirectory = directory.appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: skillDirectory, withIntermediateDirectories: true)
        try Self.skillFileContents(
            id: id, descriptionSuffix: descriptionSuffix, extraFrontmatter: extraFrontmatter, body: body
        )
        .write(to: skillDirectory.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    }
}
