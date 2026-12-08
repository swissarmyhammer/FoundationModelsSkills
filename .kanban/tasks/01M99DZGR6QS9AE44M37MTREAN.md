---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99ejkc1b0bwe2rstp5wqbnz
  text: |-
    ### waits — the search corrective (coordinator, 2026-12-07)
    - Decided (b): the registry adds `nouns: String? = nil` to each `MetadataSearcher` initializer; when a search query or its filter names `trashed`, the searcher throws its `SearchQueryError` with the text of `Trash.searchCorrective(nouns:)`.
    - Work here when the registry sends its `main` id and the exact init line (branch `search-refuses-trash`, after Kanban): ONE argument `nouns: "skills"` where the searcher is made; no branch in `SkillSearch.page`; a test that the error goes through to `search skills` and `searchSkills`.
    - Branch head now: a29ea40 (not built; waits for `LayerTrash` on Extras main).
  timestamp: 2026-12-07T23:49:11.169863+00:00
position_column: doing
position_ordinal: '8280'
title: 'Lane C: the Trash of a skill, on the shared Trash store'
---
## What
Branch `lane/trash` (worktree, subagent). `trash skill` (aliases remove, delete, rm, del), `restore skill`, `empty trash`, `is:trashed`, `trashSkill`/`restoreSkill`/`emptyTrash`, `trashID`/`trashedAt`/`uncovered`, against the Trash sections of Extras `docs/SHARED-SURFACES.md` (`LayerTrash`, `makeCatalog(…, trash: true)`) and the registry default `not:trashed` (b6efcb8). Not built until Extras pushes the store.

## Open
- The search index keys by skill id, thus it cannot hold trashed copies; it needs an item-id form for a trashed copy from Extras or the registry.