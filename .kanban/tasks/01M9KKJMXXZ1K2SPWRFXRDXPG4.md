---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9kkzd8avexj61rh0xv73r91
  text: |-
    ### implement — changed
    - evidence: 1 file, Tests/FoundationModelsSkillsTests/SkillsRegistryWatchTests.swift. Fixture now holds a ReloadTestSupport.GivenWatch; Fixture.makeLive calls GivenWatch.makeLive(of:) (end mark), so no batch of the proof stays open. eachBatchGivesExactlyOneRebuild subscribes to watchBatchesRead after makeLive and counts rebuilds relative to the count after makeLive (afterLive+1, afterLive+2) instead of absolute 1,2,3. aSkillWrittenBeforeTheWatchIsLiveIsInTheCatalog needed no change beyond the shared makeLive (extra proof batches publish nothing).
    - stress: 40 separate runs of the suite (--skip-build), 0 failures, 0 warnings; plus 3 initial runs green (6 tests).
    - next: /review
  timestamp: 2026-12-11T22:35:58.090970+00:00
- actor: claude-code
  id: 01m9km0jb9dpxcxzd803x52wz5
  text: |-
    ### test — green
    - evidence: swift test — 1114 tests in 103 suites passed, 0 failed, 0 skipped; no compiler warnings in this repo (one SwiftPM build-system notice about the mlx-swift_Cmlx.bundle dependency, outside this repo's code)
    - next: review/commit
  timestamp: 2026-12-11T22:36:36.073907+00:00
- actor: claude-code
  id: 01m9km0ykp7hjecs41wmqkbke1
  text: |-
    ### commit — changed
    - evidence: 6706772 test(watch): the rebuild count starts after the proof's changes are read
    - next: not pushed; untracked .sah/ directories left uncommitted
  timestamp: 2026-12-11T22:36:48.630392+00:00
- actor: claude-code
  id: 01m9km1rvcjwdttpvf4ztw5vvn
  text: |-
    ### review — clean
    - evidence: review sha HEAD~1..HEAD, 0 findings (0 confirmed, 0 refuted, 7 attempted, 0 failed); 1 file reviewed, 4 .kanban files excluded by .reviewignore
    - next: task moved to done
  timestamp: 2026-12-11T22:37:15.500570+00:00
- actor: claude-code
  id: 01m9km1wg9hjdngaqf1477yggh
  text: |-
    ### finish iteration 1 — clean
    - implement: changed — 1 file
    - test: green — swift test, 1114 passed
    - commit: 6706772
    - review: clean — none
  timestamp: 2026-12-11T22:37:19.241760+00:00
position_column: done
position_ordinal: fffa80
title: 'Flaky risk: SkillsRegistryWatchTests Fixture.makeLive counts one batch for one proof'
---
Found while fixing ^pvcehgm. `SkillsRegistryWatchTests.Fixture.makeLive` sends one proof and the tests then take one batch (`_ = await batches.next()`, `rebuildCount`) for it. A proof can give 2 batches when the watcher did not write the first marker of the folder yet (FolderWatch EventRouter.route: the event is a change and the `.live` batch). Then a later `batches.next()` or `rebuildCount` reads the second batch of the proof. Use the end mark of `ReloadTestSupport.GivenWatch.makeLive` (or share it) so no batch of the proof stays open, and adjust the tests that read the proof batch by hand (`eachBatchGivesExactlyOneRebuild`, `aSkillWrittenBeforeTheWatchIsLiveIsInTheCatalog`). #flaky