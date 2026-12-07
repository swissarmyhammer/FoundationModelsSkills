---
assignees:
- claude-code
position_column: doing
position_ordinal: '8280'
title: 'Lane C: the Trash of a skill, on the shared Trash store'
---
## What
Branch `lane/trash` (worktree, subagent). `trash skill` (aliases remove, delete, rm, del), `restore skill`, `empty trash`, `is:trashed`, `trashSkill`/`restoreSkill`/`emptyTrash`, `trashID`/`trashedAt`/`uncovered`, against the Trash sections of Extras `docs/SHARED-SURFACES.md` (`LayerTrash`, `makeCatalog(…, trash: true)`) and the registry default `not:trashed` (b6efcb8). Not built until Extras pushes the store.

## Open
- The search index keys by skill id, thus it cannot hold trashed copies; it needs an item-id form for a trashed copy from Extras or the registry.