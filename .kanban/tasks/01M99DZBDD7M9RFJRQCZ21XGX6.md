---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99j85s6re0zp61p0nyw9g4m
  text: |-
    ### done — b15b1ab (lane A), 8b17386 (its review finding: one page function for the files of a skill)
    - 1034 tests pass; Agents has the id.
  timestamp: 2026-12-08T00:53:23.878402+00:00
position_column: done
position_ordinal: ffdb80
title: 'Lane A: the list identity of Extras and the ignored keys'
---
## What
- Move to Extras main (0931d31 and after): each `ListPaging.page` names its list with `PageList` (`SkillPageList.skills(filter:)`, `SkillPageList.resources(of:)`), the local cursor helper goes (Extras `Page.cursor(afterShowing:)`), the local `first`/`after` aliases of `list diagnostics` go (shared table), and the page checks get `otherValues`/`otherLists`.
- Ignored keys (Extras 1768128): `edit skill` with a wrong key `tittle` runs and names it.
- It blocks Agents: first push, through `/tmp/sah-build-first`.

## Tests
- The full suite, the page checks with the other lists, and the wrong-key test.