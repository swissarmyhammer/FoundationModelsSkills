/// The measure of the stops of each registry of the process
/// (`SkillsRegistry.stopMeasure`).
///
/// `stopWatching()` waits for the close of the rebuild queue of the
/// registry, and then for the stop of the watches of the registry. A host or
/// a test reads this measure to name the part of a stop that takes the time.
public struct SkillsStopMeasure: Sendable, Equatable {
    /// The count of the stops.
    public var stops = 0

    /// The longest wait of a stop for the close of its rebuild queue: the end
    /// of a rebuild of the registry that ran at the stop.
    public var longestClose = Duration.zero

    /// The count of the stops whose watches stopped.
    public var watchStops = 0

    /// The longest time of the stop of the watches of one stop, also the
    /// wait for a watch whose start was in progress.
    public var longestWatchStop = Duration.zero

    /// Makes an empty measure.
    public init() {}
}
