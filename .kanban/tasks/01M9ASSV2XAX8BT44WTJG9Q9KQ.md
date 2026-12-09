---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9d87fnyqdyym19eytjbcan2
  text: |-
    Checked with the 12 operations at `.graphQL`: Extras' OLD check (`GraphQLCatalogConformance.problems(tool:endpoint:...)`, test `SkillCatalogConformanceTests.theToolAndTheEndpointConform`) still PASSES — it reads the full `operationDescriptors` and `perform(_:)`, not the model view. Per the coordinator's rule ("if Extras' old check still passes, leave it and say so") the old check stays as it is, beside the group check (`theGroupAndTheToolConform`, which gives []). Extras step 4 drops the old check. No code change for this card.

    ### implement — no-change
    - evidence: full run after ^bzr51w4: theToolAndTheEndpointConform() passed, theGroupAndTheToolConform() passed
    - next: none
  timestamp: 2026-12-09T11:15:13.214443+00:00
depends_on:
- 01M9ASSDAES7BY6AYC7BZR51W4
- 01M9ASSNPXD47KBNNRX8E57WJF
position_column: doing
position_ordinal: '8280'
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