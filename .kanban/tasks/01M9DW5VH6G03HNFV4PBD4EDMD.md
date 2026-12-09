---
assignees:
- claude-code
position_column: done
position_ordinal: fff280
title: 'Extras step 4: PlainTextMarker states its exposure; the catalog test is the group check only; statesExposure goes'
---
Extras 95c33da (branch `step4`; /tmp/sah-shared/extras-step4-breaks.md): `OperationDefinition.exposure` has no default and `statesExposure` is no longer a requirement.
- `PlainTextMarker<Target>` (Operations/PlainTextOperations.swift:210) states `static var exposure: Exposure { Target.exposure }`.
- SkillCatalogConformanceTests.swift:37 uses the removed `GraphQLCatalogConformance.problems(tool:endpoint:...)`: keep only the group check.
- Remove each `static let statesExposure = true` and SkillCommand.swift:51.
Branch `lane/extras-step4`; merge only in the coordinator's window.