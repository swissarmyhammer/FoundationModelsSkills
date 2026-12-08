---
assignees:
- claude-code
depends_on:
- 01M9ASSDAES7BY6AYC7BZR51W4
- 01M9ASSNPXD47KBNNRX8E57WJF
position_column: todo
position_ordinal: '8780'
title: 'Step 3: the model text of the tool skills is generated; the docs follow'
---
## Depends on
- Extras step 1: `toolGuidance` and `mapLine`.
- The tasks "each skill operation states its exposure" and "the skills group".
- The coordinator's release of step 3.

## What
- The description of the tool `skills` and its `op` choices come from the model view and `toolGuidance`. Part 8 of the design: no package writes this text by hand.
- Remove the hand-written lines about the GraphQL-only operations:
  - `SkillsTool.description`;
  - the operation descriptions that name `edit skill` or `add` in a corrective, for example `missingFactsFileMessage` and `readOnlyTagMessage`. Check that each corrective names a path that a model can still take.
- Record the goldens of the tool description again.
- `docs/operations.md`: the table of the tool has the 5 operations, and the endpoint section has the group `skills`. The README follows.

## Tests
- The tool description golden.
- Each corrective of the 5 tool operations names a valid next step.

#tool-surface