---
assignees:
- claude-code
position_column: done
position_ordinal: ffe780
title: stopWatching never waits for a folder event
---
## Context
ACPAgent measured on Skills b0872fb (19 suites): `skillsRegistry.stopWatching()` was called 122 times; 104 took over 1 s, the longest 21.7 s, 1087 s in total. It is almost all of each slow session close.
- `stopWatching()` awaits `watched.stop()` for each KEPT watch, then `await task?.value`.
- The watch task awaits `folderWatcher.watch(root)`, then reads `watched.changes`, and ends only after the NEXT batch (`guard … isFollowingChanges … break`).
- `keep(_:)` says "Keeps one watch, or stops it when the follow already stopped", but it ONLY appends. A watch whose `watch(root)` returns after the stop began is neither kept nor stopped, and the task waits for that folder's next live batch.

## What
1. `keep(_:)` stops a watch that comes back after the stop began, and the task of that root ends.
2. The stop CLOSES the rebuild queue of the registry (`CatalogRebuilder`): the queued requests go on at once, a later `requestRebuild()` runs no rebuild, and the stop waits only for a rebuild that runs now.
3. The stop CANCELS the watch task and the marketplace task, and does NOT await them: a rebuild cannot start after the close, so no `onReload` value of a change comes after the stop returns.
4. `reload()` after a stop still reads the layers (doc of `stopWatching()`).
5. Doc of `stopWatching()` and `keep(_:)`.

## Tests
- A stop returns while a watch is not yet live (a watcher whose watch never becomes live), and no rebuild runs after it.
- A request after a stop runs no rebuild.
- The existing stop tests (`StopWatchingTests`).