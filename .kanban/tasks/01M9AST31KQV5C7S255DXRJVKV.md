---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9db9f4h0nt0ydbj94vnks43
  text: |-
    Implemented (commit 4cfae0c).
    - Tool description: `SkillsTool.make` builds the endpoint first (descriptors from `SkillsTool.operationDescriptors(for:)`), takes `catalogGroup.toolGuidance(operations:)` and gives it to `SkillsToolDescription.make(catalog:characterLimit:groupGuidance:)`. The lines come after the three fixed lines (and after the purpose line when no skill is visible); the character limit counts the list only. Lines today: "Skills are managed through GraphQL, in the group skills." / "Queries: list, show, diagnostics. Mutations: add, update, trash, restore, emptyTrash." / "Example: { skills { list(first: 10) { items { id name } nextCursor } } }". `SkillsCatalogTool.init` now takes the endpoint itself (no closure).
    - The op choices are the model view (card ^bzr51w4).
    - Correctives: no corrective of the 5 tool operations named a GraphQL-only op (checked: `SkillCatalogText.listPage` "Call show…" is used by `list skills` only). The `SkillRefusal` corrections (reached by a model through the endpoint `extensions.correction`) named `edit`/`add`/`trash`/`list`/`enable`/… of the tool and `disable skill` (Extras `Trash.readOnlyCorrective`); each now names the group field with "in the group `skills`, through the `graphql` tool" (skillExists, notInLayer edit, uneditableFile, readOnlyTag, noFactsFile = the old missingFactsFile/readOnlyTag messages, list-Trash advice, readOnly edit/trash).
    - Choice: the answer texts of the 12 GraphQL-only operations (answer sentences, `list skills` next-page line, trash listing advice, op/parameter descriptions) are left as they are: a model can no longer reach them (the tool refuses the op, the endpoint returns objects); only the command line and `perform(_:)` show them.
    - "Goldens": the tool description has no golden file and no record env var; its expected texts are inline in SkillsToolDescriptionTests (header now has guidance lines) — updated. The schema golden did not change (no schema change).
    - Tests: SkillsCatalogToolTests.theDescriptionHasTheGuidanceOfTheGroup, TwoPartErrorTests.aCorrectionNamesTheGroupForAGraphQLOnlyStep (RED: 7 rows failed, then GREEN), eachOpThatAnAnswerNamesIsAnOpChoice now uses a paged search; SkillWriterTests read-only trash corrective.
    - Docs: operations.md: exposure paragraph, description example with the guidance lines, the tool table has the 5 tool operations, new section "The operations of the group `skills` only" with the group field of each of the 12, "A payload with no op" rewritten for the model view, two-part error paragraph. README follows.

    ### implement — changed
    - evidence: 4cfae0c; filter run (SkillsToolDescriptionTests, SkillsCatalogToolTests, TwoPartErrorTests, SkillWriterTests, SkillTagWriteTests): 143 tests passed
    - next: review
  timestamp: 2026-12-09T12:08:43.921480+00:00
- actor: claude-code
  id: 01m9dbjvk7aav2mmt6wdxvtgt0
  text: |-
    ### test — green
    - evidence: remote `swift test` at 4cfae0c (the whole step-3 exposure lane): "Test run with 1111 tests in 100 suites passed", EXIT 0, no issue, no warning. (1168 before the lane: the 12 GraphQL-only tool tests were moved or dropped per ^7cwa3p5, net −57 functions.)
    - next: review
  timestamp: 2026-12-09T12:13:51.591061+00:00
depends_on:
- 01M9ASSDAES7BY6AYC7BZR51W4
- 01M9ASSNPXD47KBNNRX8E57WJF
position_column: doing
position_ordinal: '8480'
title: 'Step 3: the model text of the tool skills is generated; the docs follow'
---
## Depends on
- Extras step 1: `toolGuidance` and `mapLine`.
- The tasks "each skill operation states its exposure" and "the skills group".
- The coordinator's release of step 3.

## What
- The description of the tool `skills` and its `op` choices come from the model view and `toolGuidance`. Part 8 of the design: no package writes this text by hand.
- Remove the hand-written lines about the GraphQL-only operations:
  - `SkillsTool.description`;
  - the operation descriptions that name `edit skill` or `add` in a corrective, for example `missingFactsFileMessage` and `readOnlyTagMessage`. Check that each corrective names a path that a model can still take.
- Record the goldens of the tool description again.
- `docs/operations.md`: the table of the tool has the 5 operations, and the endpoint section has the group `skills`. The README follows.

## Tests
- The tool description golden.
- Each corrective of the 5 tool operations names a valid next step.

#tool-surface