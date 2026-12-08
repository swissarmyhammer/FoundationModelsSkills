---
assignees:
- claude-code
position_column: todo
position_ordinal: '8980'
title: One shared test fixture for a registry with a tool and an endpoint (review of 93fe8d3)
---
## Context
The review of 073b83d..93fe8d3 found that `SkillSearchFilterTests.Fixture` rebuilds a temp registry with skill files, a tool context and the endpoint lookup. `SkillTagTests.Fixture`, `SkillFindAliasTests.Fixture` and others do the same.

## What
- One shared test helper: a temp root with the skill files that a test gives (id, description suffix, extra frontmatter, body), the tool, the endpoint, `toolIDs(_:)`, `endpoint reply`, and `remove()`.
- `SkillSearchFilterTests`, `SkillTagTests` and `SkillFindAliasTests` use it.

## Tests
- The full suite; the same count of tests.