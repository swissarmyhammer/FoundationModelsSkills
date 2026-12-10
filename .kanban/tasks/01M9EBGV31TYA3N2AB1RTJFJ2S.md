---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9ed4d7bs1rwd5jp609wn99n
  text: |-
    Picked up. Scope changed by the coordinator (2026-12-09): Extras `changelog-capacity` head 96eb07d removes the default of `ChangeLog.init(capacity:)`; Skills replaces `ChangeLog<ChangedIDs>` with `KeyedChangeLog<ChangedIDs, String>` (key = skill id), so no capacity number is needed.

    Research:
    - Package.resolved (root and IntegrationTests, git-ignored) pins foundationmodelsextras at 96eb07d1e013427226b34be83eac8f67fca694b0 with branch "main" (a branch name other than the manifest's could make SwiftPM resolve again). Package.swift stays on `branch: "main"`.
    - KeyedChangeLog keeps the newest change of each key; a change with more keys stays while it is the newest change of one of them. `append(_:key:relatedKeys:)`, `cursor(for:) throws`, `changes(after:for:limitedTo:)`. The `.trusted` cursor is the `<epoch>:<sequence>` text of ChangeLogCursor, and only the `.restricted` seal can throw. Refusals: a cursor that does not open, of another log, after the newest change, or before a dropped history.
    - `SkillChangeFeed.changes` never gives an event with no id (it gives nil), so each event has a first id for `key:`.
    - `IDChange(cursor:at:ids:)` maps a `KeyedChangeLogEntry<ChangedIDs, String>`.
    - Golden SDL: Tests/Fixtures/skills.graphql holds the description of `changes`.
    - No doc names a capacity of the skills change log; docs/operations.md lists RESYNC_REQUIRED only.
  timestamp: 2026-12-09T22:00:09.707176+00:00
- actor: claude-code
  id: 01m9edej9ssqsnwdb6s2cm84jq
  text: |-
    Implementation landed (not committed).

    - The endpoint now makes its own `KeyedChangeLog<ChangedIDs, String>` in `SkillsGraph.init(context:descriptors:)`. The `changeLog:` parameter is gone from both internal inits, because no caller needs to inject a log: the only reason was a test that needed a small buffer. `SkillsGraph.init(registry:)` (public) now holds the body of the old internal convenience init.
    - `SkillChangeFeed` appends each event with `key:` = the first id and `relatedKeys:` = the other ids (added, then changed, then removed). The doc says that an event means "read these skills again" and that a removal is the newest change of its id.
    - `SkillsGraphResolver` uses the audience `.trusted`, because each viewer sees each skill. Decision on `cursor(for:)`: `Query.cursor` is `async throws` and gives the error to the caller as the error of the field. Only the seal of a restricted cursor can fail, so the endpoint does not expect it. The field never gives a cursor in its place, because a wrong cursor makes the client miss changes.
    - The subscription maps `KeyedChangeLogEntry` with `IDChange(cursor:at:ids:)`. The `changes` description (and the golden Tests/Fixtures/skills.graphql) now says that a change means "read its skills again" and that a client that is behind gets the newest change of each skill.
    - TDD: RED was observed with a temporary `ChangeLog(capacity: 1024)` (the old default): the far-behind reader got `added charlie` first. Then GREEN.
    - One thing did not work as a pin: the branch name "changelog-capacity" in Package.resolved does not match the manifest's `branch: "main"`, which can make SwiftPM resolve again. So the pin is branch "main" at revision 96eb07d.

    ### implement — changed
    - evidence: 6 files — Sources/FoundationModelsSkills/GraphQL/{SkillChangeFeed,SkillsGraph,SkillsGraphSchema}.swift, Sources/FoundationModelsSkills/Operations/SkillsTool.swift, Tests/FoundationModelsSkillsTests/SkillsGraphChangesTests.swift, Tests/Fixtures/skills.graphql. `swift test`: 1108 tests in 101 suites passed, no ✘. IntegrationTests `swift build --build-tests` passed. The one warning is the SwiftPM `missing creator` line of the mlx bundle, which was there before.
    - next: /review
  timestamp: 2026-12-09T22:05:42.585432+00:00
position_column: done
position_ordinal: fff880
title: State the capacity of each ChangeLog, with its reason (Extras changelog-capacity 044f7ef)
---
Ask of Extras (foundationmodelsextras-4c), 2026-12-09. Extras branch `changelog-capacity` 044f7ef removes the default 1024 of `ChangeLog.init(capacity:)` (no named source). Merge window from the coordinator.

Skills lines:
- Sources/FoundationModelsSkills/GraphQL/SkillsGraph.swift:188
- Sources/FoundationModelsSkills/Operations/SkillsTool.swift:84 (the `ChangeLog()` there)
- Tests/FoundationModelsSkillsTests/SkillsGraphChangesTests.swift:438

Do: state a capacity at each line, with its reason (a named source; no number without one). Build on 044f7ef with a local pin only; merge when Extras sends the window.