# FoundationModelsSkills

[![CI](https://github.com/swissarmyhammer/FoundationModelsSkills/actions/workflows/ci.yml/badge.svg)](https://github.com/swissarmyhammer/FoundationModelsSkills/actions/workflows/ci.yml)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-orange.svg)
![Platform: macOS 27+](https://img.shields.io/badge/platform-macOS%2027%2B-lightgrey.svg)

An [agentskills.io](https://agentskills.io)-style skill library for
[FoundationModels](https://developer.apple.com/documentation/foundationmodels):
find, search, and run `SKILL.md` files from a layered dotfolder stack.

A skill is a directory that holds a `SKILL.md` file — YAML frontmatter and a
Markdown body. `SkillsRegistry` finds skills across an ordered set of layer
roots, and renders each body through a three-pass
pipeline (`$`-argument substitution, `` !`shell` `` injection, Stencil
templating). One fused tool then shows that catalog to a model, to a `/command`
menu, and to a CLI through the same rendering path.

The unit of override is the file. More than one layer can hold the same skill
id, and the skill you get is the combined view of those layer directories: for
each path, the copy in the highest layer that holds it wins, and a file that
only a lower layer holds stays visible. Thus a project layer can override the
`SKILL.md` of a skill, or add one reference file to it, and keep each other
file of the lower layers. `DiscoveredSkill.contributingDirectories` names every
layer directory of an id, lowest precedence first.

The Stencil pass of the pipeline can put a file of the skill into the body.
Write `{% include "references/house-style.md" %}` in `SKILL.md`, and the render
puts the winning copy of that file in place of the tag. An include searches the
files of the skill first, and then the `_partials/` folders. The name of a file
of the skill must be relative, must hold a minimum of one `/`, must not be
`SKILL.md`, and must not hold `..` or a hidden component (a component that
starts with `.`). Thus a bare partial name such as `"header"` always finds the
`_partials/` copy. The search reads only the layer directories in the partial
scope of the layer that won the skill. The included file renders as a partial
does: the same variables, the same trust and the same limits. To include text
with no template change, put it in `{% raw %}` in that file.

```swift
import FoundationModels
import FoundationModelsSkills

// The host selects the layer roots. The usual way is a "skills" dotfolder stack:
let stack = DotfolderStack(
    name: "skills",
    workingDirectory: projectDirectory,
    defaultsDirectory: shippedSkillsURL,
    userDirectory: userConfigURL)
// `.open` runs shell injection and scripts. An App Sandbox host gives `.sandboxed`.
// The host gives its one `DotfolderWatchService`, so that one stream watches each package.
let registry = SkillsRegistry(stack: stack, mode: .open, watch: .service(hostWatchService))

// One fused tool for the full catalog: search, list, use, resources, scripts.
// The model you supply runs the selection tier. Nothing is hardcoded.
let skillsTool = try await SkillsTool.make(registry: registry, model: SystemLanguageModel.default)

// A lean root session: one tool and the preloaded bodies. Other bodies load on use.
// A body renders its shell commands, thus the render is async: read it first.
let preloaded = await registry.preloadedBodies()
let session = LanguageModelSession(
    tools: [skillsTool],
    instructions: Instructions {
        "You use the skills tool to search and run skills from the local library."
        preloaded
    })
```

`SkillsTool.make` gives a `SkillsCatalogTool`, which conforms to the
FoundationModels `Tool` protocol — it goes into any standard session with no
adapter. The selection tier runs on the model you pass: any FoundationModels
`LanguageModel`, for example `SystemLanguageModel.default` or a `PooledModel`
of FoundationModelsExtras. This package makes no model of its own. Omit the
`model:` argument and each search uses keyword retrieval, with no model at all.
The optional `embedder:` argument takes any `PooledEmbedding`, for example a
`PooledEmbedder`, and adds the cosine signal to the keyword rank.

The tool shows the catalog to the model before it plans. Its description lists
each visible skill with its description, and tells the model to load each skill
that helps with any part of the task with `{"op": "use", "id": "<id>"}`. The
`op` choices of the schema are the short model form of each tool operation:
`use` for `use skill`, and `read resource` for an operation on another noun.
Each text that the model reads names an operation in this form. A model sees
five operations in the tool: `search skills`, `use skill`, `list resource`,
`read resource` and `run script`. The other operations are in the GraphQL group
`skills` only, and the description names that group with lines that
FoundationModelsExtras makes. The `id` field of its
schema is a plain string. The description and the schema are fixed when the
tool is made. A skill that a hot reload adds is found by `search skills` and
loads with `use skill` in the same session. The next session gets it in the
description. An unknown id gets a corrective that names the closest usable ids
and the call `{"op": "search", "query": "<the kind of work>"}`. The list has no
limit, unless the host gives one with `catalogCharacterLimit`. See
[`docs/operations.md`](docs/operations.md).

`search skills` and the `searchSkills` query of the endpoint use the one search
of FoundationModelsMetadataRegistry. The `filter` of a list, and of a search, has
the same syntax, but it only tests each skill and does not rank. A skill gives its frontmatter to
that package, thus a query can use its tags, its dates and its own keys. See [`docs/operations.md`](docs/operations.md#the-search).

Each list and each search gives pages of 10 with a cursor: `limit` and `cursor`
in the tool, `first` and `after` in the endpoint. A caller can ask for a larger
page. See [`docs/operations.md`](docs/operations.md#the-pages).

`show skill` gives the fields and the source text of one skill, also one that is
off. It does not load the skill.

`list skills`, `show skill`, `list diagnostics` and the writes below are in the
GraphQL group `skills` only: a model reaches them through the `graphql` tool,
and the command line has them too. See
[`docs/operations.md`](docs/operations.md#the-operations-of-the-group-skills-only).

The model can also write skills, through the group. `add skill` makes a new skill from the full
text of its `SKILL.md`, `edit skill` writes one file of a skill,
`trash skill` moves a skill folder to the Trash of its layer, `restore skill`
puts it back, and `empty trash` deletes it for good. `enable skill` and `disable skill` turn a
skill on and off, and `tag skill` and `untag skill` change its tags; for a
marketplace skill they write the facts file of the user layer. The first three have the optional `layer`
option: `user` (the user folder, for all projects) or `project` (the `.skills`
folder of this project). A call with no `layer` writes `user`. After each
write the registry reloads, thus `use skill` of a new skill works in the same
session. The `defaults` and `marketplace` layers are read-only. See
[`docs/operations.md`](docs/operations.md#write-a-skill).

The `skills` GraphQL endpoint gives a client the same skill changes as
mutations. The `skills` tool has no marketplace operation: the `marketplaces`
GraphQL group of FoundationModelsMarketplaces has them. See
[`docs/operations.md`](docs/operations.md#change-the-marketplace-list).

For each prompt, the selection tier makes a new `LanguageModelSession` on the
model, and the guided generation of that session holds the answer to the
`{"ids": [...]}` shape. The tier drops an id that is not a candidate. If the
selection answer does not decode, or the model throws, the search gives the
keyword rank, and the `skills` call does not fail.

[`Examples/skills-demo`](Examples/skills-demo) is the compiled, always-current
version of that example. `swift build` builds it with the library, and the
tests run it as a subprocess.

## Tool modes

Each `SkillsRegistry` and each `SkillsToolContext` takes a `mode:` of type
`ToolMode` (from FoundationModelsExtras), with no default:

- `.open`: the tool has all the operations, and a body runs its
  `` !`command` `` and ` ```! ` shell injection.
- `.sandboxed`: no operation starts a process. The tool has no `run script`
  operation, and a body keeps each shell injection as text.

`SkillsToolContext` calls `mode.validate(probe:)`. Thus `.open` in a process
that the App Sandbox holds fails when the tool is made, with
`ToolModeError.openModeInSandbox`.

## Install

macOS 27 or later. The package is not on a registry, thus add it as a git
dependency:

```swift
.package(url: "git@github.com:swissarmyhammer/FoundationModelsSkills.git", branch: "main")
```

## Migration: `SkillsTool.make` takes a model, not a session

`SkillsTool.make(registry:session:)` is removed. Give a FoundationModels
`LanguageModel` to `SkillsTool.make(registry:model:)`. `SelectionSessionRequest`
is removed, and the `embedder:` argument takes a `PooledEmbedding` in place of
a `TextEmbedding`.

```swift
// Before:
SkillsTool.make(registry: registry, session: { request in
    LanguageModelSession(model: .default, instructions: request.instructions)
})

// After:
SkillsTool.make(registry: registry, model: SystemLanguageModel.default)
```

## Documentation

- [`docs/operations.md`](docs/operations.md) — the operations, verb
  aliases, and the visibility table.
- [`docs/marketplaces.md`](docs/marketplaces.md) — remote skill marketplaces
  (implemented in FoundationModelsMarketplaces): the sources, the layer order, the
  cache, the checks and the updates, and host control.
- [`docs/security.md`](docs/security.md) — security posture, context
  compaction, and platform limits. Read this before you load skill directories
  that you do not control.
- [`Examples/skill-library`](Examples/skill-library) — a three-layer fixture
  stack that uses each templating and visibility feature one time. The unit
  tests and the demo load these same directories, thus the documented behavior
  is the tested behavior.

[`docs/development.md`](docs/development.md) records the known deviations and
the development rules, for anyone changing this package.
