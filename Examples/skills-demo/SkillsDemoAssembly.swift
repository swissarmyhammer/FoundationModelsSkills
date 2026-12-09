import FolderWatch
import FoundationModelsSkills

/// Builds the registry and the fused `skills` tool every demo mode shares,
/// over the `FixtureStack` fixture library.
enum SkillsDemoAssembly {
    /// The dotfolder watch service of the demo, the one service of this
    /// host. The demo is a host, thus it makes the service over its one
    /// folder watcher, with the measured default grouping latency of
    /// FolderWatch.
    static let watchService = DotfolderWatchService(folderWatcher: FolderWatcher())

    /// Builds a `SkillsRegistry` over `FixtureStack.make()`.
    ///
    /// - Parameter watchService: The watch service of the stack, or `nil` to
    ///   watch no folder.
    /// - Returns: The assembled registry.
    static func makeRegistry(watchService: DotfolderWatchService?) -> SkillsRegistry {
        SkillsRegistry(stack: FixtureStack.make(), mode: .open, watchService: watchService)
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
