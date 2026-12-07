import FolderWatch
import FoundationModelsSkills

/// Builds the registry and the fused `skills` tool every demo mode shares,
/// over the `FixtureStack` fixture library.
enum SkillsDemoAssembly {
    /// The grouping latency of the folder watcher of the demo: 200 ms.
    ///
    /// OPEN POINT (coordinator, 2026-12-07): this value has no source. It is
    /// the quiet period of the earlier `DotfolderWatcher`, which was a choice
    /// and no measurement. FolderWatch is to give one default with a
    /// measurement as its source; then the demo uses that default by name.
    static let groupingLatency = Duration.milliseconds(groupingLatencyMilliseconds)

    /// The milliseconds of ``groupingLatency``: the open point above.
    private static let groupingLatencyMilliseconds = 200

    /// The folder watcher of the demo, the one watcher of this host.
    static let folderWatcher = FolderWatcher(groupingLatency: groupingLatency)

    /// Builds a `SkillsRegistry` over `FixtureStack.make()`.
    ///
    /// - Parameter folderWatcher: The watcher of the stack, or `nil` to
    ///   watch no folder.
    /// - Returns: The assembled registry.
    static func makeRegistry(folderWatcher: FolderWatcher?) -> SkillsRegistry {
        SkillsRegistry(stack: FixtureStack.make(), mode: .open, folderWatcher: folderWatcher)
    }

    /// Builds the fused `skills` tool over `registry`, through the one-call
    /// factory the README shows.
    ///
    /// The demo gives the factory no session, thus each search uses keyword
    /// retrieval and the demo needs no model to rank. The factory keeps the
    /// default `isModelVisible` surface, and it follows `registry.onReload`
    /// itself, thus no mode has to pump reloads by hand.
    ///
    /// - Parameter registry: The registry to build a tool over.
    /// - Returns: The assembled tool.
    /// - Throws: Whatever `SkillsTool.make(registry:)` throws.
    static func makeTool(registry: SkillsRegistry) async throws -> SkillsCatalogTool {
        try await SkillsTool.make(registry: registry)
    }
}
