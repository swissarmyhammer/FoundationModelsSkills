---
assignees:
- claude-code
position_column: doing
position_ordinal: '8380'
title: 'Lane D: an event end or a named source for each time limit'
---
## What
Branch `lane/time-limits` (worktree, subagent). The seven `.timeLimit` traits of `RunScriptTests` (2), `ShellInjectionTests` (3), `EventBroadcasterTests` (1) and `SkillsCatalogToolEndpointTests` (1): each test ends on an event, or a limit stays only where the time is the subject, with a named source.

## Tests
- The four suites and the full suite pass; review before the push.