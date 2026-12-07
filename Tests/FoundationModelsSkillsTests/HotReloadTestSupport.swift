import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Synchronization

/// The fixture-directory helper of `HotReloadTests`, which drives a
/// temporary `.skills` root on the disk. The test gives the events of its
/// watch (`ReloadTestSupport.GivenWatch`). The live-model twin,
/// `HotReloadLiveTests`, is in the nested `IntegrationTests` package and has
/// its own copy of this helper (`TemporaryDirectory`).
enum HotReloadTestSupport {
    /// Creates a fresh, empty temporary directory for a test root, so one
    /// test's filesystem activity can never be observed by another.
    ///
    /// - Throws: Whatever `FileManager.createDirectory` throws.
    /// - Returns: The new directory's URL.
    static func makeTempDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

/// A deterministic `PooledEmbedding` test double, mirroring
/// `FoundationModelsMetadataRegistryTests.FakeEmbedder`.
///
/// Every text embeds to an all-zero vector. A test that uses it asserts on
/// *counts* (how many texts were embedded) and on the `.embedCatchUp`
/// diagnostic, never on cosine ranking, thus no registered vector table is
/// needed. An optional ``EmbedGate`` lets a test observe an in-flight
/// (not-yet-complete) embed call.
///
/// `HotReloadTests` and `MarketplaceEndToEndTests` both build a real
/// `MetadataSearcher` with no GPU, thus the double is here and not in one of
/// the two suites.
final class FakeEmbedder: PooledEmbedding {
    /// The length of every all-zero vector this embedder gives.
    private let vectorLength: Int

    /// The running total of texts that reached ``embed(texts:)``.
    private let counter: EmbedCallCounter

    /// The gate that holds every ``embed(texts:)`` call, or `nil` to never hold
    /// one.
    private let gate: EmbedGate?

    /// Creates a fake embedder that returns an all-zero vector for every
    /// text.
    ///
    /// - Parameters:
    ///   - vectorLength: The length of every all-zero vector this
    ///     embedder gives.
    ///   - gate: Blocks every `embed(texts:)` call until the gate is open,
    ///     or `nil` to never block. Defaults to `nil`.
    init(vectorLength: Int, gate: EmbedGate? = nil) {
        self.vectorLength = vectorLength
        self.counter = EmbedCallCounter()
        self.gate = gate
    }

    /// The total number of texts passed to `embed(texts:)` across every call
    /// so far.
    var embeddedTextCount: Int { counter.count }

    /// Gives one all-zero vector for each text, and counts the texts.
    ///
    /// - Parameter texts: The texts to embed.
    /// - Returns: One all-zero vector of `vectorLength` values for each text.
    func embed(texts: [String]) async throws -> [[Float]] {
        if let gate { await gate.waitUntilOpen() }
        counter.increment(by: texts.count)
        return texts.map { _ in [Float](repeating: 0, count: vectorLength) }
    }
}

/// A thread-safe call counter for ``FakeEmbedder``.
///
/// A `Mutex` holds the running total, thus the compiler itself checks the
/// plain `Sendable` conformance.
final class EmbedCallCounter: Sendable {
    /// The running total, which the mutex guards.
    private let total = Mutex(0)

    /// The running total, read under the mutex.
    var count: Int { total.withLock { $0 } }

    /// Adds `amount` to the running count.
    ///
    /// - Parameter amount: The amount to add.
    func increment(by amount: Int) {
        total.withLock { $0 += amount }
    }
}

/// A gate that ``FakeEmbedder/embed(texts:)`` can be told to block on, so a test
/// can observe a deterministic window where the async embed catch-up is
/// confirmed in flight (blocked awaiting this gate) but not yet complete --
/// proving a concurrent keyword search still succeeds during that window,
/// per `MetadataSearcher.update(items:)`'s own reentrancy documentation (a
/// concurrent `search` interleaves while `update` is suspended awaiting the
/// embedder, since both are calls into the same actor and `update` is
/// suspended, not synchronously blocking it).
///
/// Starts open, so every construction-time embed never blocks; a test closes
/// it for one deliberate window, then reopens it.
actor EmbedGate {
    /// Whether a call passes straight through.
    private var isOpen = true

    /// What to resume when ``open()`` runs.
    private var openWaiters: [CheckedContinuation<Void, Never>] = []

    /// What to resume when an `embed(texts:)` call blocks on this gate.
    private var blockedWaiters: [CheckedContinuation<Void, Never>] = []

    /// Whether some `embed(texts:)` call is currently blocked on this gate.
    private var isBlocked = false

    /// Closes the gate: every subsequent `embed(texts:)` call blocks in
    /// ``waitUntilOpen()`` until ``open()`` runs.
    func close() {
        isOpen = false
        isBlocked = false
    }

    /// Opens the gate, resuming every call currently blocked in
    /// ``waitUntilOpen()`` and letting every future call through
    /// immediately.
    func open() {
        isOpen = true
        // The open releases each blocked call, thus no call is blocked now.
        isBlocked = false
        let waiting = openWaiters
        openWaiters = []
        for continuation in waiting { continuation.resume() }
    }

    /// Called by ``FakeEmbedder/embed(texts:)``: returns immediately while the
    /// gate is open; otherwise marks the gate blocked, resumes each
    /// ``waitUntilBlocked()``, and suspends until ``open()`` runs.
    func waitUntilOpen() async {
        if isOpen {
            return
        }
        isBlocked = true
        let waiting = blockedWaiters
        blockedWaiters = []
        for continuation in waiting { continuation.resume() }
        await withCheckedContinuation { openWaiters.append($0) }
    }

    /// Returns when an `embed(texts:)` call is blocked on this gate: at
    /// once when a call is blocked now, otherwise when the next call blocks.
    ///
    /// The wait has no time limit. A test calls it only after an action that
    /// starts an embed while the gate is closed.
    func waitUntilBlocked() async {
        if isBlocked {
            return
        }
        await withCheckedContinuation { blockedWaiters.append($0) }
    }
}
