---
position_column: todo
position_ordinal: '8180'
title: Limits with no source that cut what a model reads or kill a correct script
---
## Why

Rule of the user (2026-12-06): no limit, size, count or timeout without a named source: a real constraint, a measurement, or a decision of the user. A read-only audit of 2026-12-06 found the numbers below. Confirm each fact in the code first. For each number choose one: remove it; read it from the thing that owns the limit; or, if a limit must stay, say the source in the code and tell the caller when it applies. Do not replace a number with another number.

## What

- `Operations/SkillsTool.swift:27` `defaultCatalogCharacterLimit = 8_000` (a value borrowed from another product for a context that is not known): skills past it are not in the tool description, so a model does not know them. The host knows the context. Use `ModelTextBudget` of FoundationModelsExtras (origin 2afa570) where it applies, or take the value from the host.
- `Registry/SkillsRegistry.swift:1351` `menuDescriptionMaxLength = 200`: the model reads a cut description of each skill (the same number is in FoundationModelsAgents).
- `Resources/RunScript.swift:127` `defaultTimeoutSeconds = 60`: a script is killed and the model gets an error. `Render/RenderPipeline.swift:37` 30 s: a render command is killed.
- `Resources/ReadResource.swift:148,155` 500 lines and 1,000,000 bytes; `Resources/ListResource.swift:83` 100 rows; `Resources/RunScript.swift:237` and `Render/RenderPipeline.swift:52` 1 MiB of output (the oldest bytes go away).
- `Operations/SearchSkill.swift:96,186` 5 and 10,000: these go away with the search task ^tjbe5cx; do not change them here.
- Tests that wait a fixed time and then assert (they depend on the speed of the machine): `Tests/FoundationModelsSkillsTests/RunScriptTests.swift:383`, `ReloadTestSupport.swift:177`, `SkillsReloadFollowerTests.swift:32,37`, `ShellInjectionTests.swift:377`, `SkillsCatalogNoticeTests.swift:50`. Make each one wait for a signal.

## Done when

- No number of the list is in the code without a named source, no cut is silent, and no test of the list waits a fixed time. #no-made-up-limits