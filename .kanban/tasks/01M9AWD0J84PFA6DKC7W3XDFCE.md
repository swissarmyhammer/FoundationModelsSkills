---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9azdy8serqbmvtqyfz26bs9
  text: |-
    ### done — d74ba06, on Extras A0 25d493e
    - The refusal, its calls, the `viewer` of the context, `toolkitCodes`, the texts, the golden lines, docs and the tests of the refusal are gone. Marks use `GraphQLFieldMark(operation:)`.
    - 1136 tests pass; with K2 (9a09aec) 1137. The review of 5375325..9a09aec found 0.
    - Extras is told: no use left.
  timestamp: 2026-12-08T14:02:58.713514+00:00
position_column: done
position_ordinal: ffe080
title: 'Step A: the external client concept goes'
---
## Context
Decision of the user, 2026-12-08: "that's a nonsense concept, and a nonsense rule". There is one kind of connection: a valid token has full access. STEP A breaks nothing: the Extras type stays until each package is done. No alias, no migration.

## What
- Remove `SkillsGraphContext.refuseExternalClient()` and each call of it (mutations, the Trash, the work fields).
- Remove `SkillsGraphError.toolkitCodes` of `EXTERNAL_CLIENT_READ_ONLY`.
- Remove each "An external client gets EXTERNAL_CLIENT_READ_ONLY" text in the schema descriptions, and each doc comment about an external viewer.
- Remove each test of it: `SkillsGraphWorkTests` (the external viewer and the gate), `SkillCatalogConformanceTests` (toolkitCodes), `SkillsGraphMutationTests` (the doc), and the others that the search finds.
- Record the golden schema again. Update docs and README.
- Then tell Extras (`foundationmodelsextras-4c`): no use left.

## Tests
- The full suite.
- `grep -ri "external" Sources Tests docs` gives no use of the concept.