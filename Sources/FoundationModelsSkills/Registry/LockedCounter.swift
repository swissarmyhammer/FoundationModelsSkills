import Synchronization

/// A count that each thread can read and add to: a `Mutex` holds it, thus
/// the compiler itself checks the plain `Sendable` conformance.
///
/// The one counter of the package and its tests: for example the count of
/// the syntax checks that lexed a text (`StencilPass.syntaxLexCount`).
final class LockedCounter: Sendable {
    /// The count, which the mutex guards.
    private let count = Mutex(0)

    /// The count now, read under the mutex.
    var value: Int {
        count.withLock { $0 }
    }

    /// Adds `amount` to the count.
    ///
    /// - Parameter amount: The amount to add. The default is one.
    func add(_ amount: Int = 1) {
        count.withLock { $0 += amount }
    }
}
