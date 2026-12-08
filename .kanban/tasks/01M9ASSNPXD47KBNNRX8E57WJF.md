---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bbv2ahscw1bpyw5mgj8mtm
  text: |-
    ### done — 1ee0f11 (review 0), on Extras cd1567f
    - `SkillsGraph.catalogGroup`, the `.catalog` group `skills` of the noun `skill`, through `GraphQLCatalogGroupProviding`. Its fields are the standard fields, `use`, `runScript` (open mode only), `listResources`, `readResource` and `skillsChanged`, with the generated texts.
    - The group check runs beside the old check. One known issue (`searchSkills` has no `filter`) waits for ^zyfj6ay.
    - NEXT, at the pin after Extras ^z9vrm1n: each extra field is declared as (packageField, verb, noun); `useSkill` and `runScript` are tool only, with no group field; the resource fields keep their names.
  timestamp: 2026-12-08T17:39:51.761684+00:00
position_column: done
position_ordinal: ffe180
title: 'Step 3: the skills group of the one namespace'
---
## Depends on
- Extras step 1: `GraphQLCatalogGroup`, `GraphQLCatalogGroupProviding`, the standard table, `groupPath`/`parentOnly`, `NamePosition.groupField`, `toolGuidance`/`mapLine`.
- The coordinator's release of step 3.

## What
The tool `skills` gives its group, from part 5 of the design:
- The name is `skills`.
- The scope is `server`: the registry has no session folder. Check this.
- The static SDL.
- The standard map from the noun table (`makeCatalog`): `list` → `skills`, `show` → `skill`, `search` → `searchSkills`, `add` → `addSkill`, `update` → `updateSkill`, `trash` → `trashSkill`, `restore` → `restoreSkill`, `emptyTrash`.
- The non-standard fields: `useSkill`, `runScript`, `listResources`, `readResource`, `diagnostics`.
- The feeds. The standard feed is `skillsChanged(after:)`, from the subscription that exists today; check its name against part 7.
- The field marks, with `parentOnly` where it applies.
- The resolver `(session?) -> SkillsGraph`.
- The descriptions of `SkillsQuery`, `SkillsMutation` and the root group fields.

The package endpoint keeps its root fields as the delegate (step 5).

## Tests
- `mutation { skills { delete(…) } }` finds `trash` (`NamePosition.groupField`).
- A coded error names the near fields of the group.

#tool-surface