---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9astaksg3cd57ntcqz2kmkx
  text: |-
    ### split — the plan is accepted (Extras docs/SHARED-SURFACES.md 035050d, part 9)
    Split into 7 tasks #tool-surface: ^bzr51w4 exposure, ^r64ze7w field marks, ^8e57wjf the skills group, ^tmkqgaa EmptyTrashSkillsInput, ^jg9q9kq the group check, ^7cwa3p5 the tests of the 12 through the endpoint, ^dxrjvkv the generated model text and docs. Each one waits for Extras step 1 and the coordinator's release of step 3.
  timestamp: 2026-12-08T12:24:53.113884+00:00
position_column: todo
position_ordinal: '80'
title: The tool surface of 2026-12-08
---
## Context
Decision of the user, 2026-12-08: TestudoApp `features/catalog-contract.md` (main 1e06c3fd), the section "How a tool is offered to a model".
- Each operation declares its exposure one time: GraphQL, tool, or both, with no default.
- ONE mount gives a direct tool call, a `runCode` function and a `searchTools` entry.
- A model searches; the app lists and shows.
- Rule 5: each operation is also in the endpoint; a verb that runs work is a mutation.

HOLD: change no surface code until Extras and Multitool finish "The unified namespace" (Extras `docs/SHARED-SURFACES.md`) and the coordinator releases the move in steps.

## The operations of the tool `skills` (main dd75aaa) and their mark
Tool and GraphQL (5):
| Operation | GraphQL field today |
|---|---|
| `search skills` | `searchSkills` |
| `use skill` | `useSkill` (mutation) |
| `run script` | `runScript` (mutation; open mode only) |
| `list resources` | `listResources` |
| `read resource` | `readResource` |

GraphQL only (12):
| Operation | GraphQL field today |
|---|---|
| `list skills` | `skills` |
| `show skill` | `skill(id:)` |
| `add skill` | `addSkill` |
| `edit skill` | `updateSkill` |
| `trash skill` | `trashSkill` |
| `restore skill` | `restoreSkill` |
| `empty trash` | `emptyTrash` |
| `enable skill` | `updateSkill(enabled:)` |
| `disable skill` | `updateSkill(enabled:)` |
| `tag skill` | `updateSkill(addTags:)` |
| `untag skill` | `updateSkill(removeTags:)` |
| `list diagnostics` | `diagnostics` |

## The work, when the coordinator says go
1. Declare the exposure of each operation with the Extras API (not yet designed): the 5 above as both, the 12 as GraphQL only.
2. The tool `skills` gives only the 5. The model text of the tool (description, `op` choices, catalog line, aliases such as `find skills`) comes from the declarations. The 12 stay in the endpoint; no behaviour is lost.
3. Move the endpoint into the unified namespace, grouped by catalog (`skills { search … use … }`, `mutation { skills { trash(input:) } }`), and record the golden schema again after the design is final.
4. Tests:
   - The tool tests of the 12 GraphQL-only operations become endpoint tests, or the endpoint tests that exist already cover them.
   - The catalog conformance (`SkillCatalogConformanceTests`) follows the new Extras check.
   - The show/list first-page rule of the tool goes; `show` and `list` are GraphQL only.
5. Docs: `docs/operations.md`, README.

## Not affected
The stores, the behaviour, the codes, pages, filters, tags and the Trash behind the endpoint.