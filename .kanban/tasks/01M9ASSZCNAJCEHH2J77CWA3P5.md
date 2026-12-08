---
assignees:
- claude-code
depends_on:
- 01M9ASSDAES7BY6AYC7BZR51W4
position_column: todo
position_ordinal: '8680'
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