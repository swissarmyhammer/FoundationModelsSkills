---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m990x9dkghjdpj7e43g9qtc4
  text: |-
    ### unblocked — Extras main e806ba2 (coordinator, 2026-12-07)
    - API: `FrontmatterValue` (`.scalar`, `.text` block literal, `.list`, `.boolean`, `.integer`), `FrontmatterChange` (`.set(key, value)`, `.remove(key)`), `FrontmatterLineEdit.edited(_ fileText:, changes:, body:) throws(FrontmatterEditError) -> String` (`body: nil` keeps the body byte for byte), `FrontmatterEditError` (`flowMapping`, `notParsable`, `checkFailed(key:)`; `nestedKey` goes away next: top-level keys only).
    - Work: `SkillFileText.changed` uses it: `.set("enabled", .boolean(x))`; `.scalar` or `.text` for `description`; `.list` for a list. No `Yams.serialize` of the whole frontmatter stays. When the edit throws, `edit skill` refuses with a corrective that says why and what the person can do (no silent rebuild).
    - Test: an edit of one key leaves each other byte as it was (comments, quotes, key order, unknown keys, blank lines, CRLF).
    - Order: after the two suites left on card 01M98YQB1RFXGN51SKTC2D5BG0.
  timestamp: 2026-12-07T19:50:21.363582+00:00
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