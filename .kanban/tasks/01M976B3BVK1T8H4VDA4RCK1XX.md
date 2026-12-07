---
assignees:
- claude-code
position_column: done
position_ordinal: ffd080
title: The filter of a list is a test, not a search
---
## What

`list skills` and the query `skills` used the search as their filter. With an embedder, the search ranks each skill that has a vector, thus the list had skills with no word of the filter.

The filter now uses `SearchQuery.matches`. The order of the list does not change. Only `search skills` and `searchSkills` use the search.

## Tests

- With an embedder, the filter `commit` gives only the skills that have the word, in the tool and in the endpoint. The test failed before the change.