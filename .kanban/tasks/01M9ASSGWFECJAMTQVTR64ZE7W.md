---
assignees:
- claude-code
depends_on:
- 01M9ASSDAES7BY6AYC7BZR51W4
position_column: todo
position_ordinal: '8280'
title: 'Step 3: the field marks come from the field view'
---
## Depends on
- Extras step 1: the two views of `operationDescriptors` (the model view and the field view).
- The task "each skill operation states its exposure".
- The coordinator's release of step 3.

## What
`SkillsGraph.fieldMarks(descriptors:)` reads the FIELD view (`.graphQL` and `.both`), not the operations of the tool in its mode. Part 1 of the design: "That is the one code change in each package for this step."
- Each field keeps its mark: the 12 GraphQL-only operations leave the model view, and they stay behind their fields.
- Check the sandboxed mode: `run script` is not in the tool there. Decide from the design whether `runScript` has a field in that mode, and ask the coordinator if the design does not say.

## Tests
- Each mutation field keeps its mark: `trashSkill`, `restoreSkill`, `emptyTrash`, `addSkill`, `updateSkill`, `useSkill`, `runScript`.
- The rule gate still sees each one.

#tool-surface