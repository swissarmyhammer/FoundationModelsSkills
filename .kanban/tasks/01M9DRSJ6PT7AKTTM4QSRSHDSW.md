---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9dsfercf53gnw5xs0h0rx41
  text: |-
    Research (implement):
    - BLOCKER of resolution, found and worked around locally: SwiftPM refuses the graph with the root at `FoundationModelsExtras` branch `dotfolder-folderwatch`: "foundationmodelsextras is required using two different revision-based requirements (dotfolder-folderwatch and main)" — FoundationModelsMarketplaces main and FoundationModelsMetadataRegistry main require Extras `main`. After that, "folderwatch is required using two different revision-based requirements (3256d47… and main)": the Extras branch pins FolderWatch by revision, Marketplaces main requires FolderWatch `main`. The Rules lane (dotwatch-break) has the same manifest and the same problem.
    - Workaround, local only (nothing committed): with the manifest at `main`, `swift package edit FolderWatch --revision 3256d473…` then `swift package edit FoundationModelsExtras --revision 94a2e71…`, then the manifest at `dotfolder-folderwatch`: `swift package resolve` succeeds. The edits live in `.build/workspace-state.json` and `Packages/` (not staged). Thus the remote build (`/tmp/sah-build-remote`) cannot build this branch (it copies no workspace state); the builds run here with `/tmp/sah-build`.
    - At the merge window (Extras main has the dotfolder watch, Marketplaces main drops its FolderWatch dependency), the manifest goes back to `main` and the graph resolves with no edit.
    - Design: ReloadCoordinator watches ONE `DotfolderStack(layers: watchedLayers).watch(with: service)` (watched layers = each local layer + each watchable marketplace layer), reads `watch.changes`, one rebuild per change; `keep` of one watch, a late watch is stopped, `stopWatching()` stops the watch in its own task (no wait). Public API label `watchService:` as the Rules and Marketplaces lanes.
  timestamp: 2026-12-09T16:16:40.204638+00:00
- actor: claude-code
  id: 01m9dwer275497hk91sj63a5be
  text: |-
    ### implement — changed
    Report (branch lane/dotfolder-watch, not pushed, not merged):

    NEW PUBLIC API of SkillsRegistry (hosts ACPAgent and TestudoApp change `folderWatcher: FolderWatcher?` to `watchService: DotfolderWatchService?`):
    - `public init(roots: [URL], mode: ToolMode, policy: RenderPolicy = RenderPolicy(), watchService: DotfolderWatchService? = nil, templateContext: [String: TemplateValue] = [:])`
    - `public init(stack: DotfolderStack, mode: ToolMode, policy: RenderPolicy = RenderPolicy(), watchService: DotfolderWatchService? = nil, templateContext: [String: TemplateValue] = [:])`
    - `public init(layers: [DotfolderStack.Layer], mode: ToolMode, policy: RenderPolicy = RenderPolicy(), watchService: DotfolderWatchService? = nil, templateContext: [String: TemplateValue] = [:])`
    - `public init(marketplaces: some MarketplaceLayerProviding, stack: DotfolderStack, mode: ToolMode, policy: RenderPolicy = RenderPolicy(), watchService: DotfolderWatchService? = nil, templateContext: [String: TemplateValue] = [:])`
    - `public var watchStates: [DotfolderStack.Layer: DotfolderWatchState] { get async }` (was `[URL: FolderWatchState]`, sync)
    - Not changed: `stopWatching() async`, `reload()`, `static var stopMeasure: SkillsStopMeasure`, `static var rebuildQueueMeasure: SkillsRebuildQueueMeasure`.
    The host makes `DotfolderWatchService(folderWatcher: <its one FolderWatcher>)`; `DotfolderWatchService` reaches a host through the `@_exported import FoundationModelsExtras` of Skills.

    TESTS: none dropped, none merged. 1111 before, 1111 after. Changed:
    - `theWatchOfThreeRootsStartsTheStreamOneTime`: `streamStartCount == 1` and `newestStreamWatches(layerRoot:)` for each root (was `startedPaths`).
    - `aStopDoesNotWaitForALateWatchAndTheLateWatchIsStopped`: holds the first stream start (`GivenDotfolderEvents(holdingFirstStreamStart:)`), stops, releases, then `watchedFolderCount == 0`. Thus the internal seams `setBeforeKeepOfAWatch` and `lateWatchesStopped` are removed from SkillsRegistry.
    - `aMarketplaceRootThatIsNotWatchableIsNotInTheWatch`: `newestStreamWatches(layerRoot:)` (was `startedPaths` and `FolderWatcher.eventPath`).
    - `aRootThatIsRemovedAndMadeAgainIsWatchedAgain`: the removal is a change of the root itself (`sendChange(ofLayerRoot:relativePaths: [""])`); the support has no removal event.
    - `aRegistryWithNoWatcherHasNoWatchState` renamed `aRegistryWithNoWatchServiceHasNoWatchState` (async).
    - Helper map: `GivenWatch.watcher` -> `.service`; `makeLive(root, of:)` / `makeLive(rootCount:of:)` / `makeLive(root)` -> `makeLive(of: registry)` (awaits the new internal `registry.watchStarted()`, sends `sendProof` for each layer of `watchStates`, waits for one read per layer); `events.nextMarker()` -> `registry.watchStarted()`; `events.give(changeAt:)` -> `events.sendChange(ofLayerRoot:relativePaths:)`; `read(changeAt:of:)` -> `read(changeOf:relativePaths:of:)`; `give(creationOf:)` -> `sendCreation(ofLayerRoot:)`; `give(markerOf:)` -> `sendProof(ofLayerRoot:)`.
    - LoadingBoundaryTests: a new rule forbids the name `FolderWatch` under Sources/.

    CHOICES:
    1. SwiftPM cannot resolve the manifest as ordered: "foundationmodelsextras is required using two different revision-based requirements (dotfolder-folderwatch and main)" (Marketplaces main and MetadataRegistry main require Extras main), and then the same for FolderWatch (Extras pins a revision, Marketplaces main requires main). The manifest points at `dotfolder-folderwatch` as ordered, with a comment that it goes back to `main` at the merge window. I built and tested with local `swift package edit` of FoundationModelsExtras (90d46d2) and FolderWatch (a85c85a) in the root and in IntegrationTests (`Packages/` dirs, not staged). The remote build cannot use edit mode; all builds ran here with /tmp/sah-build. At the window (Extras main has the watch, Marketplaces main drops FolderWatch) the graph resolves with no edit.
    2. FolderWatch stays in the manifest for the `skills-demo` executable ONLY (the demo is a host and makes `DotfolderWatchService(folderWatcher: FolderWatcher())`), and in IntegrationTests for the live test (same reason). The requirement is `revision: a85c85aa9bee…`, the pin of Extras; it must follow the Extras pin. `FolderWatchTestSupport` and the FolderWatch product of the library/test targets are gone.
    3. The registry ignores `relativePaths` and `readsAll`: each change rebuilds the whole catalog, as each batch did before.
    4. Watched layers = local layers + watchable marketplace layers, as one `DotfolderStack(layers:)`; the reading task holds only `watch.changes`, the coordinator holds the watch, thus its release stops the watch.
    5. Label `watchService:`, the same as the Rules and Marketplaces lanes.
    6. IntegrationTests had stale ignored pins (MetadataRegistry d00b50a1) that did not compile; `swift package update FoundationModelsMetadataRegistry FoundationModelsMarketplaces` there.

    EVIDENCE: `/tmp/sah-build swift build --build-tests` exit 0 (one warning from the build system: "missing creator for mutated node: …mlx-swift_Cmlx.bundle", a dependency, also there before); `/tmp/sah-build swift test --skip-build`: "✔ Test run with 1111 tests in 100 suites passed after 8.351 seconds." on Extras 90d46d2 / FolderWatch a85c85a. IntegrationTests `swift build --build-tests`: Build complete (tests not run: the live model gate). skills-demo builds in the root build.
    COMMITS: 1ca5fea feat(registry)!: watch the layers through the dotfolder watch of Extras; 2b6c7dd docs: the dotfolder watch says that a layer root changed.
    NOTE: ARCHITECTURE.md needs no change (it holds only the no-compatibility rule).
  timestamp: 2026-12-09T17:08:42.695709+00:00
position_column: done
position_ordinal: fff480
title: 'Dotfolder watch break: drop FolderWatch, use the Extras DotfolderStackWatch'
---
Extras branch `dotfolder-folderwatch` (head 94a2e71): Skills drops FolderWatch and uses `stack.watch(with: service) async -> DotfolderStackWatch` (one `DotfolderWatchService` that the HOST makes and gives Skills); read `watch.changes` (`DotfolderChange { layer, relativePaths, readsAll }`), `watch.states()`, `watch.stop()`. Tests: `import DotfolderWatchTestSupport`, `GivenDotfolderEvents()`. Reference: Extras docs/SHARED-SURFACES.md on that branch.

Places on f78b46e: Package.swift:49, :133; Registry/SkillsRegistry.swift:3; Examples/skills-demo/SkillsDemoAssembly.swift:1; IntegrationTests/Package.swift:29, HotReloadLiveTests.swift:1; Tests MarketplaceLocalSourceTests, MarketplaceTestSupport, ReloadTestSupport, SkillsGraphChangesTests, SkillsRegistryWatchTests, SlashCommandProvidingTests.

Prepare on branch `lane/dotfolder-watch`; merge ONLY in the coordinator's window (after a level descriptor census). Keep the measures (stop, rebuild queue) and the one-stream start.