---
assignees:
- claude-code
position_column: done
position_ordinal: fff780
title: 'A denial of the gate is final at the direct door: test that a denied document reaches no resolver'
---
Point 4 of /tmp/sah-shared/direct-endpoint-gate.md (the coordinator, 2026-12-09 22:15).

Code: `SkillsGraph.execute` (Sources/FoundationModelsSkills/GraphQL/SkillsGraph.swift) already returns `denial.responseJSON()` for each denial and never passes a denied document to `api.respond`. Check this again on Extras main d694dea (the gate gives the endpoint's own codes for a parse and a validation failure: GRAPHQL_PARSE_FAILED, GRAPHQL_VALIDATION_FAILED).

Do:
- One test: a document that the gate denies reaches no resolver (a count of resolver calls is 0). Cover UNKNOWN_CALLER and a validation failure at least.
- Answer the coordinator in one line with file and line.