---
assignees:
- claude-code
position_column: todo
position_ordinal: '80'
title: Write a log record when the render of a skill text fails
---
## What

`SkillsRegistry` uses `try?` in two places, and gives the raw text when a render fails:

- `renderedMetadataText`: the `description` and the `metadata` values of a skill.
- `renderedBody(for:)`: the body of a skill with `preload: true`, which goes into the instructions of a session.

No log record and no diagnostic tells about the failure. Thus a model can get raw template text, and the operator cannot see why.

Keep the raw text as the answer, because a list and a session start must not fail. Write a warning with the registry logger. The record must have only the error type, and no content of a skill (see `TelemetryContentSafetyTests`).

## Tests

- A skill with a broken template in its description gives the raw text and one log record.
- A preloaded skill with a broken body gives the raw body and one log record.

## Source

Review of `SkillsRegistry.swift` on 2026-12-06, after ^tjbe5cx. The code is older than that task.