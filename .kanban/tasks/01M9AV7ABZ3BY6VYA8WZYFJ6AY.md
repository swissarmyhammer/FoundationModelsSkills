---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9b9ep6e0nqxk3ye8m8cge65
  text: 'Registry main d13c18c (e747f4b) gives `searchPage(query:filter:first:after:list:snippet:visible:canSeeTarget:) -> Page<SearchHit<Item>>`, the ONE form of the standard `search` field (coordinator decision). Use `page.map(\.item)` for a `Page<Item>`. It takes `first`/`after`, needs `list: PageList`, and a bad cursor throws `SearchCursorMismatch` (INVALID_CURSOR). It needs Extras c92d66f+. c4c2a82 removes `search(intent:limit:)` and `Match`; Skills has no caller of those. After this task, the known issue in `SkillCatalogConformanceTests.theGroupAndTheToolConform` goes.'
  timestamp: 2026-12-08T16:58:08.974917+00:00
position_column: done
position_ordinal: ffe380
title: 'Step 3: searchSkills takes filter'
---
## Depends on
- The coordinator's release of step 3. Extras checked the golden SDL against the unified namespace: the standard search is `(query: String!, filter: String, first: Int, after: String)`.

## What
`searchSkills(query:, first:, after:)` gets `filter: String`.
- The filter is the same filter as `skills(filter:)`. Only the skills that match the filter are ranked by `query`.
- A bad filter gives `SearchQueryError` (INVALID_QUERY).
- The cursor of a search with a filter is a cursor of THAT list: the filter is a part of the list identity, as in `SearchQuery.listPage` (`PageList(_:filter:parts:)`).
- Ask the registry whether its searcher takes a filter beside the query, before writing a filter of its own.
- Does the tool `search skills` take `filter` too? Rule 1: the tool and the endpoint of one noun have the same parameter names. So yes, through the same field.
- Record the golden schema again. Update `docs/operations.md`.

## Tests
- A query with a filter ranks only the skills that match the filter.
- A bad filter gives INVALID_QUERY.
- A cursor of one filter is refused in another filter (the page check, `otherLists`).

#tool-surface