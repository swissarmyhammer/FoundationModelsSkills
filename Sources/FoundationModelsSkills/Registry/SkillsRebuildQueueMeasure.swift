/// The measure of the one shared queue of the queued rebuilds of each
/// registry of the process (`SkillsRegistry.rebuildQueueMeasure`).
///
/// The folder watch and the marketplace updates of each registry ask for a
/// rebuild, and the rebuilds run one at a time on one shared queue. A host or
/// a test reads this measure to know whether a rebuild waits for the rebuilds
/// of other registries, and how long one rebuild takes.
public struct SkillsRebuildQueueMeasure: Sendable, Equatable {
    /// The count of the queued rebuilds that wait now for their start.
    public var depth = 0

    /// The most queued rebuilds that waited at one time.
    public var mostDepth = 0

    /// The count of the queued rebuilds that ran.
    public var rebuilds = 0

    /// The longest time from the first request of a rebuild to its start.
    public var longestWait = Duration.zero

    /// The longest time of one queued rebuild.
    public var longestRebuild = Duration.zero

    /// Makes an empty measure.
    public init() {}
}
