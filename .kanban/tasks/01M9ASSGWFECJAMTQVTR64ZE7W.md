---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9d87d244gy042xvfnz6qxqs
  text: |-
    Implemented (commit 1ce07de). `SkillsGraph.deriveFieldMarks(from:)` derives the group marks from `tool.fieldOperationDescriptors` (`derivedFieldMarks(toolName:descriptors:)`). Decision (card: "useSkill/runScript keep their mark"): the root fields `useSkill` and `runScript` STAY on the package endpoint (it is the delegate of the group; the group has no field for them). Their ops are `.tool`, so they are not in the field view: their marks keep coming from all the descriptors of the tool (`ownMarkFields`), else the gate would answer UNMARKED_MUTATION. Sandboxed mode: no `run script` op, no `runScript` field, no mark (unchanged). The marks are equal to before (no group field runs a tool-only op), so no RED was possible; guard tests added: SkillsFieldMarkTests.theGateSeesTheOperationOfEachMutation (GraphQLGate.check with a recording check sees trash/restore/empty trash/add/edit/use/run script) and theMarksOfTheGroupNameTheFieldView.

    ### implement — changed
    - evidence: 1ce07de; SkillsFieldMarkTests passed in the filter run (16 tests)
    - next: review
  timestamp: 2026-12-09T11:15:10.532218+00:00
depends_on:
- 01M9ASSDAES7BY6AYC7BZR51W4
position_column: doing
position_ordinal: '8180'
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