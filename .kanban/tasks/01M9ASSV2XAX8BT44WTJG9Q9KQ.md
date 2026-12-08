---
assignees:
- claude-code
depends_on:
- 01M9ASSDAES7BY6AYC7BZR51W4
- 01M9ASSNPXD47KBNNRX8E57WJF
position_column: todo
position_ordinal: '8580'
title: 'Step 3: the catalog test moves to the group check'
---
## Depends on
- Extras step 1: the group check, beside the old check.
- The tasks "the skills group" and "each skill operation states its exposure".
- The coordinator's release of step 3.

## What
`SkillCatalogConformanceTests.theToolAndTheEndpointConform` uses the group check in place of the root-field form of `GraphQLCatalogConformance`.
- The group check checks:
  - each standard operation of the columns of the noun is in the group (`.search`, `.tags`, `.trash`);
  - each operation states `exposure:`.
- Remove the parts of the test that check a TOOL operation for each standard verb. Extras step 4 drops that check.

## Tests
- The group check gives `[]`.

#tool-surface