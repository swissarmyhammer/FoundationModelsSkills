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
- actor: claude-code
  id: 01m9anqzpf0h0k55xx6cqsb4wv
  text: |-
    ### done — merged to main as 94e49d5 (fast-forward of lane/trash), on Extras c178ffa (lane O)
    - 1144 tests pass with no known issue; the review of d076fcb..20da37a found 4 issues, all fixed; the review of the corrections 9adbbde..94e49d5 found 0.
    - `emptyTrash(input: EmptyTrashInput!)` with the shared `NounAliasTable.trash`; the list uses `SearchQuery.listPage`.
    - The worktree is removed.
  timestamp: 2026-12-08T11:13:42.095212+00:00
position_column: done
position_ordinal: ffdf80
title: 'Lane C: the Trash of a skill, on the shared Trash store'
---
## What
Branch `lane/trash` (worktree, subagent). `trash skill` (aliases remove, delete, rm, del), `restore skill`, `empty trash`, `is:trashed`, `trashSkill`/`restoreSkill`/`emptyTrash`, `trashID`/`trashedAt`/`uncovered`, against the Trash sections of Extras `docs/SHARED-SURFACES.md` (`LayerTrash`, `makeCatalog(…, trash: true)`) and the registry default `not:trashed` (b6efcb8). Not built until Extras pushes the store.

## Open
- The search index keys by skill id, thus it cannot hold trashed copies; it needs an item-id form for a trashed copy from Extras or the registry.