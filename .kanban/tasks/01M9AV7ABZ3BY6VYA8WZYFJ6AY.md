---
assignees:
- claude-code
position_column: todo
position_ordinal: '8880'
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