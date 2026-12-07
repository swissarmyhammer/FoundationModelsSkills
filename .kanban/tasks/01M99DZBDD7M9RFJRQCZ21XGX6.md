---
assignees:
- claude-code
position_column: doing
position_ordinal: '80'
title: 'Lane A: the list identity of Extras and the ignored keys'
---
## What
- Move to Extras main (0931d31 and after): each `ListPaging.page` names its list with `PageList` (`SkillPageList.skills(filter:)`, `SkillPageList.resources(of:)`), the local cursor helper goes (Extras `Page.cursor(afterShowing:)`), the local `first`/`after` aliases of `list diagnostics` go (shared table), and the page checks get `otherValues`/`otherLists`.
- Ignored keys (Extras 1768128): `edit skill` with a wrong key `tittle` runs and names it.
- It blocks Agents: first push, through `/tmp/sah-build-first`.

## Tests
- The full suite, the page checks with the other lists, and the wrong-key test.