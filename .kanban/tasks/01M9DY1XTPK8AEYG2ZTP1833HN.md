---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9dyshyf7y2w3z08wptgezjj
  text: 'Research: SkillsGraph used `rules: Self.rules` in respond/subscribe and gave `nameRules`; SkillNounAliases set `table.arguments["Query.listResources"]` and `table.rootFields` (listFiles, readFile, discoverSkills, callSkill/invokeSkill). Both removed. Extras f602087: nameHints keys "Query."/"Mutation." mean the root fields of the GROUP in the composed schema (composedNameHints maps them to SkillsQuery/SkillsMutation), and the group''s field names are the standard names (list, show, search, trash, ...), not the package root names (skills, skill, trashSkill). So the package endpoint (API.respond(nameHints:)) and the group need their own keys: one map for each schema. NameMatcher.nearest already finds `skill` for `getSkill`, `changes` for `skillChanges`, `listResources` for `listFiles`, `readResource` for `readFile`, `searchSkills` for `discoverSkills`; it finds nothing for `name`→`id`, `limit`/`cursor`→`first`/`after`, `delete`/`remove`→`trash`, `get`→`show`. No other package on f602087 gives nameHints yet (no precedent to copy).'
  timestamp: 2026-12-09T17:49:34.031834+00:00
- actor: claude-code
  id: 01m9dzb8qm9mw8f99dmkhpqwpa
  text: 'Implementation landed (uncommitted, full run in progress). RED seen: skill(name:) correction had no "Did you mean" (["Query.skill has no argument \"name\". The arguments of Query.skill are: id."]); createSkill → nearest gave ["updateSkill","trashSkill","restoreSkill"]; removeSkill → ["restoreSkill","useSkill","updateSkill"]; deleteSkill → ["updateSkill","useSkill","restoreSkill"]; `name` in the 4 inputs → no offer. Nearest already offers the real name for listSkills, allSkills, getSkill, showSkill, discoverSkills, findSkills, listFiles, readFile, listDiagnostics, editSkill, callSkill, invokeSkill, skillId, skillChanges, skillsChanges. GREEN after hints. Side discovery: the locally pinned registry c4bcd92 ignores an open `(` at the end of a query, so SkillQueryTests.aWrongQueryAndAWrongCursorGiveACode ("(api") fails independent of this card; fixed as Rules e7115f7 did, with `api ) x`, in its own commit.'
  timestamp: 2026-12-09T17:59:14.420108+00:00
- actor: claude-code
  id: 01m9dzfkrbehk53ea1c5ratcb0
  text: |-
    REPORT (branch lane/strict-graphql, worktree FoundationModelsSkills-strict; not pushed, not merged)

    Commits: 1ddaa26 feat(graphql)!: no rewrite of a document; a wrong name fails with a correction; 6024729 test(search): a query error in the middle gives INVALID_QUERY (registry c4bcd92). Package.swift and Package.resolved untouched.

    Sources
    - GraphQL/SkillsGraph.swift: removed `static let rules` and `nameRules`; execute/subscribe pass `nameHints: Self.nameHints`. New `nameHints`, `idInputHints`, `idName`. Doc block: alias sentences removed; a "document is strict" item added.
    - GraphQL/SkillsGraphGroup.swift: `groupNameHints`, given as `nameHints:` of the catalog group.
    - GraphQL/SkillsGraphTrash.swift: comment (no removeSkill/deleteSkill alias; the correction names trashSkill).
    - Operations/SkillNounAliases.swift: removed `table.arguments["Query.listResources"]` and every `table.rootFields` line; verb aliases (discover, call, invoke) and parameter aliases of the tool op stay; docs rewritten.
    - docs/operations.md: "The other names of an operation" now tool-only; new "The names of the endpoint" (strict, correction example, hint table). README describes no rewrite: unchanged.

    Name hints (two maps, because Extras keys "Query."/"Mutation." mean the GROUP roots, whose names are list/show/trash..., not the package roots skills/skill/trashSkill)
    - Endpoint: Query.skill.name→id; AddSkillInput/UpdateSkillInput/TrashSkillInput/RestoreSkillInput.name→id (the id is the skill name, and Skill.name has the same value; nearest finds nothing for name→id); Mutation.createSkill→addSkill (nearest gave updateSkill, trashSkill, restoreSkill); Mutation.removeSkill and deleteSkill→trashSkill (nearest gave restoreSkill/useSkill/updateSkill; a skill has no remove).
    - Group: Query.get→show; Query.show.name→id; Mutation.create→add; Mutation.edit→update (edit is the tool verb; nearest finds nothing); Mutation.remove and delete→trash; the same four input hints (input types keep their names in the composed schema).
    - No hint (nearest already offers the real name, checked by test): getSkill, showSkill, listSkills, allSkills, discoverSkills, findSkills, listFiles, readFile, listDiagnostics, editSkill, callSkill, invokeSkill, skillId, skillChanges, skillsChanges. No hint for tool parameter aliases source/target/text/document/file or since/limit/cursor: the correction lists the real fields (checked by test).

    Tests
    - SkillsGraphTests: theEndpointConforms without probes; skillTakesNameAsAnAliasOfID → skillOfNameIsRefusedWithACorrectionThatNamesID (exact text: `Query.skill has no argument "name". Did you mean "id"? The arguments of Query.skill are: id.`; codes are 2× GRAPHQL_VALIDATION_FAILED, the second is the missing required id); getSkillIsAnAliasOfSkill and listSkillsIsAnAliasOfSkills dropped (in the refusal table of SkillNounAliasTests); changesProbe/changesAlias/cursor()/Reply.rewrites removed.
    - SkillNounAliasTests: the 6 endpoint alias tests (layer/content, path, query aliases, verb query aliases, callSkill/invokeSkill, id aliases, mutation aliases, changes aliases) → eachOtherNameOfARootFieldIsRefused (15 cases), eachOtherNameOfIDIsRefused (6), eachOtherNameOfAnInputFieldIsRefused (5, also no file written), eachOtherNameOfChangesIsRefused (2), sinceIsRefusedOnChanges. Tool tests stay.
    - SkillsGraphMutationTests: eachAliasOfTrashSkillMovesTheSkillToTheTrash → eachOtherNameOfTrashSkillIsRefusedAndTheSkillStays.
    - SkillsGraphGroupTests: + eachNameHintOfTheGroupGivesTheRealName (composedNameHints, 10 cases), + eachRootHintOfTheGroupNamesAFieldOfTheGroup.
    - SkillCatalogConformanceTests: no `rules:`; removeSkill write row dropped (refusal covered).
    - PageTests: page check on `skills` only (listSkills case dropped).
    - SkillDiagnosticCodeTests: listDiagnostics argument dropped.
    - SkillFindAliasTests: findSkillsGivesThePageOfSearchSkills dropped (refusal of findSkills in the table); tool find test stays.
    - SkillQueryTests (own commit): "(api" → "api ) x"; registry c4bcd92 (pinned locally) accepts an open "(" at the end, unrelated to this card.

    Full suite: "✔ Test run with 1107 tests in 100 suites passed" (was 1111): −1 getSkill alias, −1 listSkills alias, −1 findSkills page, −3 SkillNounAliasTests (8 alias tests → 5 refusal tests), +2 group hint tests. Build with tests: no warnings. Schema golden unchanged (hints do not change the SDL).
  timestamp: 2026-12-09T18:01:36.779301+00:00
- actor: claude-code
  id: 01m9dzfnceykmpzbxrt13pj0pg
  text: |-
    ### implement — changed
    - evidence: 1ddaa26, 6024729 on lane/strict-graphql; 14 files; `/tmp/sah-build-remote swift test` → 1107 tests in 100 suites passed; build-tests no warnings
    - next: review; merge only in the coordinator's window
  timestamp: 2026-12-09T18:01:38.446836+00:00
position_column: done
position_ordinal: fff380
title: 'Extras strict GraphQL: no document rewrite; refuse with a correction'
---
The user's "Refuse with a correction", on Extras branch `strict-graphql` f602087 (on Extras main 9fcac02). Extras removes the document rewrite: `GraphQLNameRules`, the `rules:` arguments, `NounAliasTable.rootFields`/`.arguments`, `extensions.rewrites`, `AMBIGUOUS_NAME`. A wrong name fails validation (`GRAPHQL_VALIDATION_FAILED`) with `extensions.correction`; a group can give `nameHints`.
Places on f78b46e: SkillsGraph.swift:70,136,274,295; SkillNounAliases.swift:42,51-55; tests SkillCatalogConformanceTests 38, SkillsGraphTests 65,70,199,224,235,280-286, and the tests that send `name` for `id` on purpose. List: /tmp/sah-shared/extras-strict-graphql-breaks.md.
Branch `lane/strict-graphql` in worktree ../FoundationModelsSkills-strict; merge only in the coordinator's window.