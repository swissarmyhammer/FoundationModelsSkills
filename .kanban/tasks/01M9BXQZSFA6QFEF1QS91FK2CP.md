---
assignees:
- claude-code
position_column: done
position_ordinal: ffe980
title: One watch(folders:) call for all the roots of a registry
---
## Context
FolderWatch main 3256d47 (coordinator, release item): a caller that starts N watches with N single `watch(_:)` calls makes N rebuilds of the shared event stream on the one `FolderWatcher` actor, and session starts wait under load. The new call `watch(folders: [URL])` makes ONE stream rebuild for the whole list, all or nothing.

## Where in Skills
`Registry/SkillsRegistry.swift`, `ReloadCoordinator.start()`: one child task for each root, each with its own `folderWatcher.watch(root)` (about line 2474). The calls run at the same time, but each one is its own stream rebuild. The registry build does NOT await the watch: it arms in a background task (good).

## What (at the next FolderWatch pin, 3256d47 or newer)
- One `watch(folders: watchedRoots)` call. Each `WatchedFolder` that it gives is kept with the rule of `keep(_:)` (a watch that comes back after a stop is stopped, ^z5ke9c8), and each one feeds the same rebuild request.
- All or nothing: when the call throws, no root is watched; today a root whose watch fails is left out and the others run. Write the new rule in the doc of `start()`.

## Tests
- A count test with a fake watcher: N roots give ONE call (`ReloadTestSupport.GivenWatch` or a count on `GivenFolderEvents`).
- The watch tests of each root still pass.