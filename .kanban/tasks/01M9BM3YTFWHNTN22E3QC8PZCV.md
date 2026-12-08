---
assignees:
- claude-code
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