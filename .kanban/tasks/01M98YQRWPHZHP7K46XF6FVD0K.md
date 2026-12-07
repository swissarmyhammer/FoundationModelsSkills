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
- actor: claude-code
  id: 01m9938w9e63k0zfv50ta8ayt6
  text: |-
    ### done — an edit of one key leaves each other byte as it was (1025 tests pass, Extras 386138e)
    - 0930cdd: `SkillFileText` uses `FrontmatterLineEdit` for an edit and for a new file; no `Yams.serialize` of a frontmatter stays; a failed edit gives a corrective and the file does not change; exact-text tests with CRLF, comments, quotes, a blank line, an unknown key.
    - review of ca224d5..0930cdd: 3 findings, corrected:
    - [x] SkillWriter.swift:277 the advice depends on the operation: `edit skill` names `content`; `enable skill`/`disable skill` name `edit skill` with `content`; a new test for each
    - [x] SkillFrontmatterBytesTests.swift:43 `ToolArguments.generatedContent(_:)` is a shared test helper
    - [x] SkillFrontmatterBytesTests.swift:51 `LayerFixtureSupport.readText(at:in:)` is a shared test helper
    - note: `enable skill`/`disable skill` of a frontmatter that is a flow mapping now refuse; before, the Yams rebuild changed it (and lost its form).
  timestamp: 2026-12-07T20:31:38.286849+00:00
position_column: done
position_ordinal: ffd780
title: An edit of one frontmatter key leaves each other byte as it was
---
## Context

Found by the coordinator in Agents (2026-12-07): `edit skill`, `enable skill` and `disable skill` rebuild the frontmatter of `SKILL.md` with Yams (`SkillFileText.changed`, `Sources/FoundationModelsSkills/Registry/SkillFileText.swift:59-72`: `Yams.compose`, change the key, `Yams.serialize`). The key order and the unknown keys stay, but each comment is lost, and the quotes and the style of the other values can change.

## What

- A change of `description` or `enabled` changes only the bytes of that key; each comment, quote and style stays.
- Do NOT write an own line edit: Extras gets a card to hold the one implementation (Agents has the same loss). This card WAITS for the id of that Extras work, from the coordinator.

## Tests

- An edit of one key leaves each other byte as it was: a frontmatter with comments, quotes and an unknown key, through `edit skill` (description), `enable skill` and `disable skill`.