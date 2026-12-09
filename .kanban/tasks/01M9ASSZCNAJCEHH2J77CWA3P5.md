---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9d8nm4r5ftk4ejcvne5cnz5
  text: |-
    BEHAVIOUR COUNT (one behaviour = one test case, a test function times its arguments, that called one of the 12 operations through the tool, or whose preparation did):
    - BEFORE: 270
    - AFTER: 270 accounted = 106 kept through the endpoint field + 83 covered by an endpoint test that exists (named in the ledger) + 16 kept as tool tests (tool ops, or a tool call with no op) + 65 tool-only rules dropped (answer sentences of the 12, op spellings and verb aliases of the tool, `show` with no id, the layer words of the tool, the ignored-key note, the model list).

    Real behaviour (checked first): `SkillsCatalogTool.call` of a `.graphQL` op is refused by Extras with the corrective GRAPHQL_ONLY_OPERATION (no dispatch). `perform(_:)` and the command line still run the 12. Hanging tests found on the way (they wait for an event of a write that the tool now refuses): SkillsCatalogNoticeTests.oneWriteThroughTheTool…, SkillsCatalogToolEndpointTests.eachWriteThroughTheTool…, SkillEnablementWriteTests.disableSkillGivesAChangeEvent — each now writes through the endpoint.

    Ledger by file (cases → outcome):
    - SkillsCatalogNoticeTests: one write posts one notice (1) → endpoint addSkill.
    - SkillsCatalogToolEndpointTests: each write gives one change event (3) → endpoint addSkill/updateSkill/trashSkill.
    - SkillQueryTests: list halves of anEmptyPageNamesTheUnknownKeys (1), aWrongQueryAndAWrongCursorGiveACode (1), aPageSizeBelowOne… (1), aDeeplyNestedQuery… (2) → covered by the endpoint half of the same test.
    - SkillEnablementWriteTests: disable/enable turn off/on (2) covered updateSkillWritesEnabled; theAnswerIsOneSentence (2) dropped; editSkillWithEnabledDoesWhatEnableAndDisableDo (2) dropped; highest writable layer (1), repair invalid enabled (2), warning skill off/on (1), read-only keeps its file (2), change event (1) → endpoint; read-only through facts file (2) covered updateSkillWritesEnabledOfAReadOnlySkill; answer names facts file (2) dropped; missing skill (1) covered updateSkillOfAMissingSkillGivesNotFound.
    - SkillCatalogConformanceTests: theListsAreEqual (3) → endpoint theListGivesTheSkillsOfTheFilter; theFilterGivesTheSkillThatMatches (1) covered by it; showWithNoIDGivesTheList (3) dropped; theShownSkillsAreEqual (1) covered SkillsGraphTests.skillGivesOneSkillByItsID/skillGivesTheBody; unknown id (1) covered skillOfAMissingIDIsNull; theDiagnosticsAreEqual (1) covered theRootQueryGivesTheFindingOfASkillThatDoesNotLoad; theWritesLeaveTheSameFiles (11) → endpoint eachWriteChangesTheFiles(11); removal of a tag (1), add enabled false (1), add content+enabled (1) → endpoint.
    - SkillDiagnosticCodeTests: aTextThatDoesNotRenderGivesAFinding list line (3) → endpoint diagnostics; listDiagnosticsGivesOneLineForEachFinding (4) covered theRootQueryGivesTheFinding…(2), spellings/line format dropped; no finding (1) → endpoint theRootQueryGivesNoFindingOfACleanSkill; listSkillStillListsTheSkills (3) covered listSkillsIsAnAliasOfSkills.
    - ShowSkillTests: showSkillGivesEachFieldAndTheBody (5) → 1 endpoint theQueryGivesEachFieldAndTheBodyNotRendered + 4 spellings dropped; skill that is off (1) → endpoint; missing id (1) covered skillOfAMissingIDIsNull.
    - PageTests: showSkillWithNoIDGivesTheFirstPageOfTheList (1) dropped (the card's example).
    - SearchListPlainTextTests: list plain lines (1) dropped (content covered skillsGivesEachFieldOfASkill); filtered list no match (1) covered theListGivesTheSkillsOfTheFilter(missing).
    - MarketplaceProvenanceDisplayTests: no URL in a list row (1) → endpoint noSkillOfTheListShowsTheURLOfTheMarketplace.
    - SkillMarketplaceIDTests: showSkillGivesTheMarketplaceID (3) covered theEndpointGivesTheMarketplaceID(3).
    - HotReloadTests: list half of step 3 (1) → endpoint query skills.
    - SkillNounAliasTests: eachVerbReachesItsOperation: 12 tool cases kept; 34 cases of the 12 GraphQL-only ops dropped (GraphQL spellings covered eachAliasOfAQueryResolves, eachAliasOfAMutationResolves); aliases of layer/content (6) and of path (3) → endpoint.
    - SkillOperationsTests: list dispatch (1), canonical list entry (1), reversed list spelling (2) dropped; get alias (1) covered getSkillIsAnAliasOfSkill; trash (5)/add (3)/edit (2) spellings covered eachAliasOfTrashSkillMovesTheSkillToTheTrash, eachAliasOfAMutationResolves, the NOT_FOUND/SKILL_EXISTS mutation tests.
    - SkillTagTests: list halves (4) covered by the endpoint half; aTagWithOtherLetters list half (1) moved to the tool search.
    - SkillFrontmatterBytesTests: byte edits (2), enable byte edit (1), flow mapping (1+2) → endpoint (aFlowMappingGivesUneditableFile(3) also absorbs the old endpoint test (1)); wrong key note (1) dropped.
    - SkillWriteTemplateTests: wrong template (4), command and partial (2), other file (1) → endpoint; add wrong template (1) covered aMutationRefusesAWrongTemplate.
    - TwoPartErrorTests: tool = endpoint for the 11 rows of GraphQL-only ops (11) covered by theEndpointGivesTheCodeTheMessageAndTheCorrection (same rows; the use row stays a tool test); the restore row's preparation (1) → endpoint.
    - SkillTagWriteTests: 16 behaviours → endpoint (addTags/removeTags/enabled), 4 covered (marketplace tag, list tag (2), orphan in list diagnostics, disable marketplace), 4 dropped (answer of marketplace tag, call with no tag (2), label/unlabel), aTagFindsTheSkillInTheEndpoint preparation (6) → endpoint.
    - SkillWriteOperationsTests (44 cases): 16 → endpoint, 18 covered by SkillsGraphMutationTests (named per test), 9 dropped (answer sentences, layer words, schema layer text, no-field edit), 1 kept as tool test (a payload with no op does not empty the Trash).
    - SkillsCLITests: list round trip (1) kept, compared with perform(_:) (the CLI keeps list).
    - SandboxedModeTests: callEveryOp of the 2 no-process tests (2) → the 9 GraphQL-only calls go through the endpoint.
    - SkillsCatalogToolTests: eachOpThatAnAnswerNamesIsAnOpChoice list/show calls (2): show dropped, the paged list became a paged search.

    ### implement — changed
    - evidence: c85ecaf, 24 test files; full remote run after the commit: "Test run with 1109 tests in 100 suites passed"
    - next: review
  timestamp: 2026-12-09T11:22:56.536615+00:00
depends_on:
- 01M9ASSDAES7BY6AYC7BZR51W4
position_column: doing
position_ordinal: '8380'
title: 'Step 3: the tests of the 12 GraphQL-only operations go through the endpoint'
---
## Depends on
- The task "each skill operation states its exposure". After it, a tool call of `list skills`, `show skill`, `add skill`, `edit skill`, `trash`, `restore`, `empty trash`, `enable`, `disable`, `tag`, `untag` and `list diagnostics` is no longer in the model view.
- The coordinator's release of step 3.

## What
- Find each test that calls one of the 12 through the tool, for example `SkillTagTests`, `SkillFrontmatterBytesTests`, `PageTests` (the `list skills` pages, and `show skill` with no id), the trash tests, the enablement tests and `SkillFindAliasTests`.
- For each one, keep the behaviour that it proves, through the endpoint field. Remove a test that an endpoint test covers already.
- A tool-only rule goes, for example `show skill` with no id gives the first page: `show` and `list` are GraphQL only.
- `search skills` and `find skills` (an alias of search) stay tool tests.
- No behaviour is lost: count the behaviours before and after, and write the count on this card.

## Tests
- The full suite.

#tool-surface