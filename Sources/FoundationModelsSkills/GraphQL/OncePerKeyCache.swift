import Synchronization

/// A cache that builds the value of a key one time and gives that same value
/// to every caller after it, also to callers that ask at the same time.
///
/// The lock is held while a value builds, thus tasks that ask for one key at
/// the same time build it one time. A build that throws is not kept, and the
/// next call builds again.
final class OncePerKeyCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    /// The values built so far.
    private let values = Mutex<[Key: Value]>([:])

    /// Builds the value of a key.
    private let build: @Sendable (Key) throws -> Value

    /// Makes an empty cache.
    ///
    /// - Parameter build: Builds the value of a key that has none yet.
    init(build: @escaping @Sendable (Key) throws -> Value) {
        self.build = build
    }

    /// Gives the value of a key, built by the first call.
    ///
    /// - Parameter key: The key.
    /// - Returns: The value of the key, the same object for each call.
    /// - Throws: The error of the build.
    func value(for key: Key) throws -> Value {
        try values.withLock { values in
            if let built = values[key] {
                return built
            }
            let built = try build(key)
            values[key] = built
            return built
        }
    }
}
