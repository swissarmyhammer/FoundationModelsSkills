---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9k9v9st9wg4q7a5hday9236
  text: 'Second failure, 2026-12-11, remote full run on Extras c2d9f075 (FolderWatch 0a41fca1): `SkillsRegistryReloadTests.reloadRefreshesPreloadedBodiesAndDiagnostics`, 5 issues (reloadPublicationCount at lines 75, 85, 94, and the two body checks). The same shape: after `GivenWatch.read(changeOf:)` no rebuild was published. The 3 runs after it passed (1113 tests). So 2 failures in about 10 full runs, in 2 different tests; both read a change through `GivenWatch`. Not verified: the FolderWatch note qjczffr (a change can be lost near a stream replacement in 0a41fca1) may be the cause. Look at `GivenWatch.read` first.'
  timestamp: 2026-12-11T19:38:57.722777+00:00
position_column: todo
position_ordinal: '80'
title: 'Flaky: anEditUnderALocalFolderSourceGivesExactlyOneReload failed one time'
---
2026-12-11, remote full run (/tmp/sah-build-remote), 1 failure; the same pins passed in the run before it and in 3 runs after it.

`MarketplaceLocalSourceTests.swift:83`: `registry.reloadPublicationCount == 1` failed.
`MarketplaceLocalSourceTests.swift:84`: the call did not give "local folder body v2".

Thus after `GivenWatch.read(changeOf:)` no rebuild was published. The test took 2.5 s. The cause is not known. Find it; do not add a wait for a time.

#flaky