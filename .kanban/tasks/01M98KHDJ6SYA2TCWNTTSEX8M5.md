---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m98n3d9snvq4khe7y81yrz2g
  text: |-
    ### plan — from the coordinator (2026-12-07)
    - Extras gives no public watcher seams. The user decided that the folder watcher is its own package: `.package(url: "git@github.com:swissarmyhammer/FolderWatch.git", branch: "main")` (main c72aa20), products `FolderWatch` and `FolderWatchTestSupport` (`GivenFolderEvents`: the test gives the events, with no debounce and no clock).
    - Example: AgentViewKit 81676570, `StatusLineModel` and `StatusLineWatchTests` (the watch starts before the first read, each batch reads again, a watch state that a caller can see, a mutation that puts the old order back makes the test fail).
    - Work: `SkillsRegistry` takes a `FolderWatcher` (with a default); the watch starts BEFORE the first read of the catalog; the test of this card and `SkillsRegistryReloadTests.writingAFileDeepInsideASkillDirectoryGivesExactlyOneRebuild` drive `GivenFolderEvents`: one batch gives exactly one rebuild.
    - That reload test failed one time in a full run on 2026-12-07 (real debounce under load); it is not counted as passing until this card is done.
    - Tell the coordinator what FolderWatch lacks that `DotfolderWatcher` gives.
  timestamp: 2026-12-07T16:23:59.033244+00:00
- actor: claude-code
  id: 01m98qtwzcj6nd94r8rqehxjte
  text: |-
    ### implement — green on branch wip/folder-watch, NOT merged
    - evidence: scripts/watch-tests.sh: 1010 tests in 88 suites pass (FolderWatch c72aa20, Extras 4f2922f, registry f02427f).
    - done: design (B). `SkillsRegistry` watches with FolderWatch (`defaultFolderWatcher`, `defaultGroupingLatency` 200 ms from the old quiet period, an overload with `folderWatcher:` of each public init, `watchStates`). The init reads, then starts the watch; the first `.live` batch of each root reads again; each batch gives one rebuild. No `DotfolderWatcher` stays. Internal seam `watchBatchesRead`: one value after the rebuild of each batch.
    - tests: `SkillsRegistryWatchTests` (a skill written before the watch is live is in the catalog; each batch gives exactly one rebuild; no watcher gives no state), with `GivenFolderEvents`. The real-time test `writingAFileDeepInsideASkillDirectoryGivesExactlyOneRebuild` is removed. `aChangeUnderAMarketplaceRootThatIsNotWatchedDrawsNoReload` became `aMarketplaceRootThatIsNotWatchableIsNotInTheWatch` (the `.live` read reads every layer, thus the old real-time form was wrong under design B).
    - blocked: FolderWatch must watch a folder that does not exist yet (asked by the coordinator). Until then a missing layer root is not watched, which is a regression against `DotfolderWatcher`.
    - next: when the FolderWatch id comes, a test of a missing root, the review, the merge.
  timestamp: 2026-12-07T17:11:45.900294+00:00
position_column: todo
position_ordinal: '8380'
title: The registry starts the watch before it reads the catalog
---
## Context

Found by the Rules session in a read of 280ea22 (2026-12-07). `SkillsRegistry` init reads the catalog first (`SkillsRegistry.swift:574`, `CatalogBox(Self.loadCatalog(plan:…))`) and only later makes the `ReloadCoordinator` and calls `coordinator.start()` (`:603`), which calls `watcher?.start()` (`:1981`). A skill file that changes between the read and the start of the watch gives no event: the change is not seen until the next change in that folder, with no signal.

The model is FoundationModelsAgents: `AgentRegistry.build()` (`AgentRegistry.swift:313-324`) calls `reloads.watch(roots:…)` before `Generation.read(…)`: "Thus a change during the build gives one more reload."

## What

- Verify the defect.
- Start the watch first, then read (or read one more time directly after the watch starts).

## Tests

- Through the seams of `DotfolderWatcher` of Extras (`openWatchSource`, the debounce timer), with no time: a skill written between the read and the start of the watch is in the catalog.