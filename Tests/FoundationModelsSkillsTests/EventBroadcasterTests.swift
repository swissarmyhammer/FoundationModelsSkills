import Testing

@testable import FoundationModelsSkills

/// Tests for `EventBroadcaster`: what a subscriber sees after `finishAll()`.
///
/// A read-only view of a `SkillsRegistry` shares the broadcaster of its
/// registry and can outlive the registry. A subscription that the view makes
/// after the registry finished the broadcaster must end, and not wait for
/// ever.
struct EventBroadcasterTests {
    /// The value the case publishes after the subscription.
    private static let publishedValue = 1

    /// A subscription after `finishAll()` is a stream that is already
    /// finished.
    ///
    /// The case has no time limit. The publish after the subscription is the
    /// event that ends the wait when the broadcaster holds the stream: the
    /// stream then gives the value, not its end, and the case fails.
    @Test func aSubscriptionAfterFinishAllIsAlreadyFinished() async {
        let broadcaster = EventBroadcaster<Int>()
        broadcaster.finishAll()

        var iterator = broadcaster.subscribe().makeAsyncIterator()
        broadcaster.publish(Self.publishedValue)

        #expect(await iterator.next() == nil)
    }
}
