---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m970ct797ymamczhk3xhgd3p
  text: |-
    ### implement — changed
    - evidence: `swift test`, 974 tests pass. The new tests failed before the change.
    - The coordinator changed the scope: the failure is a finding with the code `FAILED_RENDER` (`WARNING`), and not only a log record. The message names the text, the cause, and that the raw text is used.
    - The finding is for the `description`, each `metadata` value and a preloaded body. The check starts no command.
    - A preloaded body that does not render also gives one warning in the log, with the type of the error. A command that does not start shows only there.
    - A failed `description` or `metadata` value gives the finding and no log record, because each read of the catalog renders these texts again.
  timestamp: 2026-12-07T01:02:52.649289+00:00
position_column: done
position_ordinal: ffcb80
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