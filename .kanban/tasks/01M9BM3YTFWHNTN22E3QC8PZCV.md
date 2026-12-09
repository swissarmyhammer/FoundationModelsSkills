---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bmj56kfh791fy0rhygsfcy
  text: |-
    The form is ACCEPTED (Extras main 177138f, docs/SHARED-SURFACES.md "The two-part error", Extras card ^km5bttc):
    - `message` is for a PERSON: Apple style, contractions, and no names of an operation, tool, field or argument. Example: “review” is read-only, so it can’t be moved to the Trash.
    - `correction` is for the MODEL: it names the group field or the tool op to use next.
    - They go in `CodedError.message` and the new `CodedError.correction: String?` (default nil). GraphQL gives `extensions.correction`. The tool answer is one shared render `{"code","message","correction"}` of the same value, so each error is stated ONE time as a `CodedError`.
    WORK ON A BRANCH, and merge when the Extras part is on main. This is additive, and not a condition of step 5 or of the exposure release. The coded errors of ^8e7e1rn (Apple style) go with this branch; the finding texts of ^8e7e1rn can go to main alone.
  timestamp: 2026-12-08T20:12:16.979111+00:00
- actor: claude-code
  id: 01m9btx60fjhcrp3mb1pa9rwjj
  text: 'READY to start: `CodedError.correction` is in code on Extras main 9043a0e. `message` is the person text, and `correction` is the model text. GraphQL gives `extensions.correction`. The tool path renders `error.toolAnswer` (`{"code","message","correction"}`). `OperationError` is a `CodedError` now; its correction is the old text. Work on a branch, and merge when ready (the Extras part is on main, so it can merge after its review).'
  timestamp: 2026-12-08T22:03:09.711816+00:00
- actor: claude-code
  id: 01m9c7fwzjrgeqt51e6qgpp7rf
  text: |-
    Research (picked up on lane/two-part-errors, Extras 4aec169 with CodedError.correction and toolAnswer):
    - The writer refusals are `.corrective(String)` outcomes; the endpoint wraps each one as INVALID_SKILL (`SkillsGraphResolver.check`) with the corrective as the person message. UNEDITABLE_FILE alone is thrown (`UneditableSkillFile`) and routed by `SkillWriter.codedWriteError` (tool: `answeringCodedErrors` -> `correctiveText`; endpoint: `codingWriteErrors` -> `SkillsGraphError.coded`, which DROPS a correction).
    - Plan: one `SkillWriteError: CodedError` for every writer refusal (thrown, not returned); the tool gives `toolAnswer`, the endpoint gives the value as is. The endpoint prechecks that duplicate the writer (SKILL_EXISTS, SKILL_READ_ONLY, NOT_FOUND of a write, of the Trash) throw the same values. `SkillsGraphTrashError` goes; `SkillsGraphError` keeps only the endpoint-only errors (read-only layer name, resource/script refusals, unloaded restore), each two-part.
    - `correctiveText` ("CODE: message") is replaced by Extras `toolAnswer` (one form).
    - `UnusableSkillIDText` becomes a NOT_FOUND `CodedError`; `useSkill` of the endpoint gives the same value.
    - NOT changed (not errors; usage lines of a successful answer): ReadResource rest sentences, SkillTrashListing restore instruction. INVALID_CURSOR of SkillSearch is Extras PageError (already two-part).
  timestamp: 2026-12-09T01:43:05.970153+00:00
- actor: claude-code
  id: 01m9chg66t9gvfxqqnc5tfemxg
  text: |-
    ### The two-part errors (code | where | old text | new message (person) | new correction (model))
    | SKILL_EXISTS | SkillRefusal.skillExists (writer add; was SkillWriter existingFolderMessage + SkillsGraphError.skillExists) | "The skill `x` is already in the user layer. Use `edit` to change it, or `remove` and then `add`." / endpoint "...Use updateSkill to change it, or give another id." | There’s already a skill named “x” in the user layer. | The skill `x` is already in the user layer. Use `edit` to change it, or `trash` and then `add`. |
    | NOT_FOUND | SkillRefusal.notInLayer (was missingFolderMessage; endpoint GraphQLToolkitError.notFound) | "The skill `x` is not in the user layer. Use `add` to make it." / "...It is in the layer `user`. Give the layer `user`." | There’s no skill named “x”. / “x” isn’t in the project layer. | the old text; nil for a trash of a name that no layer holds |
    | SKILL_READ_ONLY (edit) | SkillRefusal.readOnly(.edit) (was :630 + SkillsGraphMutations :147) | "...To override it, use `add` with the name..." / "Only enabled, addTags and removeTags change it... use addSkill..." | “x” is read-only, so only its tags and whether it’s turned on can change. | The skill `x` is only in the read-only layer `defaults`. Only `enable`, `disable`, `tag`, `untag` change it, in the facts file of the user layer. To change more, use `add` with the name `x` and the layer `user` or `project`: that copy overrides it. |
    | SKILL_READ_ONLY (trash) | SkillRefusal.readOnly(.trash) (was SkillsGraphTrashError.skillReadOnly) | Trash.readOnlyCorrective | Trash.readOnlyMessage: “x” is read-only, so it can’t be moved to the Trash. | ...only in the read-only layer `defaults`. + Trash.readOnlyCorrective |
    | UNEDITABLE_FILE | SkillRefusal.uneditableFile (was UneditableSkillFile) | "UNEDITABLE_FILE: The `SKILL.md` of `x` did not change. <reason> Give the full text of the file with `content`..." | “x” can’t be changed here, because of how its SKILL.md frontmatter is written. | the old text |
    | SKILLS_UNAVAILABLE | SkillRefusal.noFactsFile (was missingFactsFileMessage; endpoint INVALID_SKILL) | "SKILLS_UNAVAILABLE: <shared text> To change the skill, use `add`..." | CatalogItemFacts.noFactsFileText (shared Extras text) | To change the skill, use `add` with the name `x` in a writable layer: that copy overrides it. |
    | NOT_FOUND | SkillRefusal.missingCopy / notInTrash (+Trash listTrashAdvice) | "The skill `x` is not in the Trash. Call `list` with the filter `is:trashed`..." | “x” isn’t in the Trash. / The Trash doesn’t have “x”, so nothing was deleted. | the old text |
    | SKILL_EXISTS | SkillRefusal.occupiedLayer (was SkillsGraphTrashError.skillExists) | "...thus the restore changed nothing..." | “x” wasn’t restored, because the user layer already has a skill with that name. | the old text |
    | INVALID_SKILL | SkillRefusal invalidName, missingLayer, fieldConflict, missingDescription, noChange, invalidFile, deniedPath, nestedTag, readOnlyTag, noIDs | the old correctives | an Apple-style person text each | the old text |
    | NOT_FOUND | UnusableSkillID (was UnusableSkillIDText; show skill "NOT_FOUND: ..."; endpoint useSkill GraphQLToolkitError) | "The skill id `x` is not currently usable. Closest usable ids: ... To find a skill, call..." | The skill “x” isn’t available. | the old text |
    | endpoint only | SkillsGraphError readOnlyLayer, invalidLayerName, unreadableFile, invalidScript, scriptRefused, unloadedRestore | old messages | Apple-style person texts | the old texts |
    | INVALID_*/PageError/SearchQueryError/TagEditError | tool answers | "CODE: message" (correctiveText) | Extras message | Extras correction (toolAnswer) |
    Not changed (successful-answer usage lines, not errors): ReadResource rest sentences, SkillTrashListing restore instruction; SkillSearch INVALID_CURSOR is Extras PageError.
  timestamp: 2026-12-09T04:38:01.178649+00:00
- actor: claude-code
  id: 01m9chg80x8c3tej9tbxmf6yh2
  text: |-
    ### implement — changed
    - evidence: commit 45baab3 on lane/two-part-errors (50 files); `/tmp/sah-build-remote swift test`: ✔ Test run with 1168 tests in 99 suites passed (RED first: TwoPartErrorTests 27 issues before the change).
    - notes: SKILLS_UNAVAILABLE is now a real endpoint code (was INVALID_SKILL with the code in the text); endpoint requested-layer edit/trash of a read-only-only skill now gives SKILL_READ_ONLY (writer refusal, same as the tool) instead of NOT_FOUND. Tool answers of coded errors are now the toolAnswer JSON, also for use skill / show skill / resource ops of an unusable id.
    - next: /review
  timestamp: 2026-12-09T04:38:03.037259+00:00
- actor: claude-code
  id: 01m9ckaxmnmc7z8b9r29v281p6
  text: |-
    ### implement — changed (review fixes)
    - evidence: commit bce7732 on lane/two-part-errors (11 files), all 9 review points; remote `swift test`: ✔ Test run with 1168 tests in 99 suites passed.
    - next: merge waits for the coordinator.
  timestamp: 2026-12-09T05:10:05.717199+00:00
position_column: doing
position_ordinal: '8280'
title: The errors that tell a model what to call next (two-part error)
---
## Context
Extras designs the two-part error: a code, a text for a person, and a correction for a model. These rows get their correction part when the form is on Extras main. Until then, each row stays as it is.

## The rows: each error whose one text tells a model what to call next
- `Registry/SkillWriter.swift:400`: UNEDITABLE_FILE, "Give the full text of the file with `content`…"
- `Registry/SkillWriter.swift:601`: "Use `edit` to change it, or `remove` and then `add`." MISFIT NOW: the noun has `trash`, not `remove`.
- `Registry/SkillWriter.swift:621`: "Use `add` to make it."
- `Registry/SkillWriter.swift:630`: "To override it, use `add` with the name … and the layer …"
- `Registry/SkillWriter+Facts.swift:204`: SKILLS_UNAVAILABLE, "To change the skill, use `add` with the name …"
- `Registry/SkillWriter+Trash.swift:525`: "Call `list skills` with the filter `is:trashed` to see the Trash."
- `GraphQL/SkillsGraphMutations.swift:147`: "To change more, use addSkill with the id …"
- `Search/SkillSearch.swift:28`: INVALID_CURSOR, "Search again with no cursor."
- `Operations/SkillTrashListing.swift:175`: "To put a skill back, call `restore skill` …"
- `Resources/ReadResource.swift:232` and `:236`: "call `read resource` again with start …"
- `Operations/UnusableSkillIDText`: NOT_FOUND, with the ids and the next call.

## What
- When the Extras form lands: give each row its code, its person's text (Apple style) and its correction for a model.
- Now: correct the `remove` of `SkillWriter.swift:601` to `trash` (a fault of today's names).