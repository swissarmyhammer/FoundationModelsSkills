---
comments:
- actor: claude-code
  id: 01m967282zgnz8ckke4dfnrajg
  text: |-
    ### Additions from the TestudoApp coordinator (2026-12-06)
    - [ ] The add accepts `enabled` too: in `add skill` and in `AddSkillInput`, with the default true. `SkillWriteFields` already has `enabled`. `SkillWriter.add(name:fields:layer:)` does not write it yet, and `SkillFileText.make` has no parameter for it. `content` together with `enabled` stays a refused call.
    - [ ] The conformance check asks for the op `list skills`. The tool has `list skill` today, and it accepts the two numbers.
    - [ ] `filter` of `list skill` can stay when the query `skills` gets the same argument. If not, write it in the alias table as a known difference.

    Do not start this task before the message of the coordinator.
  timestamp: 2026-12-06T17:40:11.999710+00:00
- actor: claude-code
  id: 01m967d1savx4g2g9g1aej06ws
  text: |-
    ### Addition from the TestudoApp coordinator (2026-12-06): unknown error texts
    - [ ] Check that no error of the `skills` endpoint sends the text of an unknown error to an external client. Such a text can hold an absolute path. The new `marketplaces` endpoint gives a fixed code and a fixed message for this case.
    - Where to look: `addSkill`, `updateSkill` and `removeSkill` throw the errors of the file system and of the YAML emitter as they are. These mutations refuse an external client first, thus check also the queries and the subscription.
    - The old marketplace fields of the `skills` endpoint have this defect. They go away in ^rdnt73m.
  timestamp: 2026-12-06T17:46:05.994238+00:00
- actor: claude-code
  id: 01m96n5z9vzgfxhkfjr59f0geq
  text: |-
    ### implement, test, review (2026-12-06)
    - The conformance check of Extras passes for the noun `skill`, with no name of one side only. `SkillCatalogConformanceTests` has also the tests that compare the tool and the endpoint for each catalog operation.
    - The op is `list skills`; `list skill` stays valid. The command line of `SkillsCLI` keeps `skill list` (`ListSkillCommand`). A host that gives `SkillsCatalogTool.operationTool` to its own `OperationCLIDriver` gets `skills list`.
    - `show skills` with no `id` gives the list. An unknown id gives `NOT_FOUND: …` in the tool and null in the query.
    - `add skill` and `addSkill` take `enabled`. The query `skills` takes `filter`, with the same match as the tool.
    - Unknown error texts: the resolvers of the queries cannot throw, the subscription gives only `RESYNC_REQUIRED`, and each mutation refuses an external client before its work. Thus an external client gets no text of an unknown error from the skill fields. The old marketplace fields stay on `main` until the push of ^rdnt73m.
    - evidence: 999 tests in 81 suites pass.
    - review: 2 findings. The repeated write of `enabled` is corrected. The shared layer snapshot is not applied: the other folder reads of the tests scan source files and make no snapshot.
    - This task does not need ^anc1dn7 and ^rdnt73m, which wait on the local branch `marketplace-removal`.
  timestamp: 2026-12-06T21:46:54.139774+00:00
depends_on:
- 01M95X0CHY7ZFG9EEVAANC1DN7
- 01M95X0D2G8X07HKADRRDNT73M
- 01M95X0DNRQN2MKQ3ST73YM7JM
- 01M95X0EGDVPKTREG5GRGR5BKS
- 01M95X0F9DNE1100SM2VBX24MK
- 01M95X0G1RE0MGAT22QR2Y0YBC
position_column: done
position_ordinal: ffc580
title: Conformance of the `skills` tool and endpoint
---
- [ ] Do this task after FoundationModelsExtras has the conformance checks.
- [ ] The conformance checks pass for the noun `skill`.
- [ ] One test for each catalog operation: the tool and the endpoint give the same answer for the same input.
- [ ] The error codes are `NOT_FOUND`, `SKILL_EXISTS`, `SKILL_READ_ONLY`, `INVALID_SKILL`, `EXTERNAL_CLIENT_READ_ONLY`.
- [ ] The schema fixture is current, and the docs list each operation, field, alias and code.

## Context

This task is one part of one piece of work on eight packages: the model tool and the GraphQL endpoint of each catalog noun get one shape, and the marketplaces get their own package. The full design is in the TestudoApp repository: `features/catalog-contract.md` and `features/decisions.md` (D249, D250, D251). The contract below is a copy. Build exactly these names, so each package agrees with the others. If the contract and this task do not agree, or the contract does not cover a case, stop and ask the TestudoApp coordinator; do not select a name of your own.

The tool is in `Sources/FoundationModelsSkills/Operations` (`SkillsTool`, `AddSkill`, `EditSkill`, `RemoveSkill`, `MarketplaceOperations`). The endpoint is in `Sources/FoundationModelsSkills/GraphQL` (`SkillsGraph`, `SkillsGraphSchema`, `SkillsGraphMutations`, `SkillsGraphMarketplaces`).

### The rules

1. The tool and the endpoint of one noun have the same parameter names and the same aliases.
2. A package writes the names and the aliases of a noun one time, in one table that the operation resolver and `GraphQLNameRules` both read (EXTRAS-13).
3. When a name changes, the old name stays as an alias on the two sides. No caller breaks (D86).
4. The contract is for the catalog. An operation that runs work (`start agent`, `send agent`, `use skill`, `run script`) stays only in the tool.

### The operations of the tool

In the table, `<noun>` is the singular and `<nouns>` is the plural. Each operation accepts the two numbers.

| Operation | Aliases of the verb | Parameters |
|---|---|---|
| `list <nouns>` | `all` | none |
| `show <noun>` | `get` | `id` |
| `add <noun>` | `create`, `new` | `id`, `layer`, the fields of the noun, `content` |
| `edit <noun>` | `update`, `change` | `id`, `layer`, the fields of the noun, `content`, `path` |
| `remove <noun>` | `delete`, `rm`, `del` | `id`, `layer` |
| `enable <noun>` | none | `id` |
| `disable <noun>` | none | `id` |
| `list diagnostics` | `all` | none |

### The fields of the endpoint

| Root | Field | Aliases |
|---|---|---|
| Query | `<nouns>` | `list<Nouns>`, `all<Nouns>` |
| Query | `<noun>(id:)` | `get<Noun>`, `show<Noun>` |
| Query | `diagnostics` | `listDiagnostics` |
| Query | `cursor` | none |
| Mutation | `add<Noun>(input:)` | `create<Noun>` |
| Mutation | `update<Noun>(input:)` | `edit<Noun>` |
| Mutation | `remove<Noun>(input:)` | `delete<Noun>` |
| Subscription | `changes(after:)` | `<noun>Changes`, `<nouns>Changes`; `since` for `after` |

- Enable and disable are `enabled` in the input of `update<Noun>`. There is no separate mutation.
- The subscription gives the shared `IDChange` type: `cursor`, `at`, `added`, `changed`, `removed`. A cursor that cannot resume gives `RESYNC_REQUIRED`.
- Each mutation refuses a viewer with the trust `external` with `EXTERNAL_CLIENT_READ_ONLY`.

### The parameters

These names are the same in an operation, in an argument and in an input field.

| Name | Meaning | Aliases |
|---|---|---|
| `id` | The key of the item. | `name`, `<noun>Name`, `<noun>Id`, `<noun>ID`; `path` is the key of a file, with `id` as an alias |
| `layer` | The layer to read or write. | `source`, `target` |
| `enabled` | False for an item that is off. | none |
| `description` | The description of the item. | `sentence` for a rule |
| `body` | The Markdown body of the file of the item. | none |
| `content` | The full text of the file of the item. It is used in place of the separate fields. | `text` |
| `path` | Another file of the folder of the item, relative to that folder. | `document`, `file` |

- The values of `layer` are upper case in the endpoint and lower case in the tool, and the tool accepts the two: `USER`, `PROJECT`, and for a read also `DEFAULTS`, `MARKETPLACE` and `BUILT_IN`. A rule has also `FOLDER` and `AGENT`; `everywhere` is an alias of `USER`.
- A write with no `layer` writes `USER`.

### The state operations

A noun whose items come from a remote source has state operations. Today only `marketplace` has them. They are not catalog operations, and they are in the tool and in the endpoint.

| Operation of the tool | Aliases of the verb | Parameters | Mutation of the endpoint | Aliases |
|---|---|---|---|---|
| `check <nouns>` | `status` | `id` (optional: all the items when absent) | `check<Nouns>(input:)` | `<noun>Status` |
| `sync <noun>` | `refresh`, `pull` | `id` (optional), `force` | `sync<Noun>(input:)` | `refresh<Noun>` |
| `pin <noun>` | none | `id`, `sha` | `pin<Noun>(input:)` | none |
| `unpin <noun>` | none | `id` | `unpin<Noun>(input:)` | none |

- `update` is not an alias of `sync`: it is the alias of `edit`.
- Each item has the state fields `currentSha`, `latestSha`, `pinnedSha`, `syncedAt` and `syncError`. Each one is null when it is not known.
- `check` reads the remote and gives the items with a new `latestSha`. It installs nothing. `sync` installs the newest snapshot.
- A sync that ends gives one change in `changes(after:)`, with the id in `changed`.
- Each of the four mutations refuses an external client. A child agent run can `check`, but cannot `sync`, `pin` or `unpin` (D193).

### The content of a marketplace

A marketplace item has the fields `skills`, `agents` and `profiles`: the ids of the items that it gives. `show marketplace` gives the same three lists.

### The item

Each item has these fields: `id`, `name`, `description`, `body`, `path`, `layer { name root }`, `enabled` and `diagnostics`. A noun adds its own fields.

An item that comes from a marketplace has `marketplaceId`, the id of that marketplace; it is null for a local item. The older `marketplace` fields of `Agent` and `Skill` stay as they are.

Not each field applies to each noun:

| Noun | `layer` | `enabled` | `diagnostics` |
|---|---|---|---|
| `agent`, `skill`, `rule` | yes | yes | yes |
| `marketplace` | no: the list is one setting | yes | yes |
| `profile` | yes | no | yes |
| `file` | no | no | no |

A noun gives no operation and no field for a column that says no, and the conformance check knows this table.

The payload of `remove<Noun>` has `id`, `layer`, and the item that applies after the remove, or null.

### The diagnostics

One type, from the GraphQL toolkit of Extras: `code` (UPPER_SNAKE), `severity`, `id` (the id of the item, or null), `path` and `message`. The severity is `ERROR` (the item does not load), `WARNING` or `ADVISORY`.

### The error codes

`NOT_FOUND`, `<NOUN>_EXISTS`, `<NOUN>_READ_ONLY`, `INVALID_<NOUN>`, `EXTERNAL_CLIENT_READ_ONLY` and `RESYNC_REQUIRED`. A noun adds a code only for a failure that these codes do not cover.

### The order of the work

One package at a time, in the dependency order:

1. FoundationModelsExtras: the one alias table, the shared diagnostic type and the conformance checks.
2. FoundationModelsMarketplaces: the new package, the engine, the profile layer, the `marketplaces` endpoint and the `marketplaces` tool, with the state operations.
3. FoundationModelsSkills.
4. FoundationModelsAgents.
5. FoundationModelsRules.
6. FoundationModelsMultitool.
7. FoundationModelsACPAgent.
8. TestudoApp.
9. FoundationModelsExtras again: remove the `Marketplace` targets and libgit2.

#tool-consistency