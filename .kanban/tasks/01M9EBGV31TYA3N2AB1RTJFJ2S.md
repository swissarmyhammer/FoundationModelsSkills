---
assignees:
- claude-code
position_column: todo
position_ordinal: '8280'
title: State the capacity of each ChangeLog, with its reason (Extras changelog-capacity 044f7ef)
---
Ask of Extras (foundationmodelsextras-4c), 2026-12-09. Extras branch `changelog-capacity` 044f7ef removes the default 1024 of `ChangeLog.init(capacity:)` (no named source). Merge window from the coordinator.

Skills lines:
- Sources/FoundationModelsSkills/GraphQL/SkillsGraph.swift:188
- Sources/FoundationModelsSkills/Operations/SkillsTool.swift:84 (the `ChangeLog()` there)
- Tests/FoundationModelsSkillsTests/SkillsGraphChangesTests.swift:438

Do: state a capacity at each line, with its reason (a named source; no number without one). Build on 044f7ef with a local pin only; merge when Extras sends the window.