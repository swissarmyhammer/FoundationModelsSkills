---
assignees:
- claude-code
position_column: todo
position_ordinal: '8280'
title: find skills and findSkills are aliases of the search
---
## Context

Order of the user (2026-12-07): "find needs to be a universal alias for search".

## What

- The tool already has `find` for `search` (`SkillNounAliases.swift:17`).
- Check that the endpoint accepts `findSkills` for `searchSkills`. The name rules of Extras map `find` to the plural (`GraphQLNameRules.swift:45`), which can be the list and not the search. If the rule is in Extras, tell the coordinator, and write no code for it here.

## Tests

- `find skills` and `findSkills` give the same page as the search.