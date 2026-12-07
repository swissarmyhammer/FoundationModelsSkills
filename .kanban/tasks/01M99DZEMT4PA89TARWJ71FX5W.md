---
assignees:
- claude-code
position_column: doing
position_ordinal: '8180'
title: 'Lane B: tag skill and untag skill, on the shared tag surface'
---
## What
Branch `lane/tags` (worktree, subagent). `tag skill`, `untag skill`, `addTags`/`removeTags` and `Skill.tags`, against the "Tags" section of Extras `docs/SHARED-SURFACES.md`: `CatalogItemFacts`, `CatalogTags.write`/`untag`/`edit`/`effective`/`fileTags`, the facts file in the highest user layer, `UNEDITABLE_FILE` for a refused line edit. Not built until Extras pushes the surface.

## Tests
- Each byte kept; the facts file for a marketplace skill; `#tag` by `TagKey`; refusals; `disable skill` of a marketplace skill.