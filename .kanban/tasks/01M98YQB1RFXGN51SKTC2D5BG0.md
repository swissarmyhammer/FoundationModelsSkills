---
assignees:
- claude-code
position_column: todo
position_ordinal: '8380'
title: The tests that wait on a real watch use GivenFolderEvents
---
## Context

Agreed with the coordinator (2026-12-07): after `useSkill`/`runScript`, the tests that wait on a real folder watch with a time limit move to `GivenFolderEvents` of FolderWatch, as `SkillsRegistryWatchTests` did. Rules of the user: no repeat runs to find a test that fails sometimes; no time limit with no named source.

## What

- `SkillsReloadFollowerTests` (`reloadTimeout` 10 s) and `SkillOperationsTests` (`reloadRaceTimeout` 10 s) give the events themselves through a `FolderWatcher` over `GivenFolderEvents`, and wait for a signal (`onReload`, `watchBatchesRead`), not for a time.
- Each other suite that waits on `ReloadTestSupport.folderWatcher` and a time limit is listed, and moves too, or is stated with its reason.

## Tests

- The moved tests pass with no real FSEvents stream and no time limit.