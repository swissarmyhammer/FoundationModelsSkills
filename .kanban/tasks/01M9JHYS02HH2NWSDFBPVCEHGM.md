---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9k9v9st9wg4q7a5hday9236
  text: 'Second failure, 2026-12-11, remote full run on Extras c2d9f075 (FolderWatch 0a41fca1): `SkillsRegistryReloadTests.reloadRefreshesPreloadedBodiesAndDiagnostics`, 5 issues (reloadPublicationCount at lines 75, 85, 94, and the two body checks). The same shape: after `GivenWatch.read(changeOf:)` no rebuild was published. The 3 runs after it passed (1113 tests). So 2 failures in about 10 full runs, in 2 different tests; both read a change through `GivenWatch`. Not verified: the FolderWatch note qjczffr (a change can be lost near a stream replacement in 0a41fca1) may be the cause. Look at `GivenWatch.read` first.'
  timestamp: 2026-12-11T19:38:57.722777+00:00
- actor: claude-code
  id: 01m9kkeyx6jrxqysee622xfhqd
  text: |-
    Cause found (reproduced: 8 of 720 and 3 of 720 runs of the test failed under 24 parallel runners, with the DBG print of each change read by the registry).

    The registry reads 4 changes before the test change, not 3: one layer gives 2 batches for its one proof. `GivenWatch.makeLive` waits for exactly `layers.count` batches, so it returns after the 2 batches of one layer, and the proof batch of the other layer arrives after it. `GivenWatch.read(changeOf:)` then takes that proof batch as the batch of its own change: its rebuild started before the edit was read, so the count is 0 and the body is the old one. Same shape in SkillsRegistryReloadTests.

    Why a layer gives 2 batches (FolderWatch 0a41fca1, EventRouter.route): a proof event is a marker only when the watcher already wrote the marker of that folder (`proofs[path].access`, `isMarker`). The first marker pass of the watcher runs after the stream start, in its own task. When the test sends the proof before that pass wrote the folder, the event is a change batch AND the `.live` batch. Diagnostic only (not kept): a 300 ms sleep after `watchStarted()` in makeLive gave 0 failures in 720 runs. No stream replacement (streamStartCount is 1 in the failing runs), so the FolderWatch note qjczffr is not this cause.

    Fix in this repo (no wait for a time): `watchBatchesRead` gives the change that was read; `makeLive` sends one end mark change (a unique relative path) for each layer after the proofs, and returns when the end mark of each layer was read. A layer gives its batches in order, so every batch of the proofs, doubled or not, is read before its end mark. The dependency stays as it is.
  timestamp: 2026-12-11T22:26:59.110090+00:00
- actor: claude-code
  id: 01m9kkjtdy19bngsdtyar76b89
  text: |-
    ### implement — changed
    - evidence: 3 files — Sources/FoundationModelsSkills/Registry/SkillsRegistry.swift (`watchBatchesRead` and `batchesRead` give the `DotfolderChange` that was read), Tests/FoundationModelsSkillsTests/ReloadTestSupport.swift (`GivenWatch.makeLive` sends an end mark to each layer and returns when each end mark was read, no count of batches), Tests/FoundationModelsSkillsTests/GivenWatchTests.swift (new: with 3 early changes before the proof, the first change read after makeLive is the probe).
    - RED: the new test failed before the fix (first change read was not the probe); the old test failed 8 of 720 and 3 of 720 runs. GREEN: the new test passes; 720 runs of anEditUnderALocalFolderSourceGivesExactlyOneReload plus the new test under 24 parallel runners: 0 failures; full `swift test`: 1114 tests in 103 suites passed, no issue.
    - Cause is in this repo (the helper counted one batch per proof); FolderWatch gives the second batch by design when the proof comes before its first marker write, so no dependency change is needed.
    - Follow-up card ^xrdxpg4: SkillsRegistryWatchTests Fixture.makeLive has the same count of one batch per proof.
    - Side effect to note: I ran `git checkout --detach` in ../FolderWatch by mistake while reading, and put it back with `git checkout main` at once; no file there changed by me.
    - next: review
  timestamp: 2026-12-11T22:29:05.598643+00:00
- actor: claude-code
  id: 01m9kkmpb0zx6y6pe70bspqt78
  text: |-
    ### test — green
    - evidence: swift test — 1114 tests in 103 suites passed, 0 failed, 0 skipped; zero compiler warnings in Sources/Tests. SwiftPM prints one build-graph diagnostic, "missing creator for mutated node: .build/out/Products/Debug/mlx-swift_Cmlx.bundle/Contents/MacOS", from the mlx-swift dependency bundle; it persists after deleting that bundle and rebuilding, and no source in this repo causes it.
    - next: review/commit
  timestamp: 2026-12-11T22:30:06.944078+00:00
- actor: claude-code
  id: 01m9kkn8eth639de3cemgvx1t1
  text: |-
    ### commit — changed
    - evidence: bd96854 fix(test): makeLive reads each change of a proof, not a count of them
    - next: none (local commit, not pushed; .sah/ directories left untracked)
  timestamp: 2026-12-11T22:30:25.498944+00:00
- actor: claude-code
  id: 01m9kkpch3kh3bsgq4h8bp4vdr
  text: |-
    ### review — clean
    - evidence: review sha HEAD~1..HEAD; 0 findings (0 confirmed, 0 refuted), 7 attempted, 0 failed; 3 files reviewed, 4 .kanban files skipped by .reviewignore
    - next: task moved to done
  timestamp: 2026-12-11T22:31:02.435232+00:00
- actor: claude-code
  id: 01m9kkpfzbvx163zs62w2q0a6p
  text: |-
    ### finish iteration 1 — clean
    - implement: changed — 3 files
    - test: green — swift test, 1114 passed
    - commit: bd96854
    - review: clean — none
  timestamp: 2026-12-11T22:31:05.963591+00:00
position_column: done
position_ordinal: fff980
title: 'Flaky: anEditUnderALocalFolderSourceGivesExactlyOneReload failed one time'
---
2026-12-11, remote full run (/tmp/sah-build-remote), 1 failure; the same pins passed in the run before it and in 3 runs after it.

`MarketplaceLocalSourceTests.swift:83`: `registry.reloadPublicationCount == 1` failed.
`MarketplaceLocalSourceTests.swift:84`: the call did not give "local folder body v2".

Thus after `GivenWatch.read(changeOf:)` no rebuild was published. The test took 2.5 s. The cause is not known. Find it; do not add a wait for a time.

#flaky