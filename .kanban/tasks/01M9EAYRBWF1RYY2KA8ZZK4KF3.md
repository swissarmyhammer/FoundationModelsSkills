---
assignees:
- claude-code
position_column: done
position_ordinal: fff680
title: Run the group check on Extras field-view-fields (d40bd70) and answer Extras
---
Ask of Extras (foundationmodelsextras-4c), card ^ewcqmbs of Extras, 2026-12-09. Order of the coordinator: after the security work (direct-door gate, required watch) and after ^0wxs7m5.

Extras branch `field-view-fields` d40bd70 adds a problem to the group check: an operation of the field view (`.graphQL`/`.both`) that no field of the group runs (no stated mark, no derived mark, no standard field) is a problem.

Do:
- Pin Extras d40bd70 in the local (git-ignored) Package.resolved only; the manifest stays on `branch: "main"`.
- Run `SkillCatalogConformanceTests.theGroupAndTheToolConform`.
- Send Extras the problems, or "none". For each problem: on a branch, give the operation a field with its mark, or state `exposure: .tool`.
- Pin Extras main again after.