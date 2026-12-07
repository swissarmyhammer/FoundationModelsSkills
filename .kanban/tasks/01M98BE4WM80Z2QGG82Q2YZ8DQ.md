---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m993hajqnmjc45mt6j7eqg7a
  text: |-
    ### done — find is an alias of search in the tool and in the endpoint (1027 tests pass, Extras 386138e)
    - Checked: the alias comes from Extras (`NounAliasTable.addingSearch`: the verb `find` for `search`, the root field `find<Nouns>` for `search<Nouns>`); `GraphQLNameRules.standardQueryVerbs` no longer maps `find` to the plural. This package has no `find` of its own.
    - New `SkillFindAliasTests`: `find skills` gives the text of `search skills`; `findSkills` gives the page of `searchSkills` (under the name that the caller wrote).
  timestamp: 2026-12-07T20:36:15.063940+00:00
position_column: done
position_ordinal: ffd880
title: find skills and findSkills are aliases of the search
---
## Context

Order of the user (2026-12-07): "find needs to be a universal alias for search".

## What

- The tool already has `find` for `search` (`SkillNounAliases.swift:17`).
- Check that the endpoint accepts `findSkills` for `searchSkills`. The name rules of Extras map `find` to the plural (`GraphQLNameRules.swift:45`), which can be the list and not the search. If the rule is in Extras, tell the coordinator, and write no code for it here.

## Tests

- `find skills` and `findSkills` give the same page as the search.