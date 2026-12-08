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
position_column: todo
position_ordinal: '8980'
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