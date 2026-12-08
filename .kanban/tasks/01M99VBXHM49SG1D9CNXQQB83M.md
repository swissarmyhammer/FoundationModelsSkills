---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99xz34z5fcbnmaq70t86a5x
  text: |-
    ### done — 1145 tests pass on Extras 48b31af
    - `theListsOfTheEndpointPassThePageCheck` takes `skills` and `listSkills` as arguments; both pass.
  timestamp: 2026-12-08T04:18:09.183606+00:00
position_column: done
position_ordinal: ffdd80
title: The page check takes the alias listSkills again
---
## Context
Extras main 418e1fd (lane L): `GraphQLPageConformance` resolves an alias root field to its canonical field through the endpoint's `nameRules`, never counts the canonical field or another alias as another list, and reads the arguments of the canonical field.

## What
- `PageTests.theListsOfTheEndpointPassThePageCheck` checks `skills` AND `listSkills` again; the doc comment no longer says the alias is left out.
- After lanes B and C merge (the main checkout is in use).

## Tests
- The page check passes for both names.