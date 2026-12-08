---
assignees:
- claude-code
position_column: todo
position_ordinal: '8880'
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