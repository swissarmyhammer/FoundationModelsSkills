---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9av7bg0b1z8txjhrtwhp66t
  text: 'Extras (2026-12-08) confirms this row from its check of the golden SDL against the unified namespace. The only other step 3 row is `searchSkills` with `filter` (its own task). `enable`/`disable` stay as `updateSkill(input: { enabled })`, which is the standard form.'
  timestamp: 2026-12-08T12:49:28.576360+00:00
position_column: todo
position_ordinal: '8480'
title: 'Step 3: EmptyTrashInput becomes EmptyTrashSkillsInput'
---
## Depends on
- The coordinator's release of step 3. Part 6 of the design: it is the ONE root-level SDL change of the move, and it goes with step 3.
- The Extras generator of the name, if step 1 gives one.

## What
`emptyTrash(input: EmptyTrashInput!)` becomes `emptyTrash(input: EmptyTrashSkillsInput!)`. Its fields depend on the noun: a noun with layers has `layer`.
- `EmptyTrashPayload` keeps its name, because it is the same in each package.
- Record the golden schema `Tests/Fixtures/skills.graphql` again.
- Update `docs/operations.md`.

## Tests
- The golden schema.
- `SkillsGraphMutationTests`, `emptyTrash(input: {})`.

#tool-surface