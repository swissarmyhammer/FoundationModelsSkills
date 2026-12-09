---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bsfegxca39zgq6zm4d6ajz
  text: |-
    Extras (9f0582a and later): a ONE-word op goes through the verb families when it names exactly one operation. In the skills tool, `run` alone resolves to `run script` (its own verb wins), and `start` alone is AMBIGUOUS (`use skill` and `run script`), so it is refused. `run skill` and `start skill` resolve to `use skill`. The way to give one-word `start` to `use skill` is a verb alias in the noun table of Skills (start → use, for the noun skill); the decision is Skills'.
    RECOMMENDATION (15 minute rule, after I tell the coordinator): `start` → `use` for the noun skill (a model loads a skill far more often than it runs a script; `run script` always needs `path`). One-word `run` stays `run script`, by the Extras rule that its own verb wins. A model that sends `run` with only an id gets the corrective of `run script`, which asks for `path`. Test both.
  timestamp: 2026-12-08T21:38:11.101374+00:00
- actor: claude-code
  id: 01m9bspckffky1hdzqa0epne3p
  text: 'SUPERSEDED (coordinator decision, Extras main 1fa4cfb): a one-word op prefers the operations on the noun of the tool. In the skills tool, `use`, `run` and `start` ALL resolve to `use skill`, with NO alias in Skills. `run script` needs its noun. `read` and `script` still find `read resource` and `run script`. Named change: `run` alone moved from `run script` to `use skill`. So point 2 of this card is only TESTS at the pin of 1fa4cfb: `{"op":"start","id":…}` and `{"op":"run","id":…}` load the skill. Check that no Skills test sends `run` alone to mean `run script`.'
  timestamp: 2026-12-08T21:41:58.511255+00:00
- actor: claude-code
  id: 01m9bw8cd266my8tnsccsjnnpj
  text: 'Research (implement): the op enum of the tool is `ModelOperationName.of(descriptors:inTool:)` (Extras), with no collision in this tool, thus `of(verb:noun:toolNoun:)` per operation gives the same op. `ListResource.noun` is `resource`, so its model op is `list resource` (not `list resources`). Model texts that name an op: the `opString` sites in SkillCatalogText, SkillFilesText, ListResource, ReadResource, SkillTrashListing, ShowSkill, ListSkill, ListDiagnostics, SearchSkill, TrashSkill (sentence), RestoreSkill (trashID text), SkillWriter, SkillWriter+Trash; and hand-written long ops in operation/parameter texts: TrashSkill, DisableSkill, SkillTaggingSupport, SkillWriteSupport (layer guide, content), RunScript (not-under-scripts corrective), SkillsToolDescription (not-listed note), SkillsGraphSchema (useSkill description). The only golden is Tests/Fixtures/skills.graphql (GRAPHQL_GOLDEN_RECORD). No test sends a one-word `run` to mean `run script`. Comment on `useVerbAliases` in SkillNounAliases says `run` is the verb of `run script`: stale after Extras 1fa4cfb.'
  timestamp: 2026-12-08T22:26:45.282253+00:00
- actor: claude-code
  id: 01m9c10ngw0c5knbmbezxpep4x
  text: 'Discovery: one-word `start`/`run` DID load the skill in the dispatch, but the answer came back as a JSON string. `PlainTextOperations` resolves each payload again on a matcher tool named `plain-text-operations`, and the resolver reads the tool name as the tool noun. With that name, no operation is "on the noun of the tool", so `run` matched `run script` and `start` matched nothing. Fix: the matcher now has the name of the fused tool (`PlainTextOperations.init(mirroring:inTool:resolver:)`). Implementation: `OperationDefinition.modelOp` (internal, OperationSupport.swift) = `ModelOperationName.of(verb:noun:toolNoun: SkillsTool.toolName).op`; each model text uses it, including the hand-written op names in the operation and parameter texts and the useSkill description of the GraphQL schema (golden re-recorded: one line). Tests: eachOpThatAnAnswerNamesIsAnOpChoice (RED: `search skills`, `use skill`, `list skills`), aOneWordVerbOfTheUseFamilyLoadsTheSkill(start/run/use) (RED: JSON-quoted answer). No test sent one-word `run` to mean `run script`.'
  timestamp: 2026-12-08T23:49:55.356808+00:00
- actor: claude-code
  id: 01m9c10q2c0n9abdammjx2ebx6
  text: |-
    ### implement — changed
    - evidence: 36 files (24 Sources, 10 Tests, Tests/Fixtures/skills.graphql, docs/operations.md, README.md). The remote queue gave status 73, so the full suite ran through `/tmp/sah-build swift test`: 1159 tests in 97 suites passed, no warning of ours.
    - next: review. Not committed.
  timestamp: 2026-12-08T23:49:56.940014+00:00
- actor: claude-code
  id: 01m9d5yscg3e7cqx6pyhwez2f8
  text: '### done: merged in 5f071cc (each model text names the short op form; start, run and use load a skill; the plain-text matcher has the name of the tool), with the review corrections bbfa695 and 702570a.'
  timestamp: 2026-12-09T10:35:31.088636+00:00
position_column: done
position_ordinal: ffec80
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