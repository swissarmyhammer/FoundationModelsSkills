---
assignees:
- claude-code
position_column: todo
position_ordinal: '80'
title: 'Flaky risk: SkillsRegistryWatchTests Fixture.makeLive counts one batch for one proof'
---
Found while fixing ^pvcehgm. `SkillsRegistryWatchTests.Fixture.makeLive` sends one proof and the tests then take one batch (`_ = await batches.next()`, `rebuildCount`) for it. A proof can give 2 batches when the watcher did not write the first marker of the folder yet (FolderWatch EventRouter.route: the event is a change and the `.live` batch). Then a later `batches.next()` or `rebuildCount` reads the second batch of the proof. Use the end mark of `ReloadTestSupport.GivenWatch.makeLive` (or share it) so no batch of the proof stays open, and adjust the tests that read the proof batch by hand (`eachBatchGivesExactlyOneRebuild`, `aSkillWrittenBeforeTheWatchIsLiveIsInTheCatalog`). #flaky