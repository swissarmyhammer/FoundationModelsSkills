---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99gvah1wat5ym0pnym5gp5t
  text: |-
    ### done — 44451de on main (1033 tests pass; review b15b1ab..44451de: 0 findings)
    - Event ends: RunScriptTests (a cancel test waits on a pipe that only the kill ends; the start-failure timeout of 1 s is gone), EventBroadcasterTests (a published value proves the stream is finished), SkillsCatalogToolEndpointTests (the trait goes; each wait is the next event).
    - Limit kept with a named source: three ShellInjectionTests, where the time is the subject: `commandTimeLimit` (1 minute, the smallest unit of the trait), and `endlessCommandSeconds` is derived from it.
    - The lane worktree is removed after the merge.
  timestamp: 2026-12-08T00:28:54.177016+00:00
position_column: done
position_ordinal: ffd980
title: 'Lane D: an event end or a named source for each time limit'
---
## What
Branch `lane/time-limits` (worktree, subagent). The seven `.timeLimit` traits of `RunScriptTests` (2), `ShellInjectionTests` (3), `EventBroadcasterTests` (1) and `SkillsCatalogToolEndpointTests` (1): each test ends on an event, or a limit stays only where the time is the subject, with a named source.

## Tests
- The four suites and the full suite pass; review before the push.