---
assignees:
- claude-code
position_column: todo
position_ordinal: 8a80
title: Model texts name the short op form; start and run resolve to use
---
## Context
ACPAgent lane K, through the coordinator (2026-12-08):
1. The texts that a model reads (the search answer, the catalog line, the correctives, the next-call lines) name the LONG form, for example `{"op": "use skill", …}`. The op choices of the tool now give the SHORT form (`use`), from the Extras golden window. A model with constrained output can then send an op that is refused.
2. A skill load with `start` or `run` does not resolve to `use skill`, also with Extras 3c82ed2 (the user's verb family: start = run = use).

## What
1. Each model text names the form that the op choices give: `ModelOperationName.of(verb:noun:toolNoun:)` of Extras. The noun of the tool is `skills`. So the texts give `use`, `search`, `list`, `show`, `add`, `edit`, `trash`, `restore`, `enable`, `disable`, `tag`, `untag`, and keep the noun for another noun: `read resource`, `list resources`, `run script`, `empty trash`, `list diagnostics`.
   - One place makes each call text: `SkillCatalogText.call(op:…)` and its callers, `nextPageInstruction`, the `opString` uses in SkillFilesText, ListResource, SkillTrashListing, ShowSkill, SkillWriter, and others.
   - The tests that compare a call text follow.
2. `start` and `run` alone: check with a test what the resolver of the tool gives. The skills tool has `use skill` (verb `use`) and `run script` (verb `run`). The model form of `run script` is never short, because `script` is not the noun of the tool. So a one-word `run` or `start` should mean `use skill` by the family. If the resolver gives `run script` or refuses, tell Extras (the resolver is theirs) and the coordinator.

## Tests
- Each model text with an op names a value of the op choices.
- `{"op": "start", "id": …}` and `{"op": "run", "id": …}` load the skill.