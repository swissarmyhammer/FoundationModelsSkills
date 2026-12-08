---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bmj6hencd0n6crwabdffa1
  text: 'Split by the two-part error (Extras 177138f): the FINDING texts (`SkillDiagnostic`: SkillValidator and SkillsRegistry) go to main with this card. The CODED ERRORS get their Apple-style `message` together with their `correction`, on the branch of ^qc8pzcv.'
  timestamp: 2026-12-08T20:12:18.350260+00:00
- actor: claude-code
  id: 01m9bnbw2nffhry0w9y3s8bnxn
  text: |-
    ### The table of the finding texts (old → new); the codes do not change
    | Code | File | Old | New |
    |---|---|---|---|
    | DECODE_FAILURE | SkillValidator.swift:139 | SKILL.md frontmatter did not decode: <reason> | The SKILL.md frontmatter can’t be read. <reason> |
    | MISMATCHED_NAME | SkillValidator.swift:317 | frontmatter name '<n>' <checks>; loaded under directory id '<id>' anyway. | The name “<n>” isn’t valid: it <check>, and it <check>. The skill loads as “<id>”, the name of its folder. |
    | (name checks) | SkillValidator.swift:286,298 | must be 1-64 characters / must equal its directory name | must be 1 to 64 characters / must match the name of its folder |
    | (length) | SkillValidator.swift:348 | <field> is N characters, exceeding the spec's L-character limit; kept as data. | The <field> is N characters long, which is more than the limit of L. It’s kept as data. |
    | (compatibility) | SkillValidator.swift:388 | compatibility is present but empty; kept as data. | The compatibility value is empty. It’s kept as data. |
    | (no description) | SkillValidator.swift:414 | description is missing or empty; excluded from the model-facing surface, kept user-invocable. | This skill has no description, so the model doesn’t see it. You can still use it yourself. |
    | (partial) | SkillValidator.swift:433 | 'partial: true' is retired; hidden from every surface. | “partial: true” is no longer supported, so this skill is hidden everywhere. |
    | (shadow) | SkillValidator.swift:456,478 | N lower-precedence layer directories also hold this id; the highest layer that holds a file gives it. <winner> `<path>` shadows `<id>` from marketplace `<m>`. | N folders in a lower layer also have a skill with this name. The skill in the highest layer is used. The local copy at <path> replaces the copy from the marketplace “<m>”. |
    | (long body) | SkillValidator.swift:520 | SKILL.md body is N lines, exceeding the spec's recommended L-line limit. | The SKILL.md body is N lines long, which is more than the recommended L. |
    | (unknown keys) | SkillValidator.swift:537 | unrecognized top-level frontmatter key(s): a, b. | The frontmatter has keys that aren’t recognized: a, b. |
    | (argument hint) | ParameterInference.swift:104 | argument-hint: has N token(s) but arguments: has M name(s); using arguments: for names/order, argument-hint: for placeholders by position where available. | The argument hint has N parts, but the arguments list has M names. The names and their order come from the arguments list, and the hint gives the placeholders where it can. |
    | FAILED_RENDER | SkillsRegistry.swift (text) | `<field>` does not render, and its raw text is used: <cause> | The <field> template can’t be rendered, so its raw text is used. <cause> |
    | FAILED_RENDER | SkillsRegistry.swift (body) | `body` does not render, and a call of the skill fails: <cause> | The body template can’t be rendered, so the skill won’t work when it’s used. <cause> |
    | FAILED_RENDER | SkillsRegistry.swift (preloaded body) | `body` does not render. The preload uses its raw text, and a call of the skill fails: <cause> | The body template can’t be rendered. Its raw text is preloaded, and the skill won’t work when it’s used. <cause> |
    Not changed here: IGNORED_FACTS_ENABLED is a shared text of Extras (rule (t), `CatalogItemFacts.ignoredEnabledDiagnostic`), so its style is the work of Extras. The <cause> of a render comes from Extras `TemplateEngineError`. The coded errors go with ^qc8pzcv.
  timestamp: 2026-12-08T20:26:19.605948+00:00
position_column: done
position_ordinal: ffe680
title: The texts that a person reads are in Apple's style
---
## Context
Decision of the user, 2026-12-08: a text that a person reads in the app is in Apple's style. ASD-STE100 stays for the documents, the comments, the cards and the commit messages. The example is Marketplaces 57148ab: no code marks, no field names, contractions ("can’t"), and a name in curly quotation marks (“kit”). The codes do not change, because a client matches on the code, never on the text. This may be merged after its review, with no wait for the user (coordinator).

## Scope
- The messages of the findings (`SkillDiagnostic`): `Validation/SkillValidator.swift` and the findings of `Registry/SkillsRegistry.swift` (FAILED_RENDER, INVALID_TAGS, IGNORED_FACTS_ENABLED, the load findings).
- The coded errors that the endpoint gives: `SkillsGraphError` (`GraphQL/SkillsGraphMutations.swift`), and the `SkillWriter` errors that reach the endpoint.
- NOT the texts that only a model reads, for example the tool correctives and the catalog line. Their form comes with the two-part error of Extras (card "The errors that tell a model what to call next").
- `AGENTS.md` states the exception, as Marketplaces did.

## What
1. A table of each old and new text, by code: file:line, old text, new text.
2. The change, with the tests that read a text.

## Tests
- The full suite. Each test that compares a text follows the table.