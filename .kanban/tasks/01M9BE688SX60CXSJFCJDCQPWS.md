---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bftqtb1ycstd8kkdmakg56
  text: |-
    Also at this pin (Extras main 376065e or newer):
    - Rule 7 takes `EmptyTrashSkillsInput` (28e95d8): remove the known issue in `SkillsGraphTests.theEndpointConforms` (`emptyTrashInputProblem`).
    - `GraphQLCatalogGroupConformance.emptyTrashInputName(of:)` is public: name the input with it, in place of the hand-written "EmptyTrashSkillsInput".
    - `GraphQLCatalogGroup.owner`: state "FoundationModelsSkills".
  timestamp: 2026-12-08T18:49:35.307453+00:00
position_column: done
position_ordinal: ffe480
title: Extras golden window (99f06b8) at the next Extras pin
---
## Context
Extras main 99f06b8, "the golden window". Take it at the NEXT Extras pin, in ONE commit with the goldens. It is not work of its own.

## What
1. The model form of the tool: the op choices show the SHORT form for the skill noun (`search`, `use`, …), and `list resources` / `read resource` keep their noun. The text of the `op` field: "The operation to perform: its verb, with its noun when the noun is not the noun of the tool."
   - `SkillsCatalogToolTests.theSchemaKeepsTheOpEnumAndEveryField` compares with `ModelOperationName.of(descriptors:inTool:)`, not `opString`.
   - Record each golden of the tool description again.
2. `total: Int` (nullable) on each page type, in the golden `Tests/Fixtures/skills.graphql`. The hand-built page types add it: `SkillSearchPage` and `SkillResourcePage` in `GraphQL/SkillsGraphSchema.swift`. The shared `GraphQLPage.objectType` gives it to `SkillPage`.
3. The group declares its extra fields as (packageField, verb, noun): `listResources` and `readResource` are on the noun `resource` and keep their names. `useSkill` and `runScript` are tool only, with no group field (Extras card ^z9vrm1n).

## Tests
- The full suite and the goldens.
- `SkillsGraphGroupTests` follows the declared extra fields.

#tool-surface