/// The measure of the stops of each registry of the process
/// (`SkillsRegistry.stopMeasure`).
///
/// `stopWatching()` waits only for the close of the rebuild queue of the
/// registry, and the watches of the registry stop in their own task after
/// the call returns. A host or a test reads this measure to name the part of
/// a stop that takes the time.
public struct SkillsStopMeasure: Sendable, Equatable {
    /// The count of the stops.
    public var stops = 0

    /// The longest wait of a stop for the close of its rebuild queue: the end
    /// of a rebuild of the registry that ran at the stop.
    public var longestClose = Duration.zero

    /// The count of the stops whose watches stopped.
    public var watchStops = 0

    /// The longest time of the stop of the watches of one stop. It runs after
    /// the stop returns.
    public var longestWatchStop = Duration.zero

    /// Makes an empty measure.
    public init() {}
}
