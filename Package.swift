// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

// Single source of truth for the package/product/target name -- avoids
// repeating the literal across the package, product, target, and test-target
// declarations below.
let packageName = "FoundationModelsSkills"
let testTargetName = packageName + "Tests"

/// The GitHub organization URL base the swissarmyhammer-family sibling
/// dependencies resolve under.
///
/// Covers `FoundationModelsExtras`, `FoundationModelsMarketplaces` and
/// `FoundationModelsMetadataRegistry` -- extracted so the org lives in one
/// place instead of dependency entries that could silently drift.
/// Every sibling is wired as a *remote* dependency (`main` branch), never a
/// local `path:` one, matching the family convention (e.g.
/// `FoundationModelsMetadataRegistry` reaches `FoundationModelsRanker` the
/// same way) so this package's CI can use the family's shared `swift-ci.yaml`
/// reusable workflow, which only checks out the calling repo -- a `path:`
/// dependency on an uncommitted sibling checkout would not exist there. It
/// also keeps the SwiftPM "Conflicting identity" warning away: that warning
/// comes as soon as one package is reached by path here and by URL from
/// anywhere else in the graph, and a remote reference here can never make
/// that pair.
let swissArmyHammerOrg = "git@github.com:swissarmyhammer/"

/// The package of the tracing API. The library opens its spans through the
/// `Tracing` product, and the test target reads finished spans back through
/// the `InMemoryTracing` product.
let tracingPackage = "swift-distributed-tracing"

/// The package of the logging API: the `Logging` product.
let loggingPackage = "swift-log"

/// The package of the metrics API: the `Metrics` product.
let metricsPackage = "swift-metrics"

/// The package of the `ULID` type, the session id of the hosting API of
/// `FoundationModelsExtras`. Only the test target links it.
let ulidPackage = "ULID.swift"

/// The package of the folder watcher. Only the `skills-demo` executable
/// links it: the demo is a host, and a host makes its one
/// `DotfolderWatchService` over its one `FolderWatcher`. The library and the
/// tests name no FolderWatch type; they get the watch of the layers through
/// the dotfolder watch of `FoundationModelsExtras`.
let folderWatchPackage = "FolderWatch"

/// The revision of `folderWatchPackage`: the revision that
/// `FoundationModelsExtras` pins. Two different requirements of one package
/// do not resolve, thus this pin follows the pin of Extras.
let folderWatchRevision = "a85c85aa9bee7888e631415af5b1c9505d6245b6"

/// The GitHub URL base of the GraphQL engine and the schema builder.
let graphQLSwiftOrg = "https://github.com/GraphQLSwift/"

/// The GraphQL engine: the parser, the validator and the executor. The
/// `skills` endpoint (SK-5) runs on it through the GraphQL toolkit of
/// `FoundationModelsExtras`. Extras does not re-export it, and a target can
/// link only a product of a package that its own manifest declares, thus this
/// manifest declares it. The URL is the URL of Extras, so the package identity
/// stays one and `Package.resolved` holds one copy.
let graphQLPackage = "GraphQL"

/// The version floor of `graphQLPackage`: the floor that Extras declares.
let graphQLVersionFloor: Version = "4.3.0"

/// The schema builder of the `skills` endpoint. It makes the GraphQL schema
/// from Swift types. Extras declares it from the same URL.
let graphitiPackage = "Graphiti"

/// The version floor of `graphitiPackage`: the floor that Extras declares.
let graphitiVersionFloor: Version = "3.1.0"

/// Shared product dependencies needed by both the library target and its test
/// target -- factored out so the two lists can't drift out of sync.
let commonDependencies: [Target.Dependency] = [
    .product(name: "FoundationModelsExtras", package: "FoundationModelsExtras"),
    // FM tool fusion: `OperationTool`/`@Operation` macro machinery. The
    // Operations capability moved into the Extras package on 2026-08-29
    // (the FoundationModelsOperationTool repository is retired), so these
    // two products resolve from `FoundationModelsExtras` now.
    .product(name: "Operations", package: "FoundationModelsExtras"),
    // Dual-use CLI driver: assembles the same fused
    // `OperationTool` into an ArgumentParser command tree for `SkillsCLI`.
    .product(name: "OperationsCLI", package: "FoundationModelsExtras"),
    .product(name: "FoundationModelsMetadataRegistry", package: "FoundationModelsMetadataRegistry"),
    .product(name: "Yams", package: "Yams"),
    // The whole marketplace: `MarketplaceStore`,
    // `MarketplaceSource`, `MarketplacePolicy`, `MarketplaceConfig` and the
    // git transport below them. This package keeps only the skill knowledge
    // around that product: the registry hookup and the provenance in the
    // diagnostics. The product links libgit2 itself, thus no manifest entry
    // here names a git package.
    .product(name: "Marketplace", package: "FoundationModelsMarketplaces"),
    // The three telemetry APIs: spans, log records and metrics. Each one is
    // an API only, with no backend. Until a host application bootstraps a
    // backend, each call goes to a no-op handler. Only an executable of the
    // family bootstraps a backend; a library never does. Thus this package
    // declares no exporter package.
    .product(name: "Tracing", package: tracingPackage),
    .product(name: "Logging", package: loggingPackage),
    .product(name: "Metrics", package: metricsPackage),
    // The GraphQL engine and the schema builder of the `skills` endpoint.
    // The test target reads the schema and gives variables as `Map` values.
    .product(name: graphQLPackage, package: graphQLPackage),
    .product(name: graphitiPackage, package: graphitiPackage),
]

/// The fixtures of the marketplace, which only the test target links.
///
/// `MarketplaceStoreFixture`, `GitFixtureRepository`, `RecordingGitTransport`,
/// `GatedGitTransport`, `ManualClock`, `MarketplaceEventLog` and `TestSignal`
/// come from here. The library links none of them, thus a host gets no test
/// code at all.
///
/// `InMemoryTracer` comes from the `InMemoryTracing` product, and
/// `TestMetrics` comes from the `MetricsTestKit` product. A test gives them to
/// the code under test and reads the finished spans and the recorded values
/// back. `TelemetryCapture`, the content-safety helper of the family, comes
/// from the `TelemetryTestSupport` product of `FoundationModelsExtras`.
///
/// `ULID` comes from the `ULID` product. A test makes the session ids of the
/// sessions that mount the `skills` tool with it.
let testOnlyDependencies: [Target.Dependency] = [
    .product(name: "MarketplaceFixtures", package: "FoundationModelsMarketplaces"),
    .product(name: "InMemoryTracing", package: tracingPackage),
    .product(name: "MetricsTestKit", package: metricsPackage),
    .product(name: "TelemetryTestSupport", package: "FoundationModelsExtras"),
    .product(name: "ULID", package: ulidPackage),
    // `GivenDotfolderEvents`: a test gives the changes of the layer roots
    // itself, with no real FSEvents stream and no real time.
    .product(name: "DotfolderWatchTestSupport", package: "FoundationModelsExtras"),
]

/// The `FoundationModelsSkills` SwiftPM package definition.
///
/// Declares the single library target (no target split: the layering is
/// conceptual, not modular) that hosts agentskills.io-style skill
/// discovery, search, and invocation as a fused `OperationTool` on top of
/// `FoundationModelsExtras` (dotfolder stack, templating, and the
/// `Operations` `@Operation` macro fusion), `FoundationModelsMarketplaces`
/// (the marketplace engine) and `FoundationModelsMetadataRegistry` (hybrid
/// search).
let package = Package(
    name: packageName,
    // macOS 27+, no pre-27 fallback: the strictest floor in this package's own
    // dependency graph. `FoundationModelsExtras` declares macOS 27, because
    // FoundationModels v2 needs macOS 27 and there is no pre-27 fallback;
    // `FoundationModelsMetadataRegistry` declares the same floor. It is
    // inherited package-wide: one target carries every dependency, thus it
    // carries the strictest floor of all of them.
    // No `.iOS(...)` platform is declared here -- see the doc comment on the
    // `FoundationModelsSkills` namespace enum
    // (`Sources/FoundationModelsSkills/FoundationModelsSkills.swift`) for why.
    platforms: [
        .macOS("27.0"),
    ],
    products: [
        // The single library product: one SwiftPM target. The layering is
        // conceptual -- by type, not module.
        .library(name: packageName, targets: [packageName]),
    ],
    dependencies: [
        // Layers 1-2 substrate: `DotfolderStack`, `FrontmatterDocument`,
        // `TemplateEngine` (imported, not built here) -- plus the
        // `Operations` / `OperationsCLI` modules: `OperationTool`/`@Operation`
        // macro fusion and `OperationCLIDriver` for the dual-use CLI -- and
        // the watch of the layer roots (`DotfolderWatchService`), over the
        // one FSEvents stream of the host.
        //
        // TEMPORARY BRANCH: the dotfolder watch is on the Extras branch
        // `dotfolder-folderwatch` until the merge window of the release.
        // At the merge window, this entry goes back to `branch: "main"`.
        .package(url: "\(swissArmyHammerOrg)FoundationModelsExtras.git", branch: "dotfolder-folderwatch"),
        // The marketplace engine: the `Marketplace` product, and the
        // `MarketplaceFixtures` product of the tests.
        .package(url: "\(swissArmyHammerOrg)FoundationModelsMarketplaces.git", branch: "main"),
        // `SkillSearchAgent`'s hybrid retrieval (BM25 + trigram + cosine ->
        // RRF) and its selection tier, which asks a FoundationModels
        // `LanguageModel`, via `MetadataSearcher<SkillMetadata>`.
        .package(url: "\(swissArmyHammerOrg)FoundationModelsMetadataRegistry.git", branch: "main"),
        // YAML frontmatter decoding stays ours, with Yams, because Extras
        // decodes no YAML. Pinned `exact:`, matching
        // `FoundationModelsExtras`' own Yams pin.
        .package(url: "https://github.com/jpsim/Yams.git", exact: "6.2.2"),
        // The telemetry APIs (see `commonDependencies`). The tracing range is
        // the range that `FoundationModelsExtras` declares. The logging and
        // metrics ranges start at the current release of each package.
        .package(url: "https://github.com/apple/\(tracingPackage).git", from: "1.5.0"),
        .package(url: "https://github.com/apple/\(loggingPackage).git", from: "1.15.1"),
        .package(url: "https://github.com/apple/\(metricsPackage).git", from: "2.11.0"),
        // The folder watcher of the demo host (see `folderWatchPackage`).
        .package(url: "\(swissArmyHammerOrg)\(folderWatchPackage).git", revision: folderWatchRevision),
        // The session ids of the tests (see `testOnlyDependencies`). The range
        // is the range that `FoundationModelsExtras` declares.
        .package(url: "https://github.com/yaslab/\(ulidPackage).git", from: "1.3.1"),
        // The GraphQL engine and the schema builder (see `graphQLPackage`).
        .package(url: "\(graphQLSwiftOrg)\(graphQLPackage).git", from: graphQLVersionFloor),
        .package(url: "\(graphQLSwiftOrg)\(graphitiPackage).git", from: graphitiVersionFloor),
    ],
    targets: [
        .target(
            name: packageName,
            dependencies: commonDependencies
        ),
        // The dual-use worked example: CLI, `--chat`, and `--watch` modes
        // over the checked-in `Examples/skill-library` fixture stack. Lives
        // in the root manifest (not a nested example package) so one `swift
        // build` covers library and demo alike.
        .executableTarget(
            name: "skills-demo",
            dependencies: [
                .byName(name: packageName),
                .product(name: folderWatchPackage, package: folderWatchPackage),
            ] + commonDependencies,
            path: "Examples/skills-demo"
        ),
        .testTarget(
            name: testTargetName,
            dependencies: [.byName(name: packageName)] + commonDependencies
                + testOnlyDependencies
        ),
    ]
)
