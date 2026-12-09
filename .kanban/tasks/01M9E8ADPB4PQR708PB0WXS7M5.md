---
assignees:
- claude-code
position_column: done
position_ordinal: fff580
title: stopWatching() returns only when the watches of the layers have stopped
---
Ask of ACPAgent (foundationmodelsacpagent-76), 2026-12-09.

ACPAgent's test guard checks at the end of each test that no folder of the test stays watched by the host's FolderWatcher. The guard is racy only for `.skills` folders: `SkillsRegistry.stopWatching()` (Registry/SkillsRegistry.swift, the coordinator's `stopWatching()`) stops the `DotfolderStackWatch` in its own `Task` and does not await it (0b7aac5, for the 49.8 s wait).

Since FolderWatch ed8d268, `WatchedFolder.stop()` returns at once (no actor hop), so an await of the stop is cheap.

Do:
- `stopWatching()` awaits `stopped.stop()`, with no time limit, and returns only when each watch has stopped.
- A watch whose start is still in progress at the stop: it also stops before the return (no watch can start after the stop).
- Update the tests that expect a stop that does not wait (`beforeWatchStop`), and add a test: after `await stopWatching()`, `watchedFolderCount == 0` with no yield loop.
- Send the main id to foundationmodelsacpagent-76.