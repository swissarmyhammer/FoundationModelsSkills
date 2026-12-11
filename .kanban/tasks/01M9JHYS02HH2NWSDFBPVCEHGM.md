---
assignees:
- claude-code
position_column: todo
position_ordinal: '80'
title: 'Flaky: anEditUnderALocalFolderSourceGivesExactlyOneReload failed one time'
---
2026-12-11, remote full run (/tmp/sah-build-remote), 1 failure; the same pins passed in the run before it and in 3 runs after it.

`MarketplaceLocalSourceTests.swift:83`: `registry.reloadPublicationCount == 1` failed.
`MarketplaceLocalSourceTests.swift:84`: the call did not give "local folder body v2".

Thus after `GivenWatch.read(changeOf:)` no rebuild was published. The test took 2.5 s. The cause is not known. Find it; do not add a wait for a time.

#flaky