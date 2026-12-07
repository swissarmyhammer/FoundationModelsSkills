---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m98ehts6vf8tqwrmb8jep06j
  text: |-
    ### implement — stopped (pause of the user, 09:00 to 10:00)
    - state: not committed, in the working tree on top of 97aaed3. Extras 4f2922f is resolved.
    - done: the tool lists use `ListPaging.page` and `Page.fitted` (list skills, list resource); search skills has the default 10 and a cut that gives the cursor of the first skill that was cut; the endpoint has `skills(filter:first:after:)` with `SkillPage`, and `searchSkills` has `first = 10`; the own `find` alias is removed; a size below 1 gives `INVALID_PAGE_SIZE`.
    - not done: `list diagnostics` keeps no page, because the shared `addDiagnostics` of Extras has no `first`/`after` (to report to the coordinator).
    - next: 30 test issues of the last run. Most are tests that read `skills { id }` and must read `skills { items { id } }`; `INVALID_SKILL` for a size below 1 becomes `INVALID_PAGE_SIZE`; the expected parameter names in `SkillsToolAssemblyTests`; the golden schema; `aFirstItemThatDoesNotFitIsCutAndTheCursorFollowsIt`; the diagnostics tests that read `diagnostics`; and a test with `GraphQLPageConformance` for `skills`.
  timestamp: 2026-12-07T14:29:31.558650+00:00
- actor: claude-code
  id: 01m98jw016v8rem9mdf9qbskyn
  text: |-
    ### test — green
    - evidence: scripts/watch-tests.sh (swift test --skip-build): 1001 tests in 86 suites pass, with Extras 4f2922f and registry f02427f.
    - done: the tests read `skills { items { ... } }`; a size below 1 gives `INVALID_PAGE_SIZE`; the golden schema is recorded; `GraphQLPageConformance` passes for `skills` and `listSkills` over 11 skills; when the first skill alone does not fit, `list skills` cuts only the listing and keeps the line of the next page, thus the cursor follows the cut skill; docs/operations.md has "The pages".
    - not done: `list diagnostics` has no page until Extras gives the page of `diagnostics`. The page check of Extras reads a flat id, thus it cannot check `searchSkills`.
  timestamp: 2026-12-07T15:44:58.918819+00:00
position_column: done
position_ordinal: ffd380
title: Each list and search gives pages of 10 with a cursor
---
## Context

Decision of the user (2026-12-07): "these gets should all be in nice normal pages of 10 with a cursor, like the whole universe works". The contract is TestudoApp 83eb5bfb, the search section.

## What

- Each operation that gives a list to a model or a client gives a page: `search skills`, `list skills`, `show skill` with no id, `list resource`, `list diagnostics`, and the lists of the endpoint.
- In the tool, `limit` is optional, with the default 10, and the answer has the cursor when more items exist. In the endpoint, `first` is optional, with the default 10.
- When the text of a page does not fit the text budget, the one cut function applies, and the cursor is for the first item that was cut.
- A cursor is stable: the order value and the id of the last item, not a place number.
- An internal read of all items is not a page.

## Tests

- Each operation gives 10 items and a cursor for a catalog with more items, and the cursors give each item one time.
- A page that does not fit the budget gives a cursor for the first item that was cut.