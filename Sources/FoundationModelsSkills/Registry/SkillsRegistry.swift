import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Synchronization
import Tracing

/// One catalog row `SkillsRegistry.metadata()` returns: a skill's id, its
/// rendered description and `metadata.*` values, parameter placeholder
/// summaries, and whether it is currently eligible for the model-facing
/// surface.
///
/// Seeds `SkillSearchAgent`'s `MetadataSearcher<SkillMetadata>` --
/// a caller building that catalog filters on `isModelVisible` itself, since `metadata()` returns every
/// catalog entry regardless of surface, model-hidden ones included.
/// `description` and every string scalar inside `metadata` (at any depth)
/// are rendered through `RenderPipeline.renderMetadata` (render passes 1 and 3
/// only -- shell injection never runs while building this catalog, since
/// it would otherwise fire on every watcher-driven rebuild rather than
/// once per `use skill`/`/command`/CLI call).
public struct SkillMetadata: Sendable, Equatable {
    /// The canonical id -- the directory name.
    public var id: String

    /// The rendered `description:`, or an empty string when the skill's
    /// frontmatter carries none.
    public var description: String

    /// Every frontmatter `metadata.*` entry, with every string scalar --
    /// at the top level or nested inside an `.array`/`.dictionary` value --
    /// rendered through the same render pass 1+3 rules as `description`.
    ///
    /// Every non-string YAML shape (bool, number, null) is carried through
    /// unchanged, since only a string scalar is meaningful
    /// Stencil/`$`-substitution input.
    public var metadata: [String: FrontmatterValue]

    /// Placeholder summaries of this skill's parameters, e.g. `"<message>"`,
    /// `"[env]"`.
    public var parameters: [String]

    /// Whether this skill is currently eligible for the model-facing
    /// surface: `search skills`/`list skills`/`use skill`.
    public var isModelVisible: Bool

    /// The marketplace this skill came from, for example
    /// `swissarmyhammer-skills@1a2b3c4`, or `nil` for a local skill.
    ///
    /// Display only, for a host that reads `SkillsRegistry.metadata()`. The
    /// model-facing `list skills` and `search skills` lines do not show it. It
    /// stays out of `renderBlock()`, thus a marketplace name can never
    /// change how a search ranks a skill.
    public var source: String?

    /// The keys and the values that a term of a search query can name: the
    /// frontmatter of the `SKILL.md` as it is, the rendered description, the
    /// dates, and the layer, with a reference to the marketplace.
    ///
    /// `SkillsRegistry` fills it. It stays empty in a value that a caller
    /// makes, until the caller sets it.
    public var searchMetadata = SearchMetadata()

    /// The body of the `SKILL.md` as it is in the file, for the search only.
    ///
    /// `SkillsRegistry` fills it. It is `nil` in a value that a caller makes.
    internal var body: String?

    /// Creates a `SkillMetadata` by directly assigning every field.
    ///
    /// - Parameters:
    ///   - id: The canonical id -- the directory name.
    ///   - description: The rendered `description:`.
    ///   - metadata: Every frontmatter `metadata.*` entry, every string
    ///     scalar (at any depth) rendered. Defaults to empty.
    ///   - parameters: Placeholder summaries of this skill's parameters.
    ///     Defaults to empty.
    ///   - isModelVisible: Whether this skill is currently eligible for the
    ///     model-facing surface.
    ///   - source: The marketplace this skill came from. Defaults to `nil`,
    ///     a local skill.
    public init(
        id: String, description: String, metadata: [String: FrontmatterValue] = [:],
        parameters: [String] = [], isModelVisible: Bool, source: String? = nil
    ) {
        self.id = id
        self.description = description
        self.metadata = metadata
        self.parameters = parameters
        self.isModelVisible = isModelVisible
        self.source = source
    }
}

/// The error `SkillsRegistry.call(id:arguments:)` throws for an id that is
/// not currently callable.
///
/// Covers both an id the catalog never had at all and one a skill is fully
/// hidden under -- `SkillsRegistry` never adds a
/// fully hidden skill to its catalog in the first place, so the two cases
/// collapse into the same lookup miss here.
public struct UnknownSkillError: Error, Sendable, Equatable {
    /// The id that was not found.
    public var id: String

    /// Every id currently callable, sorted.
    ///
    /// Lets a caller retry against the live catalog or build its own
    /// corrective message that carries the current id list (generic
    /// here -- the model-facing operations in
    /// `Operations/` convert this into their own corrective text).
    public var validIDs: [String]

    /// Creates an `UnknownSkillError`.
    ///
    /// - Parameters:
    ///   - id: The id that was not found.
    ///   - validIDs: Every id currently callable, sorted.
    public init(id: String, validIDs: [String]) {
        self.id = id
        self.validIDs = validIDs
    }
}

/// The Layer-3 source of truth: composes discovery, decoding, validation,
/// and the render pipeline into a catalog, built once at construction and
/// optionally kept fresh thereafter.
///
/// `SkillsRegistry` holds no opinion about where skills live: `roots` is
/// entirely the caller's choice, ordered from lowest to highest precedence,
/// the same contract `SkillDiscovery` and the folder watch already follow
/// (amended). A skill `SkillValidator` hides entirely (the
/// retired `partial: true` flag) never enters the catalog at all -- every
/// method below only ever sees the skills that survived validation
/// un-hidden.
///
/// With no watch service (the default), the catalog changes only when the
/// host calls `reload()` (or, for a marketplace-backed registry, on a
/// provider update). With the `DotfolderWatchService` of the host, the
/// registry also watches every layer root with one `DotfolderStackWatch` and
/// rebuilds the catalog once for each change. The watch starts after the
/// first read of the catalog, and the proof of each layer (`.live`) gives a
/// change that reads the catalog again, thus a change in the time between
/// the read and the start of the watch is not lost. Each rebuild swaps in a whole new
/// catalog atomically, so `metadata()`,
/// `commandListing()`, `preloadedBodies()`, `call(id:arguments:)`, and
/// `diagnostics` always read one complete generation of the catalog, never
/// a partially-rebuilt one, regardless of how many readers query
/// concurrently with a rebuild. Rebuilds run one at a time, thus an older
/// load never replaces a newer catalog. `onReload` publishes the refreshed
/// `[SkillMetadata]` once for each rebuild that changes the catalog -- the
/// seam a `SkillSearchAgent`'s `update(items:)` and preload refresh hang
/// off. A rebuild that finds the same catalog publishes nothing. The watcher
/// this registry wires is owned by it: every copy of a watching
/// registry shares one underlying watcher, stopped (and `onReload` finished)
/// once the last copy is deinitialized. `stopWatching()` stops the watcher
/// and the follow of the marketplace updates before that, for a registry
/// that a host keeps but does not use, for example for a closed session.
public struct SkillsRegistry: Sendable {
    /// The layers this registry was constructed over, lowest precedence
    /// first -- each with its `DotfolderStack.Source` and its root.
    ///
    /// `init(layers:mode:policy:watch:templateContext:)` and
    /// `init(stack:mode:policy:watch:templateContext:)` keep the source of each
    /// layer that they get. `init(roots:mode:policy:watch:templateContext:)` gets
    /// bare roots, which carry no source, thus it labels each root
    /// `.project` (`projectLayers(for:)`), and such a registry has no
    /// `.user` layer. A marketplace-backed registry holds the marketplace
    /// layers of its first plan in front of the local layers.
    ///
    /// `SkillWriter` reads these layers to find the `.user` or `.project`
    /// layer that it writes. It never computes a path of its own.
    ///
    /// A construction-time invariant: fixed for this registry's lifetime, so
    /// no holder can silently repoint it at a different set of layers after
    /// the catalog and every render pass (`StencilPass`'s partials stack)
    /// have already captured it.
    public let layers: [DotfolderStack.Layer]

    /// The root of each layer of `layers`, lowest precedence first --
    /// exactly as given to `init(roots:mode:policy:watch:templateContext:)`, or
    /// derived from a `DotfolderStack` by
    /// `init(stack:mode:policy:watch:templateContext:)`.
    public var roots: [URL] {
        layers.map(\.root)
    }

    /// The render policy every render call this registry makes honors.
    ///
    /// A construction-time invariant: fixed for this registry's lifetime, so
    /// a script/shell-disabled registry can never be re-enabled by a holder
    /// after construction.
    public let policy: RenderPolicy

    /// The mode of the tools of the host: `ToolMode.open` or
    /// `ToolMode.sandboxed`.
    ///
    /// The render pipeline gets it: in `ToolMode.sandboxed`, `ShellInjection`
    /// (pass 2) starts no process and leaves each injection site of a body
    /// unchanged. `SkillsToolContext` requires the same mode, thus the
    /// `skills` tool over this registry has no `run script` operation in
    /// `ToolMode.sandboxed`.
    ///
    /// A construction-time invariant, the same as `policy`: a holder cannot
    /// change the mode after the pipeline captured it.
    public let mode: ToolMode

    /// Every diagnostic of this registry's current catalog generation, each
    /// carrying the winning root's provenance, sorted by the id of the skill:
    /// the findings of `SkillValidator`, and one finding for each text that
    /// does not render with the template values of this registry. For a body
    /// that is not preloaded, only the syntax is checked.
    ///
    /// Reflects the same catalog generation `metadata()`,
    /// `commandListing()`, and `preloadedBodies()` currently read --
    /// refreshed after every rebuild, same as they are.
    public var diagnostics: [SkillDiagnostic] {
        diagnostics(of: catalogBox.snapshot)
    }

    /// Every finding of the current catalog generation in the shape of the
    /// catalog contract: the findings of ``diagnostics``, and then the
    /// findings of the facts file of the user layer, for example
    /// `FACTS_ORPHAN`. `list diagnostics` and the `diagnostics` query of the
    /// endpoint read it.
    var catalogDiagnostics: [CatalogDiagnostic] {
        let generation = catalogBox.snapshot
        return diagnostics(of: generation).map(\.catalogDiagnostic) + generation.factsDiagnostics
    }

    /// The count of the syntax checks of this registry that lexed a text:
    /// the seam of the tests of the cost of a load.
    var syntaxLexCount: Int {
        (pipeline.stencil as? StencilPass)?.syntaxLexCount.value ?? 0
    }

    /// Each entry of the facts file of the user layer in the current catalog
    /// generation, keyed by the id of the skill. The `changes` subscription
    /// of the endpoint compares two of these maps
    /// (`CatalogItemFacts.changedIDs(_:_:)`).
    var skillFacts: [String: ItemFacts] {
        catalogBox.snapshot.facts
    }

    /// A fresh subscription to this registry's refreshed metadata list, one
    /// publication for each rebuild that changes the catalog. One registry
    /// can have more than one consumer at the same time; `commandUpdates` is
    /// another.
    ///
    /// Each access registers an independent subscriber stream against the
    /// shared broadcaster, so any number of concurrent readers --
    /// this property accessed twice, or alongside `commandUpdates` -- each
    /// observe every publication in full; none steals another's elements.
    /// Each element is the full, current `metadata()` list -- not an
    /// incremental diff, the same full-catalog contract `metadata()` itself
    /// carries. A rebuild comes from `reload()`, from the watcher of a
    /// watching registry, and from each update of a marketplace
    /// provider, thus every registry publishes here, whatever `watch` is.
    /// Every subscription finishes once this registry (and every copy
    /// sharing its coordinator) is deinitialized.
    public var onReload: AsyncStream<[SkillMetadata]> {
        reloadBroadcaster.subscribe()
    }

    /// The number of `onReload` values that this registry published.
    /// Internal, for `@testable` access only: a rebuild publishes before it
    /// returns, thus the count is final after a `reload()`, and after the
    /// signal of a change of the watch (`watchBatchesRead`). A test counts the
    /// publications with no task and no wait for a time. `0` for a read-only
    /// view.
    var reloadPublicationCount: Int {
        reloadCoordinator?.publicationCount ?? 0
    }

    /// The count of the rebuilds of this registry: the seam of the test of
    /// the coalesced requests.
    var rebuildCount: Int {
        reloadCoordinator?.rebuilds.rebuildCount.value ?? 0
    }

    /// The count of the lexes of the templates while the lock of a rebuild
    /// was held: the seam of the test that the lock holds no check.
    var lexesInsideRebuildLock: Int {
        reloadCoordinator?.rebuilds.lexesInsideLock.value ?? 0
    }

    /// The count of the requests that wait for a queued rebuild.
    var waitingRebuildRequests: Int {
        reloadCoordinator?.rebuilds.waitingRequestCount ?? 0
    }

    /// Sets the step that each queued rebuild runs before its load: the seam
    /// of the test of the coalesced requests.
    ///
    /// - Parameter step: The step, or `nil` for none.
    func setBeforeQueuedRebuild(_ step: (@Sendable () -> Void)?) {
        reloadCoordinator?.rebuilds.beforeQueuedRebuild.withLock { $0 = step.map { step in LockedAction { step() } } }
    }

    /// The measure of the stops of each registry of the process: the count of
    /// the stops, the longest wait of a stop for the close of its rebuild
    /// queue, and the longest stop of the watches of a stop. A host or a test
    /// reads it to name the part of a stop that takes the time.
    public static var stopMeasure: SkillsStopMeasure {
        ReloadCoordinator.stopMeasure.withLock { $0 }
    }

    /// The measure of the one shared queue of the queued rebuilds of each
    /// registry of the process: its depth, its deepest, the longest wait of a
    /// rebuild and the longest rebuild. A host or a test reads it to know
    /// whether a rebuild waits for the rebuilds of other registries.
    public static var rebuildQueueMeasure: SkillsRebuildQueueMeasure {
        CatalogRebuilder.queueMeasure.withLock { $0 }
    }

    /// The most queued rebuilds of each registry of the process that ran at
    /// one time: the seam of the test of the bound of the shared queue.
    static var mostQueuedRebuildsAtOneTime: Int {
        CatalogRebuilder.queuedInFlight.withLock { $0.most }
    }

    /// Asks for a queued rebuild, as the folder watch does, and returns when
    /// a rebuild that started after the request is complete.
    func requestRebuild() async {
        await reloadCoordinator?.rebuilds.requestRebuild()
    }

    /// A read-only view of this registry over `generation`, with the same
    /// pipeline: the reads of a fingerprint of a generation before its swap.
    ///
    /// - Parameter generation: The generation to read.
    /// - Returns: The view.
    private func viewing(_ generation: CatalogGeneration) -> SkillsRegistry {
        SkillsRegistry(
            catalogBox: CatalogBox(generation), pipeline: pipeline, policy: policy, mode: mode, layers: layers,
            telemetry: telemetry, reloadBroadcaster: reloadBroadcaster)
    }

    /// One value after the rebuild of each change of the folder watch, also
    /// a rebuild that finds the same catalog: the change that was read.
    /// Internal, for `@testable` access only: a test knows that a change was
    /// read with no wait for a time, and tells the change of its own from
    /// the other changes of the same layer (a proof can give more than one).
    /// Empty and finished for a registry with no coordinator.
    var watchBatchesRead: AsyncStream<DotfolderChange> {
        reloadCoordinator?.batchesRead.subscribe() ?? AsyncStream { $0.finish() }
    }

    /// Returns when the start of the watch of this registry has ended: the
    /// registry watches its folders, or the start failed and
    /// ``watchFailures`` names each root. After this call,
    /// ``watchStates`` and ``watchFailures`` are final for the start. It
    /// has no time limit and does not throw, because the start of a watch
    /// can wait behind the system. Returns at once for a registry that
    /// watches no folder.
    public func awaitWatchStart() async {
        await reloadCoordinator?.awaitWatchStart()
    }

    /// Returns when each watch of this registry has stopped, after
    /// `stopWatching()`: also a watch whose start was in progress at the
    /// stop, which its start task stops.
    ///
    /// FOR A TEST GUARD ONLY (`@_spi(Testing)`): a guard that checks after a
    /// test that no folder stays watched calls it after `stopWatching()`.
    /// A product path, for example a session close, must NOT call it: the
    /// start of a watch can wait behind the system, and with no time limit.
    /// Returns at once for a registry that watches no folder.
    ///
    /// `stopWatching()` stopped the kept watch already, thus the one thing
    /// left is the task that starts the watch: a late watch is stopped in
    /// that task, and this call waits for it (``awaitWatchStart()``).
    @_spi(Testing)
    public func waitForWatchStops() async {
        await awaitWatchStart()
    }

    /// Reads every layer again, now, and swaps in the new catalog before it
    /// returns.
    ///
    /// This is the same rebuild that the watcher and a marketplace update
    /// run. A host calls it after it writes a skill, thus a registry with
    /// registry with no watch service sees the write too. The rebuild publishes one
    /// `onReload` value only when the new catalog differs from the current
    /// one, thus a write that the watcher of a watching registry also
    /// sees still gives exactly one value, and a `reload()` with no change
    /// on disk gives none.
    ///
    /// A read-only view (`detachedReader`) does not own the coordinator, and
    /// its `reload()` does nothing.
    public func reload() {
        reloadCoordinator?.reload()
    }

    /// Stops the follow of the changes: the watcher of the layer roots and
    /// the task of the marketplace updates.
    ///
    /// A host calls it when it does not use the registry for a time but
    /// keeps it, for example for a closed session. After the call, a change
    /// of a layer gives no rebuild and no `onReload` value. `metadata()` and
    /// each other read give the last catalog. A later `reload()` reads the
    /// layers again and publishes its catalog, but it does not start the
    /// watcher again.
    ///
    /// The call drops a rebuild that a change asked for and that did not
    /// start: such a rebuild waits on the one shared queue of the process,
    /// and no one reads it after the stop. The call waits until a rebuild
    /// that runs now is complete, and it stops the kept watch, which returns
    /// at once. It never waits for a watch whose start is in progress: that
    /// watch stops itself when its start ends. Thus no `onReload` value of a
    /// change comes after the call returns, and a stop never waits for the
    /// rebuilds of other registries or for the start of a watch. A test
    /// guard that must see no watched folder then calls
    /// `waitForWatchStops()`.
    ///
    /// A second call does nothing. A registry with no watch service and no
    /// marketplace provider follows no change, thus the call does nothing.
    /// A read-only view (`detachedReader`) does not own the coordinator,
    /// and its call does nothing.
    public func stopWatching() async {
        await reloadCoordinator?.stopWatching()
    }

    /// Whether this registry follows the changes of its layers now: its
    /// watcher runs, or its task follows the marketplace updates.
    ///
    /// Internal, for `@testable` access only.
    var isFollowingChanges: Bool {
        reloadCoordinator?.isFollowingChanges ?? false
    }

    /// This registry's render pipeline, wired to the real passes 1-3.
    private let pipeline: RenderPipeline

    /// The atomically-swappable holder for this registry's current catalog
    /// generation and its diagnostics.
    ///
    /// Every copy of a given `SkillsRegistry` shares the same `CatalogBox`
    /// instance, so a rebuild triggered through one copy's watcher is
    /// immediately visible to every other copy.
    private let catalogBox: CatalogBox

    /// Gives each `onReload` subscriber every publication of a rebuild.
    ///
    /// Every copy of a registry, and every read-only view of it, shares this
    /// one broadcaster.
    private let reloadBroadcaster: EventBroadcaster<[SkillMetadata]>

    /// Owns the rebuild, the folder watch of a watching registry,
    /// and the end of `onReload`. Every registry that an initializer gives
    /// has one; `nil` only for a read-only view.
    ///
    /// Retained for its lifetime: `ReloadCoordinator.deinit` stops the
    /// watcher and finishes `onReload`, so keeping this field alive for as
    /// long as any copy of the registry exists is what makes the watcher's
    /// lifecycle "owned by the registry" a real guarantee rather than a
    /// comment.
    private let reloadCoordinator: ReloadCoordinator?

    /// The tracer, the metrics factory and the logger of each catalog load
    /// and each skill load.
    ///
    /// A catalog load (the build at construction and the rebuild of each hot
    /// reload) opens one ``SkillsTracing/SpanName/catalogLoad`` span and
    /// records one ``SkillsTracing/MetricName/skillsLoaded`` value. A skill
    /// load (`call(id:arguments:)`) opens one
    /// ``SkillsTracing/SpanName/skillLoad`` span and writes one "enter"
    /// record. Every public initializer gives the default telemetry, which
    /// reads the bootstrapped tracer, the factory of the current task and a
    /// new logger of the label `SkillsTracing.LoggerLabel.registry` when a
    /// load starts. A test gives explicit values through
    /// `init(layers:mode:policy:watch:telemetry:templateContext:)`.
    private let telemetry: SkillsTracing.Telemetry

    /// This registry's current catalog generation, keyed by id.
    private var catalog: [String: CatalogEntry] {
        catalogBox.snapshot.catalog
    }

    /// This registry's catalog entries matching `predicate`, sorted by id.
    ///
    /// The shared iteration order every public listing method builds its
    /// rows from, so `metadata()`, `commandListing()`, and
    /// `preloadedBodies()` can never drift out of sync on how they sort or
    /// filter the same underlying catalog.
    ///
    /// - Parameter predicate: Which catalog entries to include. Defaults to
    ///   every entry.
    /// - Returns: The matching entries, sorted by id.
    private func sortedCatalogEntries(where predicate: (CatalogEntry) -> Bool = { _ in true }) -> [CatalogEntry] {
        catalog.values.filter(predicate).sorted { $0.id < $1.id }
    }

    // MARK: - Construction

    /// The watch of the layer roots of a registry. The caller always states
    /// it: a host gives its one watch service, and a registry that watches no
    /// folder says `.none`.
    public enum Watch: Sendable {
        /// Watch each layer root through the one watch service of the host.
        case service(DotfolderWatchService)
        /// Watch no folder. The catalog changes only on `reload()` and on an
        /// update of the marketplaces.
        case none

        /// The watch service, or `nil` for `.none`.
        var service: DotfolderWatchService? {
            switch self {
            case .service(let service): service
            case .none: nil
            }
        }
    }

    /// Creates a registry with an explicit telemetry and an explicit watch.
    /// Internal: a test gives a service with fake changes.
    ///
    /// - Parameters:
    ///   - layers: The layers, lowest precedence first.
    ///   - mode: The mode of the tools of the host.
    ///   - policy: The render policy.
    ///   - watch: The watch of every layer root, or `.none` to watch no
    ///     folder.
    ///   - telemetry: The tracer, the metrics factory and the logger.
    ///   - templateContext: The session template context of every render.
    init(
        layers: [DotfolderStack.Layer], mode: ToolMode, policy: RenderPolicy, watch: Watch,
        telemetry: SkillsTracing.Telemetry, templateContext: [String: TemplateValue] = [:]
    ) {
        self.init(
            source: LayerSource(plan: { LayerPlan(localLayers: layers) }, marketplaceUpdates: nil),
            mode: mode, policy: policy, watchService: watch.service, telemetry: telemetry,
            templateContext: templateContext)
    }

    // MARK: - The public initializers

    /// Creates a registry over `roots`, each one a `.project` layer, lowest
    /// precedence first, and builds its catalog once, immediately.
    ///
    /// With `.service`, the registry watches each root and rebuilds its
    /// catalog once for each change. A host gives its one
    /// `DotfolderWatchService`, so that one FSEvents stream watches the
    /// folders of all its packages. With `.none`, the catalog changes only
    /// on `reload()`.
    ///
    /// - Parameters:
    ///   - roots: The layer roots, lowest precedence first.
    ///   - mode: The mode of the tools of the host.
    ///   - policy: The render policy.
    ///   - watch: The watch of the layer roots: `.service` with the one
    ///     watch service of the host, or `.none` to watch no folder.
    ///   - templateContext: The session template context of every render.
    public init(
        roots: [URL], mode: ToolMode, policy: RenderPolicy = RenderPolicy(),
        watch: Watch, templateContext: [String: TemplateValue] = [:]
    ) {
        self.init(
            layers: Self.projectLayers(for: roots), mode: mode, policy: policy, watch: watch,
            templateContext: templateContext)
    }

    /// Creates a registry over the layers of a stack, and builds its catalog
    /// once, immediately. With `.service`, it watches each layer root.
    ///
    /// - Parameters:
    ///   - stack: The stack of the layers.
    ///   - mode: The mode of the tools of the host.
    ///   - policy: The render policy.
    ///   - watch: The watch of the layer roots: `.service` with the one
    ///     watch service of the host, or `.none` to watch no folder.
    ///   - templateContext: The session template context of every render.
    public init(
        stack: DotfolderStack, mode: ToolMode, policy: RenderPolicy = RenderPolicy(),
        watch: Watch, templateContext: [String: TemplateValue] = [:]
    ) {
        self.init(layers: stack.layers, mode: mode, policy: policy, watch: watch, templateContext: templateContext)
    }

    /// Creates a registry over some layers, lowest precedence first, and
    /// builds its catalog once, immediately. With `.service`, it
    /// watches each layer root.
    ///
    /// - Parameters:
    ///   - layers: The layers, lowest precedence first.
    ///   - mode: The mode of the tools of the host.
    ///   - policy: The render policy.
    ///   - watch: The watch of the layer roots: `.service` with the one
    ///     watch service of the host, or `.none` to watch no folder.
    ///   - templateContext: The session template context of every render.
    public init(
        layers: [DotfolderStack.Layer], mode: ToolMode, policy: RenderPolicy = RenderPolicy(),
        watch: Watch, templateContext: [String: TemplateValue] = [:]
    ) {
        self.init(
            layers: layers, mode: mode, policy: policy, watch: watch,
            telemetry: SkillsTracing.Telemetry(), templateContext: templateContext)
    }

    /// Creates a registry over the marketplace layers and a stack, and builds
    /// its catalog once, immediately. It rebuilds on each update of the
    /// provider. With `.service`, it also watches each local root and
    /// the root of each marketplace layer that a folder on this computer
    /// backs.
    ///
    /// - Parameters:
    ///   - marketplaces: The provider of the marketplace layers.
    ///   - stack: The stack of the local layers.
    ///   - mode: The mode of the tools of the host.
    ///   - policy: The render policy.
    ///   - watch: The watch of the layer roots: `.service` with the one
    ///     watch service of the host, or `.none` to watch no folder.
    ///   - templateContext: The session template context of every render.
    public init(
        marketplaces: some MarketplaceLayerProviding, stack: DotfolderStack, mode: ToolMode,
        policy: RenderPolicy = RenderPolicy(), watch: Watch,
        templateContext: [String: TemplateValue] = [:]
    ) {
        let localLayers = stack.layers
        self.init(
            source: LayerSource(
                plan: {
                    LayerPlan(
                        marketplaceLayers: marketplaces.marketplaceLayers(), localLayers: localLayers)
                },
                marketplaceUpdates: marketplaces.layerUpdates),
            mode: mode, policy: policy, watchService: watch.service, telemetry: SkillsTracing.Telemetry(),
            templateContext: templateContext)
    }

    /// The state of the watch of each watched layer, after the start of the
    /// watch. A layer is `.notWatched` until the proof of its root; then it is
    /// `.live`. A layer whose root does not exist is `.waitingForFolder`.
    /// Empty before the start of the watch, after `stopWatching()`, for a
    /// registry that watches no folder, and for a read-only view.
    public var watchStates: [DotfolderStack.Layer: DotfolderWatchState] {
        get async {
            await reloadCoordinator?.watchStates ?? [:]
        }
    }

    /// One layer root that the watch could not watch, with the text of the
    /// failure.
    public struct WatchFailure: Sendable, Equatable {
        /// The layer root that is not watched.
        public let folder: URL

        /// The text of the failure of the folder watcher.
        public let reason: String
    }

    /// The layer roots that the watch could not watch, one entry for each,
    /// in a stable order of the path.
    ///
    /// Empty while the watch runs, before the start of the watch ends
    /// (call ``awaitWatchStart()`` first),
    /// after `stopWatching()`, and for a registry that watches no folder
    /// (`watch: .none`). A layer that waits for its proof, or whose root
    /// does not exist yet, is not a failure. The catalog loads the same
    /// way in both cases: a registry that cannot watch still serves its
    /// first read, and `reload()` still reads again.
    public var watchFailures: [WatchFailure] {
        get async {
            await watchStates
                .compactMap { layer, state -> WatchFailure? in
                    guard case .notWatched(let reason?) = state else { return nil }
                    return WatchFailure(folder: layer.root, reason: reason)
                }
                .sorted { $0.folder.path < $1.folder.path }
        }
    }

    /// Creates a `SkillsRegistry` over whatever computes its layers,
    /// building its catalog once, immediately -- the one designated
    /// initializer every other one funnels through.
    ///
    /// `layers` and the render pipeline are construction-time invariants, thus they come from the first plan and
    /// never move; a later rebuild changes only the catalog and its
    /// diagnostics.
    ///
    /// - Parameters:
    ///   - source: How to compute the layers of each catalog generation,
    ///     and what makes them change.
    ///   - mode: The mode of the tools of the host. In `ToolMode.sandboxed`
    ///     a body render starts no process. It has no default: each host
    ///     states its mode.
    ///   - policy: The render policy every render call this registry makes
    ///     honors.
    ///   - watchService: The watch service of every layer root, or `nil` to
    ///     watch no folder. The watch starts after the first read of the
    ///     catalog, and the proof of each layer reads again.
    ///   - telemetry: The tracer, the metrics factory and the logger of each
    ///     catalog load and each skill load.
    ///   - templateContext: The session template context of every render,
    ///     which pass 3 interpolates above the environment.
    private init(
        source: LayerSource, mode: ToolMode, policy: RenderPolicy, watchService: DotfolderWatchService?,
        telemetry: SkillsTracing.Telemetry, templateContext: [String: TemplateValue]
    ) {
        let plan = source.plan()
        layers = plan.layers
        self.policy = policy
        self.mode = mode
        self.telemetry = telemetry

        catalogBox = CatalogBox(Self.loadCatalog(plan: plan, telemetry: telemetry))
        // The stenciled stack of Extras keeps the process environment out of
        // its own ladder, thus this registry reads the environment one time,
        // here, and pass 3 interpolates it below the named arguments of a
        // skill. One read also keeps every render of one registry on one set
        // of values. The session template context of the host sits above
        // the environment, thus an ambient variable never shadows it.
        pipeline = RenderPipeline(
            argumentSubstitution: ArgumentSubstitution(), shellInjection: ShellInjection(mode: mode),
            stencil: StencilPass(
                layers: plan.layers, environment: ProcessInfo.processInfo.environment,
                templateContext: templateContext))

        let broadcaster = EventBroadcaster<[SkillMetadata]>()
        reloadBroadcaster = broadcaster

        // A read-only view sharing this registry's own `catalogBox`, given
        // to `CatalogRebuilder` so it can recompute `metadata()` after
        // every rebuild through the exact same rendering path every other
        // reader uses, without duplicating any of it.
        let reader = SkillsRegistry(
            catalogBox: catalogBox, pipeline: pipeline, policy: policy, mode: mode, layers: layers,
            telemetry: telemetry,
            reloadBroadcaster: broadcaster)
        let rebuilder = CatalogRebuilder(
            source: source, catalogBox: catalogBox, reader: reader, broadcaster: broadcaster, telemetry: telemetry)
        let coordinator = ReloadCoordinator(
            rebuilder: rebuilder, watchService: watchService, watchedLayers: plan.watchedLayers,
            marketplaceUpdates: source.marketplaceUpdates, broadcaster: broadcaster)
        coordinator.start()
        reloadCoordinator = coordinator
    }

    /// The ordered layers of one catalog generation, and which marketplace
    /// each of them came from.
    private struct LayerPlan: Sendable {
        /// The layers, lowest precedence first.
        let layers: [DotfolderStack.Layer]
        /// Which marketplace each entry of `layers` came from.
        let marketplaces: MarketplaceProvenanceIndex

        /// The layers that a watching registry watches: every local layer,
        /// and each marketplace layer that a folder on this computer backs.
        ///
        /// A cache-backed marketplace layer is not here: its snapshot swap
        /// sends no reliable file-system event, thus it rebuilds on a value of
        /// `LayerSource.marketplaceUpdates` instead.
        let watchedLayers: [DotfolderStack.Layer]

        /// Creates a plan of local layers only, which names no marketplace.
        ///
        /// - Parameter localLayers: The layers, lowest precedence first.
        init(localLayers: [DotfolderStack.Layer]) {
            layers = localLayers
            marketplaces = MarketplaceProvenanceIndex()
            watchedLayers = localLayers
        }

        /// Creates a plan of marketplace layers in front of local layers.
        ///
        /// - Parameters:
        ///   - marketplaceLayers: The marketplace layers, lowest precedence
        ///     first; they all sit below `localLayers`.
        ///   - localLayers: The local layers, lowest precedence first.
        init(marketplaceLayers: [MarketplaceLayer], localLayers: [DotfolderStack.Layer]) {
            layers = marketplaceLayers.map(\.layer) + localLayers
            let named: [MarketplaceProvenanceIndex.Entry?] = marketplaceLayers.map {
                MarketplaceProvenanceIndex.Entry(provenance: $0.provenance)
            }
            let unnamed: [MarketplaceProvenanceIndex.Entry?] = localLayers.map { _ in nil }
            marketplaces = MarketplaceProvenanceIndex(byLayerIndex: named + unnamed)
            watchedLayers = marketplaceLayers.filter(\.isWatchable).map(\.layer) + localLayers
        }

        /// The layer directories that give the files of `discovered`,
        /// lowest precedence first, each with the layer that gives it.
        ///
        /// Discovery names the layer of each contributing directory by its
        /// index in the layer list it ran over, which is this plan's own
        /// `layers`. An index this plan does not hold is dropped rather
        /// than trapped: the plan is recomputed for every rebuild, so a
        /// stale record must cost one directory and never the whole
        /// catalog.
        ///
        /// - Parameter discovered: The discovery record of one skill.
        /// - Returns: One entry per contributing directory, in the order
        ///   discovery gives them.
        func contributingDirectories(for discovered: DiscoveredSkill) -> [ContributingDirectory] {
            discovered.contributingDirectories.compactMap { contributing in
                guard layers.indices.contains(contributing.rootIndex) else { return nil }
                return ContributingDirectory(
                    directory: contributing.skillDirectory, layer: layers[contributing.rootIndex])
            }
        }

    }

    /// How one registry computes the layers of each catalog generation, and
    /// what makes them change.
    private struct LayerSource: Sendable {
        /// Computes the layers of the next catalog generation. Called once
        /// at construction, and again for every rebuild, because a
        /// marketplace's commit changes between calls.
        let plan: @Sendable () -> LayerPlan

        /// One value for each marketplace update, or `nil` when no provider
        /// backs this registry.
        let marketplaceUpdates: AsyncStream<Void>?
    }

    /// Builds a read-only view of an existing registry's live catalog, with
    /// reload disabled -- `CatalogRebuilder`'s own vantage point for
    /// recomputing `metadata()` after a rebuild via the registry's real
    /// rendering path, rather than a duplicate of it.
    ///
    /// - Parameters:
    ///   - catalogBox: The catalog holder to share with the registry this
    ///     view was built from.
    ///   - pipeline: The render pipeline to share.
    ///   - policy: The render policy to share.
    ///   - mode: The tool mode to share.
    ///   - layers: The layers to share.
    ///   - telemetry: The telemetry to share.
    ///   - reloadBroadcaster: The `onReload` broadcaster to share.
    private init(
        catalogBox: CatalogBox, pipeline: RenderPipeline, policy: RenderPolicy, mode: ToolMode,
        layers: [DotfolderStack.Layer], telemetry: SkillsTracing.Telemetry,
        reloadBroadcaster: EventBroadcaster<[SkillMetadata]>
    ) {
        self.layers = layers
        self.policy = policy
        self.mode = mode
        self.catalogBox = catalogBox
        self.pipeline = pipeline
        self.telemetry = telemetry
        self.reloadBroadcaster = reloadBroadcaster
        reloadCoordinator = nil
    }

    /// Builds a view of `base` that renders with `pipeline`: every other
    /// stored value, the reload coordinator too, is the one of `base`.
    ///
    /// - Parameters:
    ///   - base: The registry to share the catalog and the reload of.
    ///   - pipeline: The render pipeline of the view.
    private init(base: SkillsRegistry, pipeline: RenderPipeline) {
        layers = base.layers
        policy = base.policy
        mode = base.mode
        catalogBox = base.catalogBox
        self.pipeline = pipeline
        telemetry = base.telemetry
        reloadBroadcaster = base.reloadBroadcaster
        reloadCoordinator = base.reloadCoordinator
    }

    /// Wraps every root in a `.project` `DotfolderStack.Layer`, so
    /// `StencilPass` (partials resolution) and each catalog entry's
    /// `winningLayer` have a `Layer` to work with despite a bare `roots`
    /// list carrying no source of its own.
    ///
    /// - Parameter roots: The layer roots to wrap, in the order given.
    /// - Returns: One `.project` `Layer` per root, same order.
    private static func projectLayers(for roots: [URL]) -> [DotfolderStack.Layer] {
        roots.map { DotfolderStack.Layer(source: .project, root: $0) }
    }

    // MARK: - Catalog

    /// One layer directory that gives files of a skill, with the layer that
    /// gives that directory.
    ///
    /// The unit of override is the file, thus a skill of the combined view
    /// has one of these for each layer that holds a directory of its id.
    /// A directory here gives every file that no higher layer holds, even
    /// when the winning `SKILL.md` is in another layer -- which is why the
    /// layer of each directory is here, and not the layer of `SKILL.md`
    /// alone.
    ///
    /// The type is public because `RenderRequest` carries a list of it: pass
    /// 3 finds the file that an `{% include %}` names in these directories.
    public struct ContributingDirectory: Sendable {
        /// The layer directory itself, the directory of the skill's id
        /// under `layer.root`.
        public let directory: URL

        /// The layer that gives `directory`. A resource operation reads its
        /// source to say which layer a file comes from, and pass 3 reads it
        /// to keep an include in the partial scope of the winning layer.
        public let layer: DotfolderStack.Layer

        /// Creates a `ContributingDirectory`.
        ///
        /// - Parameters:
        ///   - directory: The directory of the skill's id under `layer.root`.
        ///   - layer: The layer that gives `directory`.
        public init(directory: URL, layer: DotfolderStack.Layer) {
            self.directory = directory
            self.layer = layer
        }
    }

    /// One skill that survived validation un-hidden, with everything a
    /// render call or a listing/metadata row needs.
    private struct CatalogEntry: Sendable {
        let id: String
        let frontmatter: SkillFrontmatter
        let body: String
        let skillDirectory: URL
        let winningLayer: DotfolderStack.Layer
        /// Every layer directory of this skill, lowest precedence first,
        /// each with the layer that gives it.
        ///
        /// `skillDirectory` and `winningLayer` name the one directory that
        /// gives `SKILL.md`; this list names each directory that gives any
        /// file at all, that one included.
        let contributingDirectories: [ContributingDirectory]
        /// The marketplace `winningLayer` came from, or `nil` for a local
        /// skill.
        let marketplace: MarketplaceProvenance?
        /// The winning layer, as a diagnostic of this skill gives it.
        let provenance: SkillDiagnostic.Provenance
        /// The dates of the winning `SKILL.md`, read with this generation.
        let fileDates: FileDates
        /// The effective tags: the tags of the winning `SKILL.md` and the
        /// tags of the facts file, each tag one time by `TagKey`.
        let tags: [String]
        let isModelVisible: Bool
        let isUserInvocable: Bool
        let isPreloaded: Bool

        /// Builds a `CatalogEntry` from one validated, un-hidden skill.
        ///
        /// - Parameters:
        ///   - validated: The validated skill; `validated.isHidden` must
        ///     already be `false` -- the caller excludes hidden skills
        ///     before ever reaching this initializer.
        ///   - discovered: The same skill's discovery record, supplying its
        ///     own directory.
        ///   - winningLayer: The `Layer` `discovered.rootIndex` resolves
        ///     to.
        ///   - contributingDirectories: Every layer directory of this
        ///     skill, lowest precedence first, each with the layer that
        ///     gives it.
        ///   - marketplace: The marketplace that layer came from, or `nil`
        ///     for a local skill.
        ///   - tags: The effective tags of the skill
        ///     (`CatalogTags.effective(fileTags:facts:)`).
        init(
            validated: ValidatedSkill, discovered: DiscoveredSkill, winningLayer: DotfolderStack.Layer,
            contributingDirectories: [ContributingDirectory], marketplace: MarketplaceProvenance?, tags: [String]
        ) {
            id = validated.id
            frontmatter = validated.frontmatter
            body = validated.body
            skillDirectory = discovered.skillDirectory
            self.winningLayer = winningLayer
            self.contributingDirectories = contributingDirectories
            self.marketplace = marketplace
            provenance = SkillDiagnostic.Provenance(discovered: discovered, marketplace: marketplace)
            fileDates = FileDates(of: SkillDiscovery.skillFileURL(in: discovered.skillDirectory))
            self.tags = tags

            let visibility = ResolvedVisibility(validated: validated)
            isModelVisible = visibility.isModelVisible
            isUserInvocable = visibility.isUserInvocable
            isPreloaded = visibility.isPreloaded
        }
    }

    /// Derived model/user/preload visibility for one validated, un-hidden
    /// skill.
    ///
    /// Each axis independently combines the validator's own eligibility
    /// flag (whether the skill can appear on that surface at all -- e.g. an
    /// excluded-for-missing-description skill) with the skill's own
    /// frontmatter opt-out/opt-in for that axis:
    ///
    /// | Frontmatter | `isModelVisible` | `isUserInvocable` | `isPreloaded` |
    /// |---|---|---|---|
    /// | default | `true` | `true` | `false` |
    /// | `disable-model-invocation: true` | `false` | `true` | `false` |
    /// | `user-invocable: false` | `true` | `false` | `false` |
    /// | `preload: true` | `true` | `true` | `true` |
    ///
    /// The table's fifth row -- fully hidden -- never reaches this
    /// resolver: `SkillsRegistry` excludes a `ValidatedSkill.isHidden`
    /// skill from the catalog before visibility is ever computed, so every
    /// row this type actually produces is one of the four above.
    private struct ResolvedVisibility: Sendable {
        let isModelVisible: Bool
        let isUserInvocable: Bool
        let isPreloaded: Bool

        /// Derives this visibility from one validated skill.
        ///
        /// - Parameter validated: The validated skill to derive visibility
        ///   for.
        init(validated: ValidatedSkill) {
            isModelVisible =
                validated.isModelVisibleEligible && validated.frontmatter.disableModelInvocation != true
            isUserInvocable = validated.isUserInvocableEligible && validated.frontmatter.userInvocable != false
            isPreloaded = validated.frontmatter.preload == true
        }
    }

    /// One skill that passed validation, and whether its `enabled` key
    /// leaves it on.
    private struct LoadedSkill: Sendable {
        /// The validated skill.
        let validated: ValidatedSkill

        /// Whether the skill is on.
        let isEnabled: Bool
    }

    /// One catalog generation: what one build reads from the layers.
    ///
    /// `catalog` holds the skills that are on, and every surface reads only
    /// it. `disabled` holds the skills that their `enabled` key turns off,
    /// and only `records()` reads it, so a host view can list them.
    private struct CatalogGeneration: Sendable {
        /// The skills that are on, keyed by id.
        let catalog: [String: CatalogEntry]

        /// The skills that are off, keyed by id.
        let disabled: [String: CatalogEntry]

        /// Every diagnostic the build raised. `diagnostics(of:)` adds the
        /// findings of the render, which the build does not do.
        let diagnostics: [SkillDiagnostic]

        /// Each entry of the facts file of the user layer, keyed by the id of
        /// the skill, as `CatalogItemFacts.allFacts()` gave it for this
        /// build. Empty when the registry has no user layer.
        let facts: [String: ItemFacts]

        /// The findings of the facts file (`CatalogItemFacts.diagnostics(knownIDs:)`):
        /// for example `FACTS_ORPHAN` for an entry whose id names no skill.
        let factsDiagnostics: [CatalogDiagnostic]

        /// The text of each `_partials/` file of the layers, by its path:
        /// a source of a render, thus a source of the fingerprint.
        let partials: [String: String]

        /// Makes one row for each skill, the skills that are off included.
        ///
        /// - Parameter makeRow: Makes the row of a skill. Its second argument
        ///   tells whether the skill is on.
        /// - Returns: The rows, sorted by the id of the skill.
        func rows<Row>(_ makeRow: (CatalogEntry, Bool) -> Row) -> [Row] {
            let skills = catalog.values.map { (entry: $0, isEnabled: true) }
                + disabled.values.map { (entry: $0, isEnabled: false) }
            return skills.sorted { $0.entry.id < $1.entry.id }.map { makeRow($0.entry, $0.isEnabled) }
        }
    }

    /// Builds one catalog generation in one
    /// ``SkillsTracing/SpanName/catalogLoad`` span, and records its size.
    ///
    /// The construction of a registry and the rebuild of each hot reload
    /// both come here, thus each build gives one span and one
    /// ``SkillsTracing/MetricName/skillsLoaded`` value. The span holds the
    /// number of skills and the number of diagnostics. A build reads files
    /// and runs no shell command or model, thus it writes no "enter" record.
    ///
    /// - Parameters:
    ///   - plan: The layers to build the catalog over, lowest precedence
    ///     first, and the marketplace each of them came from.
    ///   - telemetry: The tracer and the metrics factory of the build.
    /// - Returns: The same value as ``buildCatalog(plan:)``.
    private static func loadCatalog(plan: LayerPlan, telemetry: SkillsTracing.Telemetry) -> CatalogGeneration {
        telemetry.tracer.withSpan(SkillsTracing.SpanName.catalogLoad) { span in
            let built = buildCatalog(plan: plan)
            span.attributes[SkillsTracing.AttributeKey.skillCount] = built.catalog.count
            span.attributes[SkillsTracing.AttributeKey.diagnosticCount] = built.diagnostics.count
            telemetry.recordSkillsLoaded(built.catalog.count)
            return built
        }
    }

    /// Discovers, decodes, and validates every skill across `layers`'
    /// roots, folding the un-hidden survivors into a catalog keyed by id.
    ///
    /// A skill that is off, by its `enabled` key, is not a survivor. Thus
    /// it is in no surface: not the model list, not search, not the
    /// preload, and not the user `/` menu. It goes into the `disabled` part
    /// of the generation instead, which only `records()` reads.
    ///
    /// The facts file of the user layer (`SkillFactsFile`) gives more tags to
    /// each skill. For a read-only skill, its `enabled` value also replaces
    /// the `enabled` key of the `SKILL.md`, because the person cannot write
    /// that file.
    ///
    /// - Parameter plan: The layers to build the catalog over, lowest
    ///   precedence first, and the marketplace each of them came from.
    /// - Returns: The catalog, the skills that are off, both keyed by id,
    ///   plus every diagnostic raised while validating (including for skills
    ///   excluded from the catalog).
    private static func buildCatalog(plan: LayerPlan) -> CatalogGeneration {
        var catalog: [String: CatalogEntry] = [:]
        var disabled: [String: CatalogEntry] = [:]
        var diagnostics: [SkillDiagnostic] = []
        let documents = Self.skillDocuments(layers: plan.layers)
        let factsFile = SkillFactsFile.facts(in: plan.layers)
        let facts = factsFile?.allFacts() ?? [:]
        let discoveredSkills = SkillDiscovery(layers: plan.layers).discover()

        for discovered in discoveredSkills {
            let winningLayer = plan.layers[discovered.rootIndex]
            let itemFacts = facts[discovered.id]
            let validation = Self.validate(
                discovered: discovered, document: documents[discovered.id]?.value,
                enabledFact: Self.enabledFact(itemFacts, of: winningLayer), marketplaces: plan.marketplaces,
                diagnostics: &diagnostics)
            guard let loaded = validation, !loaded.validated.isHidden else {
                continue
            }
            let fileTags = loaded.validated.frontmatter.fileTags(
                file: SkillDiscovery.skillFileURL(in: discovered.skillDirectory).path)
            let entry = CatalogEntry(
                validated: loaded.validated, discovered: discovered, winningLayer: winningLayer,
                contributingDirectories: plan.contributingDirectories(for: discovered),
                marketplace: plan.marketplaces.provenance(atLayerIndex: discovered.rootIndex),
                tags: CatalogTags.effective(fileTags: fileTags.tags, facts: itemFacts))
            if SkillWriteLayer(source: winningLayer.source) != nil, itemFacts?.enabled != nil {
                diagnostics.append(
                    Self.advisoryDiagnostic(
                        .ignoredFactsEnabled, Self.ignoredFactsEnabledMessage(id: discovered.id),
                        discovered: discovered, marketplaces: plan.marketplaces))
            }
            guard loaded.isEnabled else {
                disabled[discovered.id] = entry
                continue
            }
            diagnostics.append(
                contentsOf: Self.inferenceDiagnostics(
                    validated: loaded.validated, discovered: discovered, marketplaces: plan.marketplaces))
            diagnostics.append(
                contentsOf: fileTags.diagnostics.map { message in
                    Self.advisoryDiagnostic(
                        .invalidTags, message, discovered: discovered, marketplaces: plan.marketplaces)
                })
            catalog[discovered.id] = entry
        }

        return CatalogGeneration(
            catalog: catalog, disabled: disabled, diagnostics: diagnostics, facts: facts,
            factsDiagnostics: factsFile?.diagnostics(knownIDs: Set(discoveredSkills.map(\.id))) ?? [],
            partials: partialFiles(of: plan.layers, skills: discoveredSkills))
    }

    /// The name of the folder of the partials of a layer and of a skill.
    private static let partialsFolderName = "_partials"

    /// Reads the text of each `_partials/` file that a render can read: in
    /// the root of the layers, and in the folder of each skill. The stack of
    /// Extras reads them, with its rule of the winning copy.
    ///
    /// - Parameters:
    ///   - layers: The layers of the build.
    ///   - skills: The skills that the build discovered.
    /// - Returns: The text of each winning file, by its path relative to the
    ///   layer roots.
    private static func partialFiles(
        of layers: [DotfolderStack.Layer], skills: [DiscoveredSkill]
    ) -> [String: String] {
        let stack = DotfolderStack(layers: layers)
        let folders = [partialsFolderName] + skills.map { "\($0.id)/\(partialsFolderName)" }
        var files: [String: String] = [:]
        for folder in folders {
            for (path, located) in stack.tree(folder) {
                files["\(folder)/\(path)"] = located.value
            }
        }
        return files
    }

    /// The text of the advisory `IGNORED_FACTS_ENABLED` of a writable skill
    /// whose entry in the facts file has `enabled`: its `SKILL.md` holds
    /// `enabled` (rules d and t of the tags design).
    ///
    /// - Parameter id: The id of the skill.
    /// - Returns: The text of the shared surface.
    private static func ignoredFactsEnabledMessage(id: String) -> String {
        "\(id) is writable, so the enabled of its facts entry is ignored; its file holds enabled."
    }

    /// An advisory diagnostic of a skill that loads: for example
    /// `INVALID_TAGS` for a `tags` key that is not a list of texts.
    ///
    /// - Parameters:
    ///   - code: The code of the diagnostic.
    ///   - message: The text of the diagnostic.
    ///   - discovered: The skill's discovery record, for the id and the
    ///     provenance, which names the file.
    ///   - marketplaces: Which marketplace each layer came from, so the
    ///     provenance names it.
    /// - Returns: The diagnostic.
    private static func advisoryDiagnostic(
        _ code: SkillDiagnostic.Code, _ message: String, discovered: DiscoveredSkill,
        marketplaces: MarketplaceProvenanceIndex
    ) -> SkillDiagnostic {
        diagnostic(code: code, severity: .advisory, discovered: discovered, marketplaces: marketplaces, message: message)
    }

    /// The `enabled` value of the facts file that a skill obeys.
    ///
    /// Only a read-only skill obeys it: a skill of the user layer or of the
    /// project layer keeps its `enabled` key in its own `SKILL.md`.
    ///
    /// - Parameters:
    ///   - facts: The entry of the skill in the facts file, or `nil`.
    ///   - layer: The layer that gives the winning `SKILL.md` of the skill.
    /// - Returns: The value, or `nil` when the skill obeys its `SKILL.md`.
    private static func enabledFact(_ facts: ItemFacts?, of layer: DotfolderStack.Layer) -> Bool? {
        SkillWriteLayer(source: layer.source) == nil ? facts?.enabled : nil
    }

    /// Runs `ParameterInference` over `validated` and converts every
    /// resulting source-mismatch note (e.g. `arguments:`/`argument-hint:`
    /// arity disagreement) into a `SkillDiagnostic`, carrying `discovered`'s
    /// winning-root provenance. A diagnostic flags a mismatch between
    /// sources.
    ///
    /// - Parameters:
    ///   - validated: The validated skill to infer parameters for.
    ///   - discovered: Its discovery record, for provenance.
    ///   - marketplaces: Which marketplace each layer came from, so the
    ///     provenance names it.
    /// - Returns: One advisory `SkillDiagnostic` per inference note; empty
    ///   when the sources agree.
    private static func inferenceDiagnostics(
        validated: ValidatedSkill, discovered: DiscoveredSkill, marketplaces: MarketplaceProvenanceIndex
    ) -> [SkillDiagnostic] {
        let provenance = SkillDiagnostic.Provenance(
            discovered: discovered, marketplace: marketplaces.provenance(atLayerIndex: discovered.rootIndex))
        return ParameterInference.infer(frontmatter: validated.frontmatter, body: validated.body).diagnostics
            .map { message in
                SkillDiagnostic(
                    code: .mismatchedArguments, severity: .advisory, skillID: validated.id, provenance: provenance,
                    message: message)
            }
    }

    /// The text of every skill that this package reads: one document per
    /// skill id, already split into its frontmatter and its body.
    ///
    /// `DotfolderStack` does each read, `FrontmatterDocumentStack` does each
    /// split, and `FrontmatterDecoder` does the decode of the frontmatter,
    /// which is the schema work of this package. Thus this registry opens no
    /// file of its own.
    ///
    /// The document stack sits over the plain stack, not over a stenciled
    /// one: the split runs on the raw text, because this registry renders the
    /// body and each `metadata.*` value later, with the arguments of the
    /// call.
    ///
    /// The read gives each document, also one that is off, with its
    /// `enablement`. It does not use `enabledItems(in:named:)`: that view has
    /// no entry for a skill that is off, so this registry could not tell such
    /// a skill from one whose file it cannot read. `validate` applies the
    /// same filter instead. Thus the catalog holds only the skills that are
    /// on, and every surface that reads the catalog shows only those; the
    /// skills that are off go to the `disabled` part of the generation.
    ///
    /// - Parameter layers: The layers of one catalog generation, lowest
    ///   precedence first.
    /// - Returns: The winning `SKILL.md` of each child directory of the
    ///   union of the layer roots. An id whose winning `SKILL.md` no layer
    ///   can read, or that is not UTF-8 text, has no entry.
    private static func skillDocuments(
        layers: [DotfolderStack.Layer]
    ) -> [String: Located<FrontmatterDocument<FrontmatterDecoder.MetadataOutcome>>] {
        FrontmatterDocumentStack(
            base: DotfolderStack(layers: layers),
            decode: { FrontmatterDecoder.decode(frontmatter: $0) }
        ).items(in: nil, named: SkillDiscovery.skillFileName)
    }

    /// Runs `discovered`'s already-split `SKILL.md` through `SkillValidator`,
    /// appending every diagnostic raised to `diagnostics`.
    ///
    /// Discovery lists a skill from the locations of its `SKILL.md`, and it
    /// reads no file. The document stack gives no entry for a copy it cannot
    /// read as UTF-8 text, thus `document` is `nil` exactly for such a skill,
    /// and that skill gets the `.skip` diagnostic below.
    ///
    /// A skill that is off is validated too, for `records()`, but it gets no
    /// diagnostic of the validation: no surface that the diagnostics explain
    /// shows it. A value of `enabled` that is not a bool also turns the skill
    /// off, and it gets one `.skip` diagnostic with the text that Extras
    /// gives.
    ///
    /// The `enabled` value of the facts file of a read-only skill replaces
    /// the `enabled` key of its `SKILL.md`. Then the key of the file has no
    /// effect, and a value of that key that is not a bool gives no
    /// diagnostic.
    ///
    /// - Parameters:
    ///   - discovered: The skill's discovery record.
    ///   - document: The winning `SKILL.md` of this id, or `nil` when the
    ///     stack could not read it.
    ///   - enabledFact: The `enabled` value of the facts file that the skill
    ///     obeys, or `nil` when the skill obeys its `SKILL.md`.
    ///   - marketplaces: Which marketplace each layer came from, so every
    ///     diagnostic names it.
    ///   - diagnostics: Accumulates every diagnostic raised.
    /// - Returns: The validated skill and whether it is on, or `nil` for
    ///   unparseable YAML (`SkillValidator`'s own `.skipped` outcome) or an
    ///   unreadable `SKILL.md`.
    private static func validate(
        discovered: DiscoveredSkill,
        document: FrontmatterDocument<FrontmatterDecoder.MetadataOutcome>?, enabledFact: Bool?,
        marketplaces: MarketplaceProvenanceIndex, diagnostics: inout [SkillDiagnostic]
    ) -> LoadedSkill? {
        guard let document else {
            diagnostics.append(
                Self.skipDiagnostic(
                    code: .failedRead, discovered: discovered, marketplaces: marketplaces,
                    message: Self.unreadableSkillFileMessage))
            return nil
        }
        if enabledFact == nil, case .invalid(let message) = document.enablement {
            diagnostics.append(
                Self.skipDiagnostic(
                    code: .invalidEnabled, discovered: discovered, marketplaces: marketplaces, message: message))
        }
        let isEnabled = enabledFact ?? document.isEnabled
        let result = SkillValidator.validate(
            discovered: discovered,
            outcome: FrontmatterDecoder.Outcome(metadata: document.metadata, body: document.content),
            marketplaces: marketplaces)
        if isEnabled {
            diagnostics.append(contentsOf: result.diagnostics)
        }
        return result.skill.map { validated in LoadedSkill(validated: validated, isEnabled: isEnabled) }
    }

    /// The text of the `.skip` diagnostic for a discovered skill whose
    /// winning `SKILL.md` the stack cannot read.
    private static let unreadableSkillFileMessage = "SKILL.md could not be read"

    /// A `.skip` diagnostic for a discovered skill that does not load.
    ///
    /// - Parameters:
    ///   - code: The code of the diagnostic.
    ///   - discovered: The skill's discovery record, for the id and the
    ///     provenance.
    ///   - marketplaces: Which marketplace each layer came from, so the
    ///     provenance names it.
    ///   - message: The text of the diagnostic.
    /// - Returns: The diagnostic.
    private static func skipDiagnostic(
        code: SkillDiagnostic.Code, discovered: DiscoveredSkill, marketplaces: MarketplaceProvenanceIndex,
        message: String
    ) -> SkillDiagnostic {
        diagnostic(code: code, severity: .skip, discovered: discovered, marketplaces: marketplaces, message: message)
    }

    /// A diagnostic of a discovered skill, with the provenance of its winning
    /// layer: the one builder of ``skipDiagnostic(code:discovered:marketplaces:message:)``
    /// and ``advisoryDiagnostic(_:_:discovered:marketplaces:)``.
    ///
    /// - Parameters:
    ///   - code: The code of the diagnostic.
    ///   - severity: The severity of the diagnostic.
    ///   - discovered: The skill's discovery record, for the id and the
    ///     provenance.
    ///   - marketplaces: Which marketplace each layer came from, so the
    ///     provenance names it.
    ///   - message: The text of the diagnostic.
    /// - Returns: The diagnostic.
    private static func diagnostic(
        code: SkillDiagnostic.Code, severity: SkillDiagnostic.Severity, discovered: DiscoveredSkill,
        marketplaces: MarketplaceProvenanceIndex, message: String
    ) -> SkillDiagnostic {
        SkillDiagnostic(
            code: code, severity: severity, skillID: discovered.id,
            provenance: SkillDiagnostic.Provenance(
                discovered: discovered, marketplace: marketplaces.provenance(atLayerIndex: discovered.rootIndex)),
            message: message)
    }

    // MARK: - Rendering helpers

    /// Builds a `RenderRequest` for `text` rendered under `entry`.
    ///
    /// Threads `entry.skillDirectory`/`entry.winningLayer`,
    /// `entry.contributingDirectories` and this registry's own `policy` --
    /// the fields every render call site shares -- so a call site only ever
    /// supplies what actually varies for it (`text`, and, where relevant,
    /// `arguments`/`argumentNames`).
    ///
    /// The body render of `call(id:arguments:)` and the render of each
    /// `description`/`metadata.*` value both get the contributing
    /// directories. Thus an `{% include %}` of a file of the skill gives the
    /// same text in each templated value of the skill, with the same name
    /// rules and the same scope rule. The metadata render reads that file
    /// through the Extras stack and runs no shell command, thus it keeps the
    /// rule that a reload never starts a process.
    ///
    /// - Parameters:
    ///   - text: The text to render.
    ///   - entry: The catalog entry supplying `skillDirectory`/`winningLayer`.
    ///   - arguments: The arguments supplied at call time, in order.
    ///     Defaults to empty -- a `description`/`metadata.*` render carries
    ///     no per-call arguments.
    ///   - argumentNames: The skill's `arguments:` frontmatter names, in
    ///     declared order. Defaults to empty -- a `description`/`metadata.*`
    ///     render has no `$name` substitution target.
    /// - Returns: The assembled `RenderRequest`.
    private func renderRequest(
        text: String, entry: CatalogEntry, arguments: [String] = [], argumentNames: [String] = []
    ) -> RenderRequest {
        RenderRequest(
            text: text, arguments: arguments, argumentNames: argumentNames, skillDirectory: entry.skillDirectory,
            winningLayer: entry.winningLayer, contributingDirectories: entry.contributingDirectories,
            policy: policy)
    }

    /// Renders `text` (a `description`/`metadata.*` value) through passes 1
    /// and 3, falling back to `text` unchanged if rendering fails.
    ///
    /// `metadata()`/`commandListing()` are not declared `throws` -- unlike
    /// `call(id:arguments:)`, they build ambient listing/search data rather
    /// than answer one specific, actionable call -- so a render failure
    /// here is absorbed rather than propagated, matching this package's
    /// lenient, never-fatal-in-isolation posture elsewhere (`SkillValidator`,
    /// `FrontmatterDecoder`). The failure is a `FAILED_RENDER` finding of
    /// `diagnostics`.
    ///
    /// - Parameters:
    ///   - text: The `description`/`metadata.*` source text to render.
    ///   - entry: The catalog entry `text` belongs to, supplying the render
    ///     request's directory and winning layer.
    /// - Returns: The rendered text, or `text` unchanged on render failure.
    private func renderedMetadataText(text: String, entry: CatalogEntry) -> String {
        let request = renderRequest(text: text, entry: entry)
        return (try? pipeline.renderMetadata(request)) ?? text
    }

    /// Renders every entry in `entry.frontmatter.metadata` via
    /// `renderedMetadataValue(value:entry:)`, so a string scalar nested at
    /// any depth (e.g. an element of a `metadata.tags:` list) renders too,
    /// not just a top-level scalar.
    ///
    /// - Parameter entry: The catalog entry whose `metadata.*` entries to
    ///   render.
    /// - Returns: `entry.frontmatter.metadata` with every string scalar,
    ///   at any depth, rendered.
    private func renderedMetadataFields(entry: CatalogEntry) -> [String: FrontmatterValue] {
        entry.frontmatter.metadata.mapValues { renderedMetadataValue(value: $0, entry: entry) }
    }

    /// Renders one `FrontmatterValue`: a `.string` renders through
    /// `renderedMetadataText(text:entry:)`; `.array`/`.dictionary` recurse
    /// into every element/value; every other shape (bool, number, null)
    /// passes through unchanged, since only a string scalar is meaningful
    /// Stencil/`$`-substitution input.
    ///
    /// - Parameters:
    ///   - value: The value to render.
    ///   - entry: The catalog entry `value` belongs to.
    /// - Returns: `value` with every nested string scalar rendered.
    private func renderedMetadataValue(value: FrontmatterValue, entry: CatalogEntry) -> FrontmatterValue {
        switch value {
        case .string(let raw):
            return .string(renderedMetadataText(text: raw, entry: entry))
        case .array(let items):
            return .array(items.map { renderedMetadataValue(value: $0, entry: entry) })
        case .dictionary(let mapping):
            return .dictionary(mapping.mapValues { renderedMetadataValue(value: $0, entry: entry) })
        case .int, .double, .bool, .null:
            return value
        }
    }

    // MARK: - The findings of the render

    /// Gives each finding of a generation, sorted by the id of the skill. The
    /// findings of one skill keep their order, with the render last.
    ///
    /// - Parameter generation: The catalog generation.
    /// - Returns: The findings of the build and of the render.
    private func diagnostics(of generation: CatalogGeneration) -> [SkillDiagnostic] {
        let findings = generation.diagnostics + generation.catalog.values.flatMap(renderDiagnostics(of:))
        return findings.enumerated()
            .sorted { ($0.element.skillID, $0.offset) < ($1.element.skillID, $1.offset) }
            .map(\.element)
    }

    /// Checks each template of a skill, and gives one finding for each text
    /// that does not render. It starts no process.
    ///
    /// The description, the metadata and a preloaded body render, and their
    /// raw text is the fallback. A body that is not preloaded renders only in
    /// `call(id:arguments:)`, which throws, thus only its syntax is checked,
    /// and its finding is an error.
    ///
    /// - Parameter entry: The skill.
    /// - Returns: The findings, in the order description, metadata, body.
    private func renderDiagnostics(of entry: CatalogEntry) -> [SkillDiagnostic] {
        let findings = Self.templatedTexts(of: entry.frontmatter).map { field, text in
            renderDiagnostic(of: entry, problem: "The \(field) template can’t be rendered, so its raw text is used.") {
                _ = try pipeline.renderMetadata(renderRequest(text: text, entry: entry))
            }
        }
        return (findings + [bodyDiagnostic(of: entry)]).compactMap(\.self)
    }

    /// Gives the finding of the body of a skill.
    ///
    /// - Parameter entry: The skill.
    /// - Returns: The finding, or `nil` when the check finds no problem.
    private func bodyDiagnostic(of entry: CatalogEntry) -> SkillDiagnostic? {
        let request = bodyRequest(for: entry)
        guard entry.isPreloaded else {
            return renderDiagnostic(
                of: entry, severity: .skip, problem: "The body template can’t be rendered, so the skill won’t work when it’s used."
            ) { try pipeline.checkBodySyntax(request) }
        }
        return renderDiagnostic(
            of: entry,
            problem: "The body template can’t be rendered. Its raw text is preloaded, and the skill won’t work when "
                + "it’s used."
        ) { try pipeline.checkBody(request) }
    }

    /// Gives the finding of one check.
    ///
    /// - Parameters:
    ///   - entry: The skill.
    ///   - severity: The severity of the finding. The default is a warning.
    ///   - problem: The start of the message: the text that does not render,
    ///     and what a reader gets. The cause follows.
    ///   - check: The check of the text.
    /// - Returns: The finding, or `nil` when the check does not throw.
    private func renderDiagnostic(
        of entry: CatalogEntry, severity: SkillDiagnostic.Severity = .warning, problem: String,
        check: () throws -> Void
    ) -> SkillDiagnostic? {
        do {
            try check()
            return nil
        } catch {
            return SkillDiagnostic(
                code: .failedRender, severity: severity, skillID: entry.id, provenance: entry.provenance,
                message: "\(problem) \(error)")
        }
    }

    /// Checks the template syntax of a skill that a write would make, with no
    /// render, no partial and no process.
    ///
    /// - Parameters:
    ///   - skill: The skill.
    ///   - folder: The folder of the skill.
    ///   - layer: The layer of the write, which gives the partial scope.
    /// - Returns: One text for each wrong template: the name of the template,
    ///   and the cause.
    func templateProblems(of skill: ValidatedSkill, in folder: URL, layer: DotfolderStack.Layer) -> [String] {
        func request(_ text: String, argumentNames: [String] = []) -> RenderRequest {
            RenderRequest(
                text: text, argumentNames: argumentNames, skillDirectory: folder, winningLayer: layer, policy: policy)
        }
        func problem(of field: String, check: () throws -> Void) -> String? {
            do {
                try check()
                return nil
            } catch {
                return "`\(field)` does not render: \(error)"
            }
        }
        let problems = Self.templatedTexts(of: skill.frontmatter).map { field, text in
            problem(of: field) { try pipeline.checkMetadataSyntax(request(text)) }
        }
        let body = problem(of: "body") {
            try pipeline.checkBodySyntax(request(skill.body, argumentNames: skill.frontmatter.arguments))
        }
        return (problems + [body]).compactMap(\.self)
    }

    /// Gives each text of a frontmatter that is a template, with its name.
    ///
    /// - Parameter frontmatter: The frontmatter.
    /// - Returns: The description, and each text of the `metadata` map.
    private static func templatedTexts(of frontmatter: SkillFrontmatter) -> [(field: String, text: String)] {
        let description = frontmatter.description.map { [(field: "description", text: $0)] } ?? []
        return description + texts(in: .dictionary(frontmatter.metadata), field: "metadata")
    }

    /// Gives each text of a frontmatter value, at each depth, with its name.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - field: The name of the value.
    /// - Returns: The texts. The keys of a map are in order. An element of a
    ///   list has the name of the list.
    private static func texts(in value: FrontmatterValue, field: String) -> [(field: String, text: String)] {
        switch value {
        case .string(let text):
            [(field, text)]
        case .array(let items):
            items.flatMap { texts(in: $0, field: field) }
        case .dictionary(let map):
            map.sorted { $0.key < $1.key }.flatMap { texts(in: $0.value, field: "\(field).\($0.key)") }
        case .int, .double, .bool, .null:
            []
        }
    }

    /// Infers `entry`'s structured parameters.
    ///
    /// - Parameter entry: The catalog entry to infer parameters for.
    /// - Returns: One `SkillParameter` per inferred parameter, in position
    ///   order.
    private func parameters(entry: CatalogEntry) -> [SkillParameter] {
        ParameterInference.infer(frontmatter: entry.frontmatter, body: entry.body).parameters
    }

    /// Summarizes one parameter as a display placeholder: its own
    /// `argument-hint:` token text when it has one, otherwise the
    /// synthesized `[name]`.
    ///
    /// A skill demands no argument, thus the synthesized form is always the
    /// bracketed one. A hint token is shown as written.
    ///
    /// - Parameter parameter: The parameter to summarize.
    /// - Returns: The placeholder summary text.
    internal static func parameterSummary(parameter: SkillParameter) -> String {
        parameter.placeholder ?? "[\(parameter.name)]"
    }

    // MARK: - metadata()

    /// Every catalog entry's rendered metadata, regardless of surface.
    ///
    /// Includes model-hidden entries (e.g. `disable-model-invocation:
    /// true`) alongside model-visible ones -- a caller filters on
    /// `SkillMetadata.isModelVisible` itself, rather than this method pre-filtering. `description` and
    /// every string scalar inside `metadata.*` (at any depth) are rendered
    /// through render passes 1 and 3 only, via `RenderPipeline.renderMetadata`
    /// -- never pass 2.
    ///
    /// - Returns: One `SkillMetadata` per catalog entry, sorted by id.
    public func metadata() -> [SkillMetadata] {
        sortedCatalogEntries().map { metadataRow(for: $0, isEnabled: true) }
    }

    /// The items of the search: the rows of `metadata()`, and one row for
    /// each skill that its `enabled` key turns off, sorted by id.
    ///
    /// The `skills` endpoint shows a skill that is off, and the tool does
    /// not. The two use one index, thus the index has each skill, and the
    /// caller of a search tells which ones it can see.
    ///
    /// - Returns: One row for each skill. A skill that is off is never
    ///   visible to the model.
    internal func searchItems() -> [SkillMetadata] {
        catalogBox.snapshot.rows(metadataRow(for:isEnabled:))
    }

    /// Builds one `metadata()` row for `entry`.
    ///
    /// - Parameters:
    ///   - entry: The catalog entry to build a row for.
    ///   - isEnabled: Whether the skill is on.
    /// - Returns: The row.
    private func metadataRow(for entry: CatalogEntry, isEnabled: Bool) -> SkillMetadata {
        let description = renderedDescription(entry: entry)
        var row = SkillMetadata(
            id: entry.id,
            description: description,
            metadata: renderedMetadataFields(entry: entry),
            parameters: parameterSummaries(entry: entry),
            isModelVisible: isEnabled && entry.isModelVisible,
            source: entry.marketplace?.displayText)
        row.searchMetadata = SearchMetadata(
            ofSkill: entry.id, description: description, frontmatter: entry.frontmatter.values,
            tags: entry.tags, dates: entry.fileDates, layer: entry.winningLayer.source, isEnabled: isEnabled,
            marketplaceID: entry.marketplace?.id)
        row.body = entry.body
        return row
    }

    /// The `description:` of `entry`, rendered through render passes 1 and 3
    /// only, or an empty string when the frontmatter carries none.
    ///
    /// - Parameter entry: The catalog entry whose description to render.
    /// - Returns: The rendered description.
    private func renderedDescription(entry: CatalogEntry) -> String {
        renderedMetadataText(text: entry.frontmatter.description ?? "", entry: entry)
    }

    /// The placeholder summary of each parameter of `entry`, in position
    /// order.
    ///
    /// - Parameter entry: The catalog entry whose parameters to summarize.
    /// - Returns: One summary per inferred parameter.
    private func parameterSummaries(entry: CatalogEntry) -> [String] {
        parameters(entry: entry).map(Self.parameterSummary)
    }

    // MARK: - records()

    /// Every skill that loads, the ones that their `enabled` key turns off
    /// included, for a host view such as the `skills` GraphQL endpoint.
    ///
    /// Unlike `metadata()`, this reads the skills that are off too, each
    /// with `isEnabled == false`. A skill that the validator hides, or whose
    /// `SKILL.md` cannot be read or parsed, has no record. Each description
    /// is rendered the same render pass 1+3 way `metadata()` renders its own,
    /// and all records come from one catalog generation.
    ///
    /// - Returns: One `SkillRecord` per skill, sorted by id.
    public func records() -> [SkillRecord] {
        catalogBox.snapshot.rows(record(for:isEnabled:))
    }

    /// The content of every skill that loads, keyed by id: the record of
    /// `records()`, the skills that are off included, with the frontmatter
    /// and the body of its `SKILL.md`, and its diagnostics.
    ///
    /// All values come from one catalog generation. The `changes`
    /// subscription of the `skills` endpoint compares two of these snapshots.
    ///
    /// - Returns: One `SkillContent` per skill, keyed by its id.
    internal func skillContents() -> [String: SkillContent] {
        let generation = catalogBox.snapshot
        let byID = Dictionary(grouping: generation.diagnostics, by: \.skillID)
            .mapValues { found in found.map(\.catalogDiagnostic) }
        let contents = generation.rows { entry, isEnabled in
            content(of: entry, isEnabled: isEnabled, loadDiagnostics: byID[entry.id] ?? [])
        }
        return Dictionary(uniqueKeysWithValues: contents.map { content in (content.record.id, content) })
    }

    /// Builds one `skillContents()` value for `entry`.
    ///
    /// - Parameters:
    ///   - entry: The catalog entry to build a value for.
    ///   - isEnabled: Whether the skill is on.
    ///   - loadDiagnostics: The findings of the load of the skill in the
    ///     generation of `entry`.
    /// - Returns: The value. Its findings of the templates are made when a
    ///   caller reads them, and only for a skill that is on, as
    ///   `diagnostics(of:)` makes them.
    private func content(
        of entry: CatalogEntry, isEnabled: Bool, loadDiagnostics: [CatalogDiagnostic]
    ) -> SkillContent {
        SkillContent(
            record: record(for: entry, isEnabled: isEnabled), frontmatter: entry.frontmatter, body: entry.body,
            path: SkillDiscovery.skillFileURL(in: entry.skillDirectory).path,
            layerRoot: entry.winningLayer.root.path, loadDiagnostics: loadDiagnostics,
            templateDiagnostics: { [self] in
                isEnabled ? renderDiagnostics(of: entry).map(\.catalogDiagnostic) : []
            })
    }

    /// Builds one `records()` row for `entry`.
    ///
    /// - Parameters:
    ///   - entry: The catalog entry to build a row for.
    ///   - isEnabled: Whether the skill is on.
    /// - Returns: The row.
    private func record(for entry: CatalogEntry, isEnabled: Bool) -> SkillRecord {
        SkillRecord(
            id: entry.id, description: renderedDescription(entry: entry), parameters: parameterSummaries(entry: entry),
            layer: entry.winningLayer.source, marketplace: entry.marketplace?.displayText,
            marketplaceID: entry.marketplace?.id, isEnabled: isEnabled, tags: entry.tags)
    }

    // MARK: - commandListing()

    /// The user `/` menu's rows: every catalog entry eligible for the user
    /// surface.
    ///
    /// Includes a model-hidden-but-user-invocable entry (e.g. `deploy`,
    /// `disable-model-invocation: true`); excludes a `user-invocable:
    /// false` entry (e.g. `lint`) entirely. Each row's `description` is
    /// rendered the same render pass 1+3 way `metadata()` renders its own,
    /// and has its full length. The client that draws the menu knows its
    /// width, thus it cuts the text when it must.
    ///
    /// - Returns: One `SkillListing` per user-invocable catalog entry,
    ///   sorted by id.
    public func commandListing() -> [SkillListing] {
        sortedCatalogEntries(where: \.isUserInvocable)
            .map(listing(for:))
    }

    /// Builds one `commandListing()` row for `entry`, with its description
    /// rendered.
    ///
    /// - Parameter entry: The catalog entry to build a row for.
    /// - Returns: The row, `description` rendered when present, and `source` naming the marketplace the skill came from.
    private func listing(for entry: CatalogEntry) -> SkillListing {
        var listing = SkillListing(id: entry.id, frontmatter: entry.frontmatter, body: entry.body)
        listing.source = entry.marketplace?.displayText
        if let description = entry.frontmatter.description {
            listing.description = renderedMetadataText(text: description, entry: entry)
        }
        return listing
    }

    // MARK: - preloadedBodies()

    /// The rendered bodies of every `preload: true` catalog entry, joined
    /// for injection into a root session's `Instructions` at startup.
    ///
    /// Each body renders through all three render passes (`RenderPipeline.renderBody`),
    /// so a `` !`command` `` in a preloaded skill's body re-executes on
    /// every call to this method, exactly as it would on a `use skill`
    /// dispatch -- "dynamic at render, static in transcript"
    /// applies here too, not just to `call(id:arguments:)`.
    ///
    /// - Returns: Every preloaded entry's rendered body, sorted by id and
    ///   joined by a blank line; empty when no entry has `preload: true`.
    public func preloadedBodies() async -> String {
        var bodies: [String] = []
        for entry in sortedCatalogEntries(where: \.isPreloaded) {
            bodies.append(await renderedBody(for: entry))
        }
        return bodies.joined(separator: "\n\n")
    }

    /// Renders `entry`'s body through all three render passes, falling back to
    /// the unrendered body if rendering fails -- the same lenient posture
    /// `renderedMetadataText(text:entry:)` uses, since `preloadedBodies()`
    /// is not declared `throws` either.
    ///
    /// A template that does not render is also a `FAILED_RENDER` finding of
    /// `diagnostics`. A command that does not start shows only here, thus this
    /// method writes a warning with the type of the error.
    ///
    /// - Parameter entry: The catalog entry whose body to render.
    /// - Returns: The rendered body, or the unrendered body on render
    ///   failure.
    private func renderedBody(for entry: CatalogEntry) async -> String {
        do {
            return try await pipeline.renderBody(bodyRequest(for: entry))
        } catch {
            telemetry.logger(label: SkillsTracing.LoggerLabel.registry).warning(
                "A preloaded body does not render, and its raw text is used.",
                metadata: [SkillsTracing.MetadataKey.errorType: "\(String(reflecting: type(of: error)))"])
            return entry.body
        }
    }

    /// The render request of a body.
    ///
    /// - Parameters:
    ///   - entry: The skill.
    ///   - arguments: The arguments of a call. The preload and the check of the
    ///     body have none, which is the default.
    /// - Returns: The request.
    private func bodyRequest(for entry: CatalogEntry, arguments: [String] = []) -> RenderRequest {
        renderRequest(
            text: entry.body, entry: entry, arguments: arguments, argumentNames: entry.frontmatter.arguments)
    }

    // MARK: - call(id:arguments:)

    /// Dereferences the catalog by `id` and renders that skill's body
    /// through all three render passes with `arguments`.
    ///
    /// The call runs in one ``SkillsTracing/SpanName/skillLoad`` span that
    /// holds the skill id, and never the arguments or the rendered body. The
    /// shell pass can wait for a long time, thus the span also writes one
    /// "enter" record when the call starts (`TracedCall`). A thrown error gives
    /// the span the error status and the type name of the error, and never
    /// its description.
    ///
    /// - Parameters:
    ///   - id: The skill id to call -- the directory name.
    ///   - arguments: The arguments to substitute into the rendered body. Defaults to
    ///     empty.
    ///   - templateContext: The template values of this one call, for
    ///     example of one agent run. They replace the template values of the
    ///     registry for this render, partials too (see
    ///     `with(templateContext:)`). Defaults to `nil`, which keeps the
    ///     template values of the registry.
    /// - Returns: The fully rendered body.
    /// - Throws: `UnknownSkillError` when `id` is not in the catalog --
    ///   unknown outright, or fully hidden from every surface. Otherwise,
    ///   any error a render pass raises.
    public func call(
        id: String, arguments: [String] = [], templateContext: [String: TemplateValue]? = nil
    ) async throws -> String {
        let renderer = templateContext.map { with(templateContext: $0) } ?? self
        return try await TracedCall.run(
            SkillsTracing.SpanName.skillLoad, tracer: telemetry.tracer,
            logger: telemetry.logger(label: SkillsTracing.LoggerLabel.registry),
            attributes: { $0[SkillsTracing.AttributeKey.skillID] = id }
        ) { _ in
            try await renderer.renderedCall(id: id, arguments: arguments)
        }
    }

    /// Gives this registry with other template values: a view that renders
    /// with `templateContext` in place of the template values of this
    /// registry.
    ///
    /// The view shares the catalog, the rebuild, the watcher and `onReload`
    /// of this registry, thus it is cheap to make one view for each agent
    /// run. Only pass 3 changes: each body, each partial and each metadata
    /// text that the view renders interpolates `templateContext` above the
    /// environment and below the named arguments of the skill. The
    /// fingerprint that decides an `onReload` value stays on the values of
    /// this registry.
    ///
    /// - Parameter templateContext: The template values of the view. They
    ///   replace the template values of this registry; they do not merge.
    /// - Returns: A registry view that renders with `templateContext`.
    public func with(templateContext: [String: TemplateValue]) -> SkillsRegistry {
        var renderPipeline = pipeline
        // `init(source:...)` is the only place that makes `pipeline`, and
        // it always gives a `StencilPass` as pass 3, thus this cast always
        // succeeds for a registry of a public initializer.
        if var stencil = renderPipeline.stencil as? StencilPass {
            stencil.templateContext = templateContext
            renderPipeline.stencil = stencil
        } else {
            // A broken shape keeps the registry values, and says so.
            let message = "SkillsRegistry.with(templateContext:): pass 3 is not a StencilPass"
            telemetry.logger(label: SkillsTracing.LoggerLabel.registry).error("\(message)")
            assertionFailure(message)
        }
        return SkillsRegistry(base: self, pipeline: renderPipeline)
    }

    /// Renders the body of the skill `id` with `arguments`: the work of
    /// `call(id:arguments:)` in its span.
    ///
    /// - Parameters:
    ///   - id: The skill id to call.
    ///   - arguments: The arguments to substitute into the rendered body.
    /// - Returns: The fully rendered body.
    /// - Throws: The same errors as `call(id:arguments:)`.
    private func renderedCall(id: String, arguments: [String]) async throws -> String {
        // Read `catalogBox.snapshot` exactly once and reuse it for both the
        // lookup and `validIDs`, so a reload racing between two separate
        // reads can never make them internally inconsistent (an `id`
        // reported unknown that `validIDs` also lists as valid, or vice
        // versa).
        let snapshot = catalogBox.snapshot
        guard let entry = snapshot.catalog[id] else {
            throw UnknownSkillError(id: id, validIDs: snapshot.catalog.keys.sorted())
        }
        return try await pipeline.renderBody(bodyRequest(for: entry, arguments: arguments))
    }

    /// The absolute directory `id`'s current catalog entry lives in --
    /// where the resource operations enumerate and read
    /// under.
    ///
    /// - Parameter id: The skill id to look up.
    /// - Returns: The skill's directory, or `nil` when `id` is not
    ///   currently in the catalog.
    internal func skillDirectory(id: String) -> URL? {
        catalogBox.snapshot.catalog[id]?.skillDirectory
    }

    /// Every layer directory of `id`'s current catalog entry, lowest
    /// precedence first, each with the layer that gives it.
    ///
    /// The unit of override is the file, so a resource operation reads
    /// these directories from the highest down and takes the first copy of
    /// a file it finds. `skillDirectory(id:)` names one of them -- the one
    /// that gives `SKILL.md`.
    ///
    /// The model surface reads only the skills that are on. The `skills`
    /// endpoint reads the files of each skill that it gives, and it gives the
    /// skills that are off too, thus it gives `includingOff: true`.
    ///
    /// - Parameters:
    ///   - id: The skill id to look up.
    ///   - includingOff: `true` to look up a skill that is off too.
    /// - Returns: The contributing directories, or an empty list when `id`
    ///   is not currently in the catalog.
    internal func contributingDirectories(id: String, includingOff: Bool = false) -> [ContributingDirectory] {
        let generation = catalogBox.snapshot
        let entry = generation.catalog[id] ?? (includingOff ? generation.disabled[id] : nil)
        return entry?.contributingDirectories ?? []
    }

    /// `id`'s current catalog entry's tokenized `allowed-tools:` frontmatter -- the `run script`
    /// operation's grant source.
    ///
    /// - Parameter id: The skill id to look up.
    /// - Returns: The skill's tokenized `allowed-tools:` grants, or `nil`
    ///   when `id` is not currently in the catalog.
    internal func allowedTools(id: String) -> [String]? {
        catalogBox.snapshot.catalog[id]?.frontmatter.allowedTools
    }

    /// A read-only view of this registry sharing its live `catalogBox`, but
    /// with reload disabled (`reloadCoordinator == nil`).
    ///
    /// A background task (e.g. `commandUpdates`'s bridging `Task`) that
    /// needs to recompute `metadata()`/`commandListing()` fresh on every
    /// reload tick must capture *this*, never `self`, inside its closure:
    /// `SkillsRegistry` is a value type, so capturing `self` there would
    /// capture a whole copy of it -- including a strong reference to this
    /// registry's own `reloadCoordinator` class instance, keeping its
    /// watcher (and the `AsyncStream` the task loops over) alive for as
    /// long as the task runs, defeating "the watcher's lifecycle is owned
    /// by the registry, stopped once every copy is deinitialized."
    /// `detachedReader` still reflects every live rebuild (it shares the
    /// same `catalogBox`), it simply never itself keeps the coordinator
    /// alive.
    internal var detachedReader: SkillsRegistry {
        SkillsRegistry(
            catalogBox: catalogBox, pipeline: pipeline, policy: policy, mode: mode, layers: layers,
            telemetry: telemetry,
            reloadBroadcaster: reloadBroadcaster)
    }

    // MARK: - Reload

    /// The atomically-swappable holder for one catalog generation and its
    /// diagnostics, shared by every copy of a `SkillsRegistry`.
    ///
    /// `@unchecked Sendable`: the stored generation is only ever read or
    /// replaced while holding `lock`, and `snapshot`/`replace(with:)` are
    /// its only access points -- no caller ever reaches the catalog, the
    /// skills that are off, or the diagnostics without going through the
    /// lock.
    private final class CatalogBox: @unchecked Sendable {
        private let lock = NSLock()
        private var generation: CatalogGeneration

        /// Creates a `CatalogBox` holding one initial catalog generation.
        ///
        /// - Parameter generation: The initial generation.
        init(_ generation: CatalogGeneration) {
            self.generation = generation
        }

        /// The current generation, read atomically so a caller can never
        /// observe a catalog paired with the diagnostics of the prior or
        /// next generation.
        var snapshot: CatalogGeneration {
            lock.withLock { generation }
        }

        /// Atomically replaces the whole generation with a freshly-rebuilt
        /// one.
        ///
        /// - Parameter generation: The rebuilt generation.
        func replace(with generation: CatalogGeneration) {
            lock.withLock {
                self.generation = generation
            }
        }
    }

    /// The SOURCES of one catalog generation: what a rebuild compares to know
    /// whether the catalog changed.
    ///
    /// It is made from the values of the generation, with no render and no
    /// check of a template, thus it costs no lex. It has each source of a
    /// skill: the id, the layer and the path, the frontmatter, the body,
    /// `enabled`, the tags and the marketplace; the findings of the load; the
    /// facts file and its findings; and the text of each `_partials/` file,
    /// because a render reads a partial. The dates of the files are not in
    /// it: a new date of a file with the same text is not a change of the
    /// catalog. A rendered value, for example a description with a template
    /// value, comes from these sources and the values of the registry, thus
    /// it changes only when a source changes.
    private struct CatalogFingerprint: Sendable, Equatable {
        /// The sources of one skill.
        struct Skill: Sendable, Equatable {
            /// The id of the skill.
            // periphery:ignore
            let id: String
            /// Whether the skill is on.
            // periphery:ignore
            let isEnabled: Bool
            /// The kind of the layer that gives the skill.
            // periphery:ignore
            let layer: DotfolderStack.Source
            /// The folder of the skill.
            // periphery:ignore
            let path: String
            /// The parsed frontmatter.
            // periphery:ignore
            let frontmatter: SkillFrontmatter
            /// The body, not rendered.
            // periphery:ignore
            let body: String
            /// The effective tags.
            // periphery:ignore
            let tags: [String]
            /// The id of the marketplace of the skill, or `nil`.
            // periphery:ignore
            let marketplaceID: String?
        }

        /// The sources of each skill, sorted by id.
        // periphery:ignore
        let skills: [Skill]

        /// The findings of the load.
        // periphery:ignore
        let diagnostics: [CatalogDiagnostic]

        /// The entries of the facts file. A change of an entry is a change of
        /// the catalog, also when no effective value of a skill changes.
        // periphery:ignore
        let facts: [String: ItemFacts]

        /// The findings of the facts file.
        // periphery:ignore
        let factsDiagnostics: [CatalogDiagnostic]

        /// The text of each `_partials/` file of the layers, by its path.
        // periphery:ignore
        let partials: [String: String]

        /// Reads the sources of `generation`.
        ///
        /// - Parameter generation: The catalog generation.
        init(of generation: CatalogGeneration) {
            skills = generation.rows { entry, isEnabled in
                Skill(
                    id: entry.id, isEnabled: isEnabled, layer: entry.winningLayer.source,
                    path: entry.skillDirectory.path, frontmatter: entry.frontmatter, body: entry.body, tags: entry.tags,
                    marketplaceID: entry.marketplace?.id)
            }
            diagnostics = generation.diagnostics.map(\.catalogDiagnostic)
            facts = generation.facts
            factsDiagnostics = generation.factsDiagnostics
            partials = generation.partials
        }
    }

    /// Runs each rebuild of one registry: loads the layers, swaps in the new
    /// catalog, and publishes the new metadata when the catalog changed.
    ///
    /// The work of a rebuild, the load of the layers and the fingerprint
    /// with its check of the templates, runs OUTSIDE the lock. The lock
    /// holds only a short step: the compare, the swap and the publication.
    /// A ticket that the rebuild takes before its load orders the steps: a
    /// rebuild whose ticket is older than the last swap does not swap, thus
    /// an older load never replaces a newer catalog. Two rebuilds of one
    /// write give one publication, since the second finds the catalog that
    /// the first published.
    ///
    /// The folder watch and the marketplace updates ask for a rebuild with
    /// ``requestRebuild()``. The rebuilds of those requests, of EACH registry
    /// of the process, run one at a time on ONE shared serial dispatch queue,
    /// not on a thread of the cooperative pool of Swift concurrency: the task
    /// of a request only waits, and the processor cost of the rebuilds is
    /// bounded for the process, not for each registry. A registry runs one
    /// rebuild and then goes to the end of the queue again, thus one busy
    /// registry does not stop the others. The requests that come while a
    /// rebuild of a registry runs give ONE more rebuild, not one each.
    ///
    /// The watcher closure and the marketplace task capture this object, not
    /// the `ReloadCoordinator`, thus neither keeps the coordinator alive.
    private final class CatalogRebuilder: Sendable {
        /// The fingerprint of the last publication and the ticket of the last
        /// swap.
        private struct Published {
            /// The fingerprint of the catalog of the last swap, or `nil` before
            /// the first rebuild. The first rebuild reads it from the catalog
            /// before its swap.
            var fingerprint: CatalogFingerprint?

            /// The ticket of the rebuild of the last swap.
            var swappedTicket = 0
        }

        /// The requests that wait for a rebuild of the queue.
        private struct Requests {
            /// `true` while the queue runs its rebuilds.
            var isRunning = false

            /// `true` when a request came after the start of the current
            /// rebuild of the queue.
            var isDirty = false

            /// The callers that wait for the next rebuild.
            var waiting: [CheckedContinuation<Void, Never>] = []

            /// The time of the first request that waits for the next
            /// rebuild, or `nil` when no request waits.
            var firstRequest: ContinuousClock.Instant?

            /// `true` after `close()`: a request runs no rebuild.
            var isClosed = false

            /// `true` while a queued rebuild of this registry runs.
            var isRebuilding = false

            /// The callers of `close()` that wait for the end of the rebuild
            /// that runs now.
            var closeWaiters: [CheckedContinuation<Void, Never>] = []
        }

        /// How to compute the layers of each rebuild.
        private let source: LayerSource

        /// The catalog holder to replace on every rebuild.
        private let catalogBox: CatalogBox

        /// A read-only registry view sharing `catalogBox`, used to read the
        /// fingerprint via the real rendering path.
        private let reader: SkillsRegistry

        /// Gives each publication to every `onReload` subscriber.
        private let broadcaster: EventBroadcaster<[SkillMetadata]>

        /// The tracer and the metrics factory of each rebuild.
        private let telemetry: SkillsTracing.Telemetry

        /// The fingerprint of the last publication and the ticket of the
        /// last swap: the one lock of a rebuild.
        private let published = Mutex(Published())

        /// The ticket of the last rebuild that started.
        private let lastTicket = Mutex(0)

        /// The requests that wait for a rebuild of the queue.
        private let requests = Mutex(Requests())

        /// The one serial queue of the queued rebuilds of each registry of
        /// the process.
        private static let sharedQueue = DispatchQueue(label: "FoundationModelsSkills.CatalogRebuilder", qos: .utility)

        /// The count of the queued rebuilds that run now, and the most that
        /// ran at one time: the seam of the test of the bound.
        static let queuedInFlight = Mutex((now: 0, most: 0))

        /// The measure of the shared queue of the process.
        static let queueMeasure = Mutex(SkillsRebuildQueueMeasure())

        /// The count of the `onReload` values that the rebuilds published.
        ///
        /// A rebuild counts before it publishes, and both come before it
        /// returns: the count is final when a `reload()` returns, when the
        /// watch signals that a batch was read, and when a subscriber gets
        /// the value.
        let publicationCount = Mutex(0)

        /// The count of the rebuilds: the seam of the test of the coalesced
        /// requests.
        let rebuildCount = LockedCounter()

        /// The count of the lexes of the templates while the lock was held:
        /// the seam of the test that the lock holds no check of a template.
        let lexesInsideLock = LockedCounter()

        /// A step that each rebuild of the queue runs before its load, or
        /// `nil`: the seam of the test of the coalesced requests, which holds
        /// the first rebuild while more requests come. `LockedAction` holds
        /// the closure: a closure held bare in a generic `Mutex` gets one
        /// more wrapper on each read (note 76 of the lanes).
        let beforeQueuedRebuild = Mutex<LockedAction<Void, Void>?>(nil)

        /// Creates a `CatalogRebuilder`. It reads no fingerprint yet.
        ///
        /// - Parameters:
        ///   - source: How to compute the layers of each rebuild.
        ///   - catalogBox: The catalog holder to replace on every rebuild.
        ///   - reader: A read-only registry view sharing `catalogBox`.
        ///   - broadcaster: The `onReload` broadcaster.
        ///   - telemetry: The tracer and the metrics factory of each
        ///     rebuild.
        init(
            source: LayerSource, catalogBox: CatalogBox, reader: SkillsRegistry,
            broadcaster: EventBroadcaster<[SkillMetadata]>, telemetry: SkillsTracing.Telemetry
        ) {
            self.source = source
            self.catalogBox = catalogBox
            self.reader = reader
            self.broadcaster = broadcaster
            self.telemetry = telemetry
        }

        /// The count of the requests that wait for a rebuild of the queue.
        var waitingRequestCount: Int {
            requests.withLock { $0.waiting.count }
        }

        /// Loads the layers and reads the fingerprint of the new catalog
        /// outside the lock; then, in one short locked step, swaps in the new
        /// catalog and publishes its metadata when it differs from the
        /// catalog of the last publication.
        ///
        /// It runs on the caller's thread.
        func rebuild() {
            let ticket = lastTicket.withLock { last in
                last += 1
                return last
            }
            rebuildCount.add()
            let previous = catalogBox.snapshot
            let generation = SkillsRegistry.loadCatalog(plan: source.plan(), telemetry: telemetry)
            let next = CatalogFingerprint(of: generation)
            let current = published.withLock { $0.fingerprint } ?? CatalogFingerprint(of: previous)
            // The rows of `onReload` render the descriptions: they are made
            // only for a changed catalog, and outside the lock.
            let rows = next == current ? nil : reader.viewing(generation).metadata()
            let lexesBefore = reader.syntaxLexCount
            let changed = published.withLock { state -> Bool in
                guard ticket > state.swappedTicket else { return false }
                state.swappedTicket = ticket
                let last = state.fingerprint ?? current
                catalogBox.replace(with: generation)
                state.fingerprint = next
                guard next != last, let rows else { return next != last }
                publish(rows)
                return false
            }
            lexesInsideLock.add(reader.syntaxLexCount - lexesBefore)
            if changed {
                // The catalog of the last publication changed after the
                // first read of it: a rare race of two rebuilds. Publish the
                // rows of this rebuild, made now.
                publishLate(reader.viewing(generation).metadata(), ticket: ticket)
            }
        }

        /// Publishes the rows of a rebuild that found a change only inside
        /// the lock, when no newer rebuild swapped since.
        ///
        /// - Parameters:
        ///   - rows: The rows to publish.
        ///   - ticket: The ticket of the rebuild.
        private func publishLate(_ rows: [SkillMetadata], ticket: Int) {
            published.withLock { state in
                guard ticket == state.swappedTicket else { return }
                publish(rows)
            }
        }

        /// Counts one publication, and then gives `rows` to each `onReload`
        /// subscriber. The caller holds the lock of the rebuild.
        ///
        /// The count goes up before the value goes out: a subscriber that
        /// reads the count when it gets the value sees it.
        ///
        /// - Parameter rows: The rows of the new catalog.
        private func publish(_ rows: [SkillMetadata]) {
            publicationCount.withLock { $0 += 1 }
            broadcaster.publish(rows)
        }

        /// Asks for a rebuild, and returns when a rebuild that started after
        /// the request is complete.
        ///
        /// The rebuild runs on the private serial queue. A request that comes
        /// while a rebuild runs waits for the next rebuild, and all the
        /// requests of that time share it.
        func requestRebuild() async {
            await withCheckedContinuation { continuation in
                let start = requests.withLock { state -> Bool? in
                    guard !state.isClosed else { return nil }
                    state.isDirty = true
                    state.firstRequest = state.firstRequest ?? Self.clock.now
                    state.waiting.append(continuation)
                    guard !state.isRunning else { return false }
                    state.isRunning = true
                    return true
                }
                switch start {
                case nil: continuation.resume()
                case true?: enqueue()
                case false?: break
                }
            }
        }

        /// The clock of the measure of the queue.
        private static let clock = ContinuousClock()

        /// Puts the next rebuild of this registry at the end of the shared
        /// queue, and counts it in the depth of the queue.
        private func enqueue() {
            Self.queueMeasure.withLock { measure in
                measure.depth += 1
                measure.mostDepth = max(measure.mostDepth, measure.depth)
            }
            Self.sharedQueue.async { self.runQueuedRebuild() }
        }

        /// Runs one rebuild for the requests that wait now, and then goes to
        /// the end of the shared queue again while more requests came.
        private func runQueuedRebuild() {
            let depth = Self.queueMeasure.withLock { measure in
                measure.depth -= 1
                return measure.depth
            }
            guard let (waiting, firstRequest) = nextRound() else { return }
            let start = Self.clock.now
            Self.queuedInFlight.withLock { count in
                count.now += 1
                count.most = max(count.most, count.now)
            }
            beforeQueuedRebuild.withLock { $0 }?(())
            rebuild()
            let closeWaiters = requests.withLock { state in
                state.isRebuilding = false
                defer { state.closeWaiters = [] }
                return state.closeWaiters
            }
            for continuation in closeWaiters {
                continuation.resume()
            }
            Self.queuedInFlight.withLock { $0.now -= 1 }
            let wait = firstRequest.map { $0.duration(to: start) } ?? .zero
            let duration = start.duration(to: Self.clock.now)
            Self.queueMeasure.withLock { measure in
                measure.rebuilds += 1
                measure.longestWait = max(measure.longestWait, wait)
                measure.longestRebuild = max(measure.longestRebuild, duration)
            }
            telemetry.logger(label: SkillsTracing.LoggerLabel.registry).debug(
                "A queued rebuild ran.",
                metadata: ["queueDepth": "\(depth)", "wait": "\(wait)", "rebuild": "\(duration)"])
            for continuation in waiting {
                continuation.resume()
            }
            enqueue()
        }

        /// Closes the rebuild queue of this registry, and returns when a
        /// queued rebuild that runs now is complete.
        ///
        /// The queued requests that did not start go on at once, and the
        /// queue runs no rebuild for them; a later request runs none either.
        /// `stopWatching()` calls it: no one reads a rebuild after the stop,
        /// thus the stop must not wait for the rebuilds of other registries
        /// on the shared queue. `rebuild()` (a `reload()`) still runs.
        func close() async {
            let (dropped, isRebuilding) = requests.withLock { state in
                state.isClosed = true
                state.isDirty = false
                state.firstRequest = nil
                defer { state.waiting = [] }
                return (state.waiting, state.isRebuilding)
            }
            for continuation in dropped {
                continuation.resume()
            }
            guard isRebuilding else { return }
            await withCheckedContinuation { continuation in
                let mustWait = requests.withLock { state in
                    if state.isRebuilding { state.closeWaiters.append(continuation) }
                    return state.isRebuilding
                }
                if !mustWait { continuation.resume() }
            }
        }

        /// Takes the requests of the next rebuild of the queue.
        ///
        /// - Returns: The callers that wait for the next rebuild, or `nil`
        ///   when no request came since the start of the last one; the queue
        ///   then stops.
        private func nextRound() -> ([CheckedContinuation<Void, Never>], ContinuousClock.Instant?)? {
            requests.withLock { state in
                guard state.isDirty else {
                    state.isRunning = false
                    return nil
                }
                state.isDirty = false
                state.isRebuilding = true
                defer {
                    state.waiting = []
                    state.firstRequest = nil
                }
                return (state.waiting, state.firstRequest)
            }
        }
    }

    /// Owns the rebuild of a registry, the folder watch of a watching
    /// registry, the task that follows the marketplace updates, and the end
    /// of `onReload`.
    ///
    /// A `final class` rather than a value type since its lifetime -- when
    /// the watch starts and, more importantly, when it stops -- is what
    /// `SkillsRegistry` needs to own; a struct has no `deinit` to hang that
    /// stop on.
    ///
    /// One watch of the stack of the watched layers gives the changes of all
    /// the layers. A task reads them in order, and each change gives one
    /// rebuild. The proof of a layer (`.live`) gives a change that reads the
    /// whole layer, thus a change between the first read of the catalog and
    /// the start of the watch is in the catalog when the watch is live.
    ///
    /// Every stored property is an immutable `let` of a type that is safe
    /// under concurrent use -- `CatalogRebuilder` and `EventBroadcaster` lock
    /// their own mutable state, `Mutex` locks `following`, `watch` and the
    /// tasks, and `Task` is `Sendable` -- which gives the class a plain
    /// `Sendable` conformance that the compiler checks.
    private final class ReloadCoordinator: Sendable {
        /// Runs each rebuild.
        private let rebuilder: CatalogRebuilder

        /// The watch service of the host, or `nil` for a registry that
        /// watches no folder.
        private let watchService: DotfolderWatchService?

        /// The layers to watch.
        private let watchedLayers: [DotfolderStack.Layer]

        /// The watch of the layers while the follow runs, or `nil`. The
        /// release of the watch stops it.
        private let watch = Mutex<DotfolderStackWatch?>(nil)

        /// The task that starts the watch and keeps it, or `nil` before
        /// `start()`.
        private let watchStart = Mutex<Task<Void, Never>?>(nil)

        /// The task that reads the changes of the watch, or `nil` before
        /// `start()`.
        private let watchTask = Mutex<Task<Void, Never>?>(nil)

        /// The `onReload` broadcaster, finished at deinit.
        private let broadcaster: EventBroadcaster<[SkillMetadata]>

        /// Gives one value after the rebuild of each change of the watch: the
        /// change that was read.
        ///
        /// A rebuild that finds the same catalog publishes no `onReload`
        /// value, thus a test reads this signal to know that a change was
        /// read, with no wait for a time.
        let batchesRead = EventBroadcaster<DotfolderChange>()

        /// The task that rebuilds on each marketplace update, or `nil` when
        /// no provider backs this registry.
        private let marketplaceUpdates: Task<Void, Never>?

        /// Creates a `ReloadCoordinator`, keeps (but does not yet start) its
        /// folder watch, and begins following the marketplace updates.
        ///
        /// The watch, the marketplace updates, and `reload()` all run
        /// `rebuilder.rebuild()`, thus each goes through exactly the same
        /// catalog swap and publication.
        ///
        /// - Parameters:
        ///   - rebuilder: Runs each rebuild.
        ///   - watchService: The watch service of the host, or `nil` for no
        ///     watch.
        ///   - watchedLayers: The layers to watch.
        ///   - marketplaceUpdates: One value for each marketplace update, or
        ///     `nil` when no provider backs this registry.
        ///   - broadcaster: The `onReload` broadcaster to finish at deinit.
        init(
            rebuilder: CatalogRebuilder, watchService: DotfolderWatchService?, watchedLayers: [DotfolderStack.Layer],
            marketplaceUpdates: AsyncStream<Void>?, broadcaster: EventBroadcaster<[SkillMetadata]>
        ) {
            self.rebuilder = rebuilder
            self.broadcaster = broadcaster
            self.watchService = watchService
            self.watchedLayers = watchedLayers
            following = Mutex(watchService != nil || marketplaceUpdates != nil)
            self.marketplaceUpdates = marketplaceUpdates.map { updates in
                Task {
                    for await _ in updates {
                        await rebuilder.requestRebuild()
                    }
                }
            }
        }

        /// Whether the watch or the marketplace task can still start a
        /// rebuild. `true` from `init` when there is a watch service or a
        /// task, and `false` for good after `stopWatching()`.
        private let following: Mutex<Bool>

        /// Whether the watch or the marketplace task can still start a
        /// rebuild.
        var isFollowingChanges: Bool {
            following.withLock { $0 }
        }

        /// The state of the watch of each watched layer, or an empty
        /// dictionary when no watch is kept.
        var watchStates: [DotfolderStack.Layer: DotfolderWatchState] {
            get async {
                await watch.withLock { $0 }?.states() ?? [:]
            }
        }

        /// Starts the watch of the layers, when there is a watch service, and
        /// when `stopWatching()` did not run.
        ///
        /// The watch starts in a task, because `watch(with:)` is async and
        /// the initializers of the registry are not: a build of a registry
        /// does not wait for its watch. ONE watch of the stack of the layers
        /// watches all the roots, thus the one watcher of the host starts the
        /// stream one time, not one time for each root. When the stream
        /// cannot start, the changes end at once, and the registry follows no
        /// change of its folders. The first read of the catalog came before;
        /// the proof of each layer reads again.
        ///
        /// The task that reads the changes holds the stream of the changes
        /// and not the watch, thus the release of the coordinator releases
        /// the watch, and the release stops it.
        func start() {
            guard let watchService, !watchedLayers.isEmpty else { return }
            following.withLock { isFollowing in
                guard isFollowing else { return }
                let stack = DotfolderStack(layers: watchedLayers)
                let starting = Task { [weak self] in
                    let started = await stack.watch(with: watchService)
                    guard self?.keep(started) == true else {
                        // A late watch: the follow stopped while the watch
                        // started. No one stops it later, thus this task
                        // stops it now.
                        await started.stop()
                        return
                    }
                }
                let reading = Task { [weak self, rebuilder, batchesRead] in
                    await starting.value
                    guard let changes = self?.watch.withLock({ $0?.changes }) else { return }
                    for await change in changes {
                        guard self?.isFollowingChanges == true else { break }
                        await rebuilder.requestRebuild()
                        batchesRead.publish(change)
                    }
                }
                watchStart.withLock { $0 = starting }
                watchTask.withLock { $0 = reading }
            }
        }

        /// Returns when the task that starts the watch is complete, or at
        /// once when no watch started.
        func awaitWatchStart() async {
            await watchStart.withLock { $0 }?.value
        }

        /// Keeps the watch while the follow runs.
        ///
        /// - Parameter started: The watch of the layers.
        /// - Returns: `true` when the watch is kept. `false` when the follow
        ///   already stopped: the caller then stops the watch, because
        ///   `stopWatching()` did not see it.
        private func keep(_ started: DotfolderStackWatch) -> Bool {
            following.withLock { isFollowing in
                if isFollowing { watch.withLock { $0 = started } }
                return isFollowing
            }
        }

        /// Stops the follow of the changes, and stops the kept watch.
        ///
        /// It closes the rebuild queue of the registry: a queued request goes
        /// on with no rebuild, and a later request runs none. It cancels the
        /// task of the changes and the task of the marketplace updates with
        /// no wait for them. It stops the kept watch, and that stop returns
        /// at once. It NEVER waits for a watch whose start is in progress: a
        /// start can wait behind the system, and a session close must not.
        /// Such a late watch is not kept, and its start task stops it
        /// (``keep(_:)``). Thus no `onReload` value of a change comes after
        /// the call returns. The call never waits for a folder event or for
        /// the rebuilds of other registries. Each step is safe to do again,
        /// thus a second call does nothing new.
        func stopWatching() async {
            following.withLock { $0 = false }
            let start = Self.clock.now
            await rebuilder.close()
            let close = start.duration(to: Self.clock.now)
            let stopped = watch.withLock { watch in
                defer { watch = nil }
                return watch
            }
            watchTask.withLock { $0 }?.cancel()
            marketplaceUpdates?.cancel()
            Self.stopMeasure.withLock { measure in
                measure.stops += 1
                measure.longestClose = max(measure.longestClose, close)
            }
            // The stop of a kept watch returns at once (the folder watcher of the host),
            // thus the call stops it. A late watch stops itself.
            guard let stopped else { return }
            let watchStop = Self.clock.now
            await stopped.stop()
            let duration = watchStop.duration(to: Self.clock.now)
            Self.stopMeasure.withLock { measure in
                measure.watchStops += 1
                measure.longestWatchStop = max(measure.longestWatchStop, duration)
            }
        }

        /// The clock of the measure of a stop.
        private static let clock = ContinuousClock()

        /// The measure of the stops of each registry of the process.
        static let stopMeasure = Mutex(SkillsStopMeasure())

        /// Runs one rebuild now, on the caller's thread.
        func reload() {
            rebuilder.rebuild()
        }

        /// The number of `onReload` values that the rebuilds published.
        var publicationCount: Int {
            rebuilder.publicationCount.withLock { $0 }
        }

        /// The rebuilder: the seams of the tests of the cost of a rebuild.
        var rebuilds: CatalogRebuilder {
            rebuilder
        }

        /// Releases the watch, which stops it, cancels the task of the
        /// changes and the marketplace-update task, and finishes every
        /// current and future subscriber, so no further
        /// rebuilds or publications happen once every copy of the owning
        /// registry has gone out of scope.
        deinit {
            watchTask.withLock { $0 }?.cancel()
            marketplaceUpdates?.cancel()
            broadcaster.finishAll()
            batchesRead.finishAll()
        }
    }
}
