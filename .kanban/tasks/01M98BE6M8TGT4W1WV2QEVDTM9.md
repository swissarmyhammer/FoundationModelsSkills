---
assignees:
- claude-code
position_column: done
position_ordinal: ffd280
title: edit skill takes enabled, and Skill.source goes away
---
## Context

Contract TestudoApp 7ae20851: `enable <noun>` and `disable <noun>` stay as standard operations. In the endpoint they are the field `enabled` of `update<Noun>`, and `edit <noun>` of the tool takes `enabled` too, with the same result. The audit of redundant operations (row S7): `Skill.source` repeats `Skill.layer { name }`.

## What

- `edit skill` gets the optional parameter `enabled`. The warning of `disable skill` ("no session can load it") goes to the text of `enabled`.
- The field `Skill.source` goes away from the endpoint.
- `enable skill` and `disable skill` stay.

## Tests

- `edit skill` with `enabled: false` gives the same file and the same answer as `disable skill`.
- The golden schema has no `source`.