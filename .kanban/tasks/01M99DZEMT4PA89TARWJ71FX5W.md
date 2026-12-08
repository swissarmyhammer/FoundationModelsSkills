---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9anqx0549g6x2nn2tq0myvs
  text: |-
    ### done — merged to main as 7caabbd (fast-forward of lane/tags), on Extras 4b2f916
    - 1086 tests pass; the review of d076fcb..8517851 found 9 issues, all fixed in 7caabbd.
    - Design answer from Extras: (a) `edit skill` takes `addTags`/`removeTags` (required by Extras lane P, 48b31af).
    - The worktree is removed.
  timestamp: 2026-12-08T11:13:39.333555+00:00
position_column: done
position_ordinal: ffde80
title: 'Lane B: tag skill and untag skill, on the shared tag surface'
---
## What
Branch `lane/tags` (worktree, subagent). `tag skill`, `untag skill`, `addTags`/`removeTags` and `Skill.tags`, against the "Tags" section of Extras `docs/SHARED-SURFACES.md`: `CatalogItemFacts`, `CatalogTags.write`/`untag`/`edit`/`effective`/`fileTags`, the facts file in the highest user layer, `UNEDITABLE_FILE` for a refused line edit. Not built until Extras pushes the surface.

## Tests
- Each byte kept; the facts file for a marketplace skill; `#tag` by `TagKey`; refusals; `disable skill` of a marketplace skill.