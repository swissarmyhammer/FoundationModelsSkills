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
position_column: doing
position_ordinal: '80'
title: 'Dotfolder watch break: drop FolderWatch, use the Extras DotfolderStackWatch'
---
Extras branch `dotfolder-folderwatch` (head 94a2e71): Skills drops FolderWatch and uses `stack.watch(with: service) async -> DotfolderStackWatch` (one `DotfolderWatchService` that the HOST makes and gives Skills); read `watch.changes` (`DotfolderChange { layer, relativePaths, readsAll }`), `watch.states()`, `watch.stop()`. Tests: `import DotfolderWatchTestSupport`, `GivenDotfolderEvents()`. Reference: Extras docs/SHARED-SURFACES.md on that branch.

Places on f78b46e: Package.swift:49, :133; Registry/SkillsRegistry.swift:3; Examples/skills-demo/SkillsDemoAssembly.swift:1; IntegrationTests/Package.swift:29, HotReloadLiveTests.swift:1; Tests MarketplaceLocalSourceTests, MarketplaceTestSupport, ReloadTestSupport, SkillsGraphChangesTests, SkillsRegistryWatchTests, SlashCommandProvidingTests.

Prepare on branch `lane/dotfolder-watch`; merge ONLY in the coordinator's window (after a level descriptor census). Keep the measures (stop, rebuild queue) and the one-stream start.