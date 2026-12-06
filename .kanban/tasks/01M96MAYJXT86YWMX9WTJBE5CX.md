---
position_column: todo
position_ordinal: '80'
title: Skill search uses the general query and fields
---
## Context

Decision of the user (2026-12-06): the query syntax of a search and the fields `name`, `description` and `tags` are general concepts. They belong in FoundationModelsMetadataRegistry, not in the code of one noun. Today only the session search has a query syntax: Multitool parses it (`Capabilities/Sessions/SessionSearchQueryParser.swift`, `SessionSearchQuery.swift`), and ACPAgent filters the matches after the ranking (`Search/TranscriptSearchFilter.swift`). The registry has only `search(intent:limit:)` and reads each item as one opaque text (`SearchableMetadata.renderBlock()`). Skills, agents, rules and kanban tasks give the raw text to it.

The contract is the section "The search" of `TestudoApp/features/catalog-contract.md`. Read it before you start.

General rules: no caller breaks; `search(intent:limit:)` and an item with no declared field work as before. Make each test deterministic. Write file content in ASD-STE100 Simplified Technical English.

## What

- A skill item declares `name`, `description`, `tags` (if a skill has them) and the facets `layer` and `marketplace`.
- `search skills` and the search field of the `skills` endpoint parse the query with `SearchQuery` of the registry, with the domain keys `layer` and `marketplace`, and call `search(query:limit:filter:)`.
- An old call with plain words gives the same skills as before.

## Tests

- A phrase, an exclusion, `layer:` and `marketplace:` in a skill search.
- The tool and the endpoint accept the same query and give the same skills.

Do this after FoundationModelsMetadataRegistry has pushed its tasks Search 1 to Search 3; the coordinator sends the commit id. #search-consistency