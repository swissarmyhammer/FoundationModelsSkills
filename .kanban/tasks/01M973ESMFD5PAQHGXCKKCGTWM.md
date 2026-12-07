---
assignees:
- claude-code
position_column: done
position_ordinal: ffce80
title: Move to the metadata registry with Search 5 and 6
---
## What

Move to FoundationModelsMetadataRegistry 3760fae (Search 5 and 6).

- `await update` returns before the embed, and each search that starts after it has the new state. Remove `updateKeywordIndex` and each other wait of this package for the embed.
- Give the body of a skill to the search with `renderBody(from:)`.
- Search for `renderIndexedText(from:)`, `renderEmbeddedText(from:)` and `Weights`, which are deprecated. Use `signals:`.
- Look for a `switch` over `MetadataDiagnostic`: there is a new case.
- Correct a test of an exact order only when the new order is right.

## Tests

- A query with words that are only in the body of a skill finds the skill, in the tool and in the endpoint.
- All tests pass.