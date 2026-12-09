---
assignees:
- claude-code
position_column: done
position_ordinal: ffe880
title: stopWatching does not await the watch stops; a measure of each part of a stop
---
## Context
ACPAgent measured Skills 28bf811 (with FolderWatch 3256d47, Rules abd76bd), 19 suites: `stopWatching()` 10 of 124 calls over 1 s, the longest 49.8 s, 371 s in total (on b0872fb: 108 over 1 s). After 28bf811 the stop awaits only `close()` of the rebuild queue (a rebuild of this registry that runs now: 27 ms at most) and `await watched.stop()` of each kept watch (FolderWatch, on its one host actor, which TestudoApp saw busy).

## What
1. The stop starts the stop of the kept watches in a task and does NOT await it. Safe: the queue of the registry is closed and the follow flag is off, so no rebuild and no `onReload` value can come after the stop.
2. The public measure gives each part: the longest wait of `close()` in a stop, and the longest time of the stop of the watches (recorded in that task). For example `SkillsStopMeasure` with `stops`, `longestClose`, `longestWatchStop`, or fields of a measure beside `rebuildQueueMeasure`.
3. Doc of `stopWatching()`.

## Tests
- A stop returns while a watch stop is held (a seam that holds the stop of a watch), and the watch is stopped after it.
- The measure counts the parts.