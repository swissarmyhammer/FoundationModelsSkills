---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bgdn16ft8hc0jbererbcy7
  text: |-
    CORRECTION (TestudoApp features/catalog-contract.md main bc63c4cd, rule 5 corrected; the user, 2026-12-08):
    - `.tool`: `use skill` (and `SandboxedUseSkill`) and `run script`. They have no GraphQL field: "a model does it, and the app never shows it". The group already has no field for them (`SkillsGraph.toolOnlyFields`).
    - `.both`: `search skills`, `list resources`, `read resource`.
    - `.graphQL`: the other 12.
    At step 3b, decide with the coordinator whether the root fields `useSkill` and `runScript` of the package endpoint go, because a `.tool` operation has no field.
  timestamp: 2026-12-08T18:59:55.046635+00:00
- actor: claude-code
  id: 01m9d879gtg9t2686fxb8pcxcs
  text: |-
    Implemented (commit 2f38aaf). Exposure statics on each hand-written OperationDefinition: `.tool` for UseSkill, SandboxedUseSkill (forwards UseSkill) and RunScript; `.both` for SearchSkill, ListResource, ReadResource; `.graphQL` for the other 12. Each states `statesExposure = true`. SkillsToolSchema fuses the model view (`operationTool.modelOperations`). Discovery: Extras `OperationTool.call` resolves only the model view and answers a `.graphQL` op with the corrective GRAPHQL_ONLY_OPERATION ("The operation `x` is in GraphQL only, in the group `skills`. Use the `graphql` tool."); `perform(_:)` still runs the full list. Extras' command line (AnyOperationTool) reads `modelOperations`, so the CLI would have lost the 12 operations: choice made — SkillCommand now wraps EACH operation (exposure `.both`, forwards isInferable/isReadOnly/facts) through a new `SkillsOperationEraser` seam on `SkillsTool.operations(for:erasing:)`, so `skills skill list/add/...` stay. Tests: SkillExposureTests (model view = 5 open / 4 sandboxed, field view = all but the tool-only, group check `diagnostics` == []), SkillsCatalogToolTests schema test now reads the model view.

    ### implement — changed
    - evidence: 2f38aaf; filter run SkillExposureTests|SkillsFieldMarkTests|SkillsGraphWorkTests|theGroupAndTheToolConform: 16 tests passed
    - next: review
  timestamp: 2026-12-09T11:15:06.906115+00:00
position_column: done
position_ordinal: ffed80
title: 'Step 3: each skill operation states its exposure'
---
## Depends on
- Extras step 1: the `exposure:` argument of `@Operation` and `OperationDescriptor.exposure`. The id is not known yet.
- The coordinator's release of step 3.

## What
Each `@Operation` of the tool `skills` states `exposure:`, from part 2 of Extras `docs/SHARED-SURFACES.md` (main 035050d) and TestudoApp `features/catalog-contract.md` (1e06c3fd):
- `.both` (5): `search skills`, `use skill` (and `SandboxedUseSkill`), `run script`, `list resources`, `read resource`.
- `.graphQL` (12): `list skills`, `show skill`, `add skill`, `edit skill`, `trash skill`, `restore skill`, `empty trash`, `enable skill`, `disable skill`, `tag skill`, `untag skill`, `list diagnostics`.

## Tests
- The model view of the tool has the 5 only, in each mode. The sandboxed mode has no `run script`.
- The group check gives no diagnostic for a missing exposure.

#tool-surface