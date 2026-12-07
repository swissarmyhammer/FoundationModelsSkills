---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m98zae1ym1743fkppdqs7hv6
  text: |-
    ### progress — 2 of the suites moved (a084795; bd6fae3 removes a .sah file)
    - done: `SkillsReloadFollowerTests` (GivenWatch, waits for `onReload`), `SkillOperationsTests` race (`reload()` in the hook, no watcher). 1021 tests pass.
    - still on the real watcher (`ReloadTestSupport.folderWatcher`), with the count of waits for a time:
      - HotReloadTests (9), SkillsRegistryReloadTests (9), SkillsCatalogNoticeTests (4), SkillsGraphChangesTests (2), SkillsCatalogToolTests (1), SkillsTelemetryTests (1), SlashCommandProvidingTests (1), TelemetryContentSafetyTests (1)
      - no wait (real watcher only as a value): MarketplaceLocalSourceTests, ReadmeExampleTests, StopWatchingTests
    - the waits use `ReloadTestSupport.expectedSignalTimeout` / `poll` / `expectEvent`.
  timestamp: 2026-12-07T19:22:34.942585+00:00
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