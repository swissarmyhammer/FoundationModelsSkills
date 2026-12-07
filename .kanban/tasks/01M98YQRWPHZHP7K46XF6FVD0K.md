---
assignees:
- claude-code
position_column: todo
position_ordinal: '8480'
title: An edit of one frontmatter key leaves each other byte as it was
---
## Context

Found by the coordinator in Agents (2026-12-07): `edit skill`, `enable skill` and `disable skill` rebuild the frontmatter of `SKILL.md` with Yams (`SkillFileText.changed`, `Sources/FoundationModelsSkills/Registry/SkillFileText.swift:59-72`: `Yams.compose`, change the key, `Yams.serialize`). The key order and the unknown keys stay, but each comment is lost, and the quotes and the style of the other values can change.

## What

- A change of `description` or `enabled` changes only the bytes of that key; each comment, quote and style stays.
- Do NOT write an own line edit: Extras gets a card to hold the one implementation (Agents has the same loss). This card WAITS for the id of that Extras work, from the coordinator.

## Tests

- An edit of one key leaves each other byte as it was: a frontmatter with comments, quotes and an unknown key, through `edit skill` (description), `enable skill` and `disable skill`.