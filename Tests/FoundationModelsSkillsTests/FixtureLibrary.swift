import Foundation
import FoundationModelsMetadataRegistry
import FoundationModelsSkills

/// Resolves paths into the fixture skill library at `Examples/skill-library`,
/// relative to the calling test file's own location on disk.
///
/// Hermetic by construction: resolution walks up from the
/// calling source file's `#filePath`, so it never depends on -- and can never
/// resolve into -- the real home directory or `$XDG_CONFIG_HOME`, regardless
/// of the environment the test suite runs in. Mirrors the family's
/// `#filePath`-relative resolution convention (see `FoundationModelsExtras`'s
/// and `FoundationModelsShelltool`'s own `PackageRootValidation.packageRoot`),
/// kept internal to this single test target rather than split into a
/// separate `TestSupport` module.
enum FixtureLibrary {
    /// The package root directory, derived from the caller's own source-file
    /// path: three levels up from
    /// `Tests/FoundationModelsSkillsTests/<file>.swift`.
    ///
    /// The `thisFile` default (`#filePath`) expands at the *call site*, so it
    /// names whichever test file invokes this. Every file in this test
    /// target lives in `Tests/FoundationModelsSkillsTests/`, so the
    /// three-levels-up derivation is identical regardless of caller.
    /// `thisFile` is injectable for tests.
    ///
    /// - Parameter thisFile: The calling source file's path; defaults to the
    ///   call site's `#filePath`.
    /// - Returns: The package root URL.
    static func packageRoot(thisFile: String = #filePath) -> URL {
        URL(fileURLWithPath: thisFile)
            .deletingLastPathComponent()  // <file>.swift -> FoundationModelsSkillsTests/
            .deletingLastPathComponent()  // FoundationModelsSkillsTests/ -> Tests/
            .deletingLastPathComponent()  // Tests/ -> package root
    }

    /// The root of the fixture skill library: `Examples/skill-library`, the
    /// three-layer `.skills` dotfolder stack plus its sibling
    /// `broken/` fixtures for lenient-validation tests.
    ///
    /// - Parameter thisFile: Forwarded to `packageRoot(thisFile:)`.
    /// - Returns: The `Examples/skill-library` directory URL.
    static func root(thisFile: String = #filePath) -> URL {
        packageRoot(thisFile: thisFile)
            .appendingPathComponent("Examples", isDirectory: true)
            .appendingPathComponent("skill-library", isDirectory: true)
    }

    /// The three-layer dotfolder stack over the fixture library:
    /// `defaults/`, `user/`, and the `project/` working directory.
    ///
    /// Mirrors the `Examples/skills-demo` target's own `FixtureStack.make()`,
    /// but from this test target, and with an empty environment. An empty
    /// environment keeps `SKILLS_DEFAULTS_DIR` and `XDG_CONFIG_HOME` from
    /// moving a layer onto a real host directory, thus the stack stays
    /// hermetic.
    ///
    /// - Parameter thisFile: Forwarded to `root(thisFile:)`.
    /// - Returns: The fixture stack, ready for `SkillsRegistry(stack:mode:, watch: .none)`.
    static func stack(thisFile: String = #filePath) -> DotfolderStack {
        let libraryRoot = root(thisFile: thisFile)
        return DotfolderStack(
            name: "skills",
            workingDirectory: libraryRoot.appendingPathComponent("project", isDirectory: true),
            defaultsDirectory: libraryRoot.appendingPathComponent("defaults", isDirectory: true),
            userDirectory: libraryRoot.appendingPathComponent("user", isDirectory: true),
            environment: [:])
    }

    /// Resolves `relativePath` (e.g. `"defaults/base-style/SKILL.md"`)
    /// against `root(thisFile:)`.
    ///
    /// `relativePath` must be a genuinely relative path with no `..`
    /// components and no `/` or `~` prefix, since this is test-support code
    /// that builds filesystem paths from caller-supplied strings -- rejecting
    /// traversal keeps every resolved fixture URL under `root(thisFile:)`.
    ///
    /// - Parameters:
    ///   - relativePath: A path relative to `Examples/skill-library`, with no
    ///     `..` traversal and no leading `/` or `~`.
    ///   - thisFile: Forwarded to `root(thisFile:)`.
    /// - Returns: The resolved fixture URL.
    static func url(relativePath: String, thisFile: String = #filePath) -> URL {
        resolve(relativePath: relativePath, under: root(thisFile: thisFile))
    }

    /// Reads the file at `relativePath` -- e.g. `"docs/marketplaces.md"` --
    /// resolved against `packageRoot(thisFile:)`, as UTF-8 text.
    ///
    /// The one file reader of this test target. Suites that hold the
    /// documentation and the manifests of this package to the behavior that
    /// shipped read their files through it, thus no suite keeps its own copy
    /// of the same two lines.
    ///
    /// The read is deliberately unguarded: an absent file must fail the case
    /// that reads it, and must never make that case pass on an empty string.
    ///
    /// `relativePath` obeys the same rule as ``url(relativePath:thisFile:)``:
    /// no `..` component, and no `/` or `~` prefix, thus every file read stays
    /// under the package root.
    ///
    /// - Parameters:
    ///   - relativePath: A path relative to the package root, with no `..`
    ///     traversal and no leading `/` or `~`.
    ///   - thisFile: Forwarded to `packageRoot(thisFile:)`.
    /// - Returns: The whole text of the file.
    /// - Throws: An error when the file is not there, or is not UTF-8 text.
    static func readText(relativePath: String, thisFile: String = #filePath) throws -> String {
        let file = resolve(relativePath: relativePath, under: packageRoot(thisFile: thisFile))
        return try String(contentsOf: file, encoding: .utf8)
    }

    /// Decodes one whole `SKILL.md` text the way `SkillsRegistry` decodes it
    /// over the layer stack: the Extras split gives the frontmatter and the
    /// body, `FrontmatterDecoder` decodes the frontmatter, and the two halves
    /// join again.
    ///
    /// The package itself splits no text. `FrontmatterDocumentStack` does the
    /// split for the registry, thus the package keeps the schema work only. A
    /// suite that holds one text of a fixture, and no stack, does the same two
    /// steps here, thus no suite keeps its own copy of them.
    ///
    /// - Parameter text: The whole text of a `SKILL.md`.
    /// - Returns: The outcome of the decode, with the body.
    static func decodeOutcome(text: String) -> FrontmatterDecoder.Outcome {
        let document = FrontmatterDocument.split(text: text)
        return FrontmatterDecoder.Outcome(
            metadata: document.frontmatter.map { FrontmatterDecoder.decode(frontmatter: $0) },
            body: document.body)
    }

    /// The decoded skill of one whole `SKILL.md` text.
    ///
    /// A suite that expects a text to decode unwraps this with `#require`,
    /// thus the case fails when the text does not decode. It never leaves the
    /// case silently true.
    ///
    /// - Parameter text: The whole text of a `SKILL.md`.
    /// - Returns: The decoded skill, or `nil` when the frontmatter did not
    ///   decode.
    static func decodedSkill(text: String) -> DecodedSkill? {
        guard case .decoded(let skill) = decodeOutcome(text: text) else { return nil }
        return skill
    }

    /// Appends `relativePath` to `base`, and refuses a path that could leave
    /// `base`.
    ///
    /// This is test-support code that builds filesystem paths from
    /// caller-supplied strings. A rejected traversal keeps every resolved URL
    /// under `base`.
    ///
    /// - Parameters:
    ///   - relativePath: The path to append, with no `..` traversal and no
    ///     leading `/` or `~`.
    ///   - base: The directory the path resolves against.
    /// - Returns: The resolved URL.
    private static func resolve(relativePath: String, under base: URL) -> URL {
        let components = relativePath.split(separator: "/", omittingEmptySubsequences: true)
        precondition(
            !relativePath.hasPrefix("/") && !relativePath.hasPrefix("~")
                && !components.contains(".."),
            "FixtureLibrary: relativePath must not be absolute or contain \"..\" "
                + "traversal, got \"\(relativePath)\""
        )
        return base.appendingPathComponent(relativePath)
    }

    /// Builds a `SkillsToolContext` over `registry`, with a real,
    /// GPU-free `.retrieval`-mode `MetadataSearcher` (no embedder, no
    /// session) standing in for the stub-searcher context the acceptance
    /// criteria call for.
    ///
    /// Shared by `SkillOperationsTests.makeFixtureContext()` (the model
    /// surface's own registry) and `makeSkillsTool(registry:)` (the fused
    /// tool of each suite that builds one), so the dispatch-context
    /// construction of the suites can never drift.
    ///
    /// The context gets the mode of `registry`.
    ///
    /// - Parameter registry: The registry the resulting context wraps.
    /// - Returns: The assembled context.
    /// - Throws: Whatever `SkillsToolContext.init` throws.
    static func makeSkillsToolContext(registry: SkillsRegistry) throws -> SkillsToolContext {
        let searcher = MetadataSearcher(items: registry.metadata().filter(\.isModelVisible))
        return try SkillsToolContext(
            registry: registry, searchAgent: SkillSearchAgent(searcher: searcher), mode: registry.mode)
    }

    /// Builds the fused `skills` tool over `registry`, with the context of
    /// ``makeSkillsToolContext(registry:)``.
    ///
    /// The one builder of the fused tool over a given registry. Each suite
    /// that compares the answer of the tool with a direct call of the same
    /// registry builds the tool here, thus no suite keeps its own copy.
    ///
    /// - Parameter registry: The registry the tool dispatches against.
    /// - Returns: The fused tool.
    /// - Throws: Whatever `makeSkillsToolContext(registry:)` or
    ///   `SkillsTool.make(context:)` throws.
    static func makeSkillsTool(registry: SkillsRegistry) throws -> SkillsCatalogTool {
        try SkillsTool.make(context: makeSkillsToolContext(registry: registry))
    }

    /// Builds a registry in `ToolMode.open` over the `project/.skills`
    /// fixture root alone.
    ///
    /// The one builder of this registry. Each suite that reads the fixture
    /// skills of the project root builds its registry here, thus no suite
    /// keeps its own copy.
    ///
    /// - Returns: A new registry over the project fixture root.
    static func makeProjectRegistry() -> SkillsRegistry {
        SkillsRegistry(roots: [url(relativePath: projectSkillsPath)], mode: .open, watch: .none)
    }

    /// The path of the project fixture root, relative to `root(thisFile:)`.
    private static let projectSkillsPath = "project/.skills"
}
