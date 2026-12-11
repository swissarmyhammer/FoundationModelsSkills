# Operations

The `skills` tool is one fused tool with several operations. The schema is a
flat union: an `op` discriminator plus every field as an optional. The `id`
field is a plain string. An invalid input does not throw. The tool returns a
corrective message that tells the model how to correct the call.

Each operation states its exposure (FoundationModelsExtras
`docs/SHARED-SURFACES.md`, "The unified namespace", part 1). A model sees only
the tool operations: `search skills`, `use skill`, `list resource`,
`read resource` and `run script`. `use skill` and `run script` are in the tool
only (`.tool`): a model does that work, and the app never shows it. `search
skills`, `list resource` and `read resource` are in the tool and in the
GraphQL group `skills` (`.both`). The other 12 operations are in the group
`skills` only (`.graphQL`): a model reaches them through the `graphql` tool. A
call of one of them through the tool gets the corrective
`GRAPHQL_ONLY_OPERATION`, which names the group. See
[The operations of the group `skills` only](#the-operations-of-the-group-skills-only).

## The tool description and the `id` field

A model reads the name, the description, and the schema of a tool before it
plans. Thus `SkillsTool.make` puts the catalog in the description. It reads
`registry.metadata()` one time, keeps the skills that the visibility
predicate accepts, and keeps the catalog order.

The description has three fixed lines, the guidance lines of the group
`skills`, then one line for each skill. The first line tells what a skill is.
The second line is the use rule. The third line tells the model that a skill
can have files, and that `read resource` reads one with a path relative to the
skill. FoundationModelsExtras makes the guidance lines from the group and the
operations of the tool (`GraphQLCatalogGroup.toolGuidance(operations:)`): they
name the group, the standard operations that a model reaches only through
GraphQL, and one example. No package writes them by hand:

```text
Skills are procedures for kinds of work. Each one tells you how to do the work and which tools to use.
Read the skills below before you start. If a skill helps with any part of your task, load it now: call this tool with {"op": "use", "id": "<id>"}. Load each skill that helps. More than one can apply. The answer is the text of the skill. Do the work the way it says. Read this list again when the work changes.
A skill can have files, such as references/guide.md. To read one, call the `skills` tool with {"op": "read resource", "id": "<id>", "path": "<path relative to the skill>"}. The answer of `use` lists the files of the skill.
Skills are managed through GraphQL, in the group skills.
Queries: list, show, diagnostics. Mutations: add, update, trash, restore, emptyTrash.
Example: { skills { list(first: 10) { items { id name } nextCursor } } }

- explore: Understand how unfamiliar code works before planning or changing it.
- code-context: Find symbols, callers, and the blast radius of a change.
```

The list has no limit by default: each skill shows with its full description.
A host that knows the context of its model can give a limit, in characters,
with `catalogCharacterLimit`. The three fixed lines and the guidance lines do
not count against it and are never cut. With a limit, the tool tries these steps in order, and stops at
the first one that fits:

1. Each skill with its full description.
2. Each description shortened to one length, the longest one that makes the
   list fit. A shortened description ends with `…`.
3. The ids only, on one comma-separated line.
4. As many ids as fit, then the line
   ``<N> more skills are not listed. Find them with `search`.``

When no skill is visible, the description is `Skills are procedures for kinds
of work.`, the guidance lines, and the line `No skills are installed now.`

The `id` field of the schema is a plain string for every catalog, and is not
an enum of the visible ids. The description of the `id` field
says that the id is the name of the folder. The schema root has no description, thus the catalog is not in the
prompt two times. The live registry checks the id at
call time. An id that is not usable gets a corrective that names the closest
usable ids and the `search skills` call. See
[The `use skill` answer](#the-use-skill-answer).

### Hot reload

A tool description and a schema are fixed when a session is made. A hot
reload does not rebuild the tool, thus the schema stays the same for the
whole session:

- `search skills`, and the query `skills` of the group, find a skill that a
  hot reload adds.
- `use skill` loads that skill in the same session, because the `id` field is
  a plain string and the operation reads the live registry.
- The description of the tool does not show that skill. The next session gets
  a new tool, thus the skill is in its description.

## The operations

`search skills`, `list skills`, `show skill`, `list resource`, `read resource`
and `list diagnostics` have the read-only mark: a call changes nothing that the
user, another session or a later call can see. `use skill` has it only when
the tool mode is `.sandboxed`. In the `.open` mode, the load of a
skill runs the shell commands of its body, and the description says so. The first sentence of the
description of each operation with no mark names its worst effect.

The tool operations: a model sees each one in the tool.

| op | parameters | behavior |
|---|---|---|
| `search skills` | `query` (req), `filter?`, `limit?`, `cursor?` | Finds the skills for the kind of work that the model will do next. A `filter` keeps only the skills that pass it, with the syntax of the `filter` of `list skills`. Search by the kind of work, not by the topic of the task. The answer is plain text: one line for each match of the model-visible catalog, in rank order, and the instruction that names the exact `use skill` call. See [The `search skills` and `list skills` answers](#the-search-skills-and-list-skills-answers). |
| `use skill` | `id` (req), `arguments?` | Loads the instructions of a skill for the model to follow: renders the pipeline with `arguments`. The answer is the rendered body as plain text. When the skill has files other than `SKILL.md`, the list of the files and the calls that read them follow the body. An unknown or hidden `id` returns a corrective sentence that names the closest usable ids and the `search skills` call. See [The `use skill` answer](#the-use-skill-answer). |
| `list resource` | `id` (req), `limit?`, `cursor?` | Lists one page of the files of the combined view of the skill, except `SKILL.md`, sorted by path. `total` gives the count of all the files, and `nextCursor` gives the next page. See [The pages](#the-pages). |
| `read resource` | `id` (req), `path` (req), `start?`, `end?` | Returns the winning copy of a file verbatim, from the line `start` to the line `end`. With no `start` and no `end` it returns the whole file. When the result does not fit in the context of the model, the content ends with a mark that gives the `start` of the next call, and `end` is the last full line. The tool never renders the file. `totalLines` is exact. See [development.md](development.md) for the rules of the cut. `path` is relative to the skill directory. The tool also accepts an absolute path in a layer directory of the skill, and the result gives the relative path; each other absolute path is refused. A file that is not UTF-8 text is binary, and a binary file gives its absolute path and its size, not its content: the result has `binary: true`, `absolutePath` (the winning copy) and `byteSize`, and `start`, `end` and `totalLines` are `0`. Give that absolute path to a different tool, or to `read resource` again. A text read gives `binary: false`. |
| `run script` | `id` (req), `path` (req, in `scripts/`), `arguments?`, `timeout?` | Runs the winning copy of the file directly, in the layer directory that gave the winning copy. The file must have the executable bit and a shebang. Three gates apply: the tool mode, the skill's `allowed-tools: Script(<glob>)` grant, and the host trust posture. The process runs in its own process group. There is no timeout unless the call gives `timeout`, in seconds. The timeout, and a cancel of the call, send `SIGKILL` to the group. The result has each line of the output. When the output does not fit in the context of the model, it ends with a mark that names a temporary file with the full output. The host removes that file with its output folder, or the release of the tool deletes it (see [security.md](security.md)). The call ends when the script ends: a process that the script left in the background continues, and its later output is not in the result. The tool also accepts an absolute path in a layer directory of the skill, and the result gives the relative path; each other absolute path is refused. The tool mode gate applies before the path check. The tool has this operation only in the `.open` tool mode. |

### The operations of the group `skills` only

These operations are in the GraphQL group `skills` only (`.graphQL`). A model
reaches each one through the `graphql` tool, at the field of the group in the
second column, for example `{ skills { list(first: 10) { items { id name } } } }`.
The field marks of the group name each operation with its facts, thus a rule
on an operation stops the field. The command line has each operation too, and
a host can run one with `perform(_:)`; the answers below are the plain-text
answers of those two paths.

| op | field of the group | parameters | behavior |
|---|---|---|---|
| `list skills` | `skills.list` | `filter?`, `limit?`, `cursor?` | Lists one page of the skills with their descriptions: the model-visible catalog, in catalog order. With a `filter`, it gives only the skills that pass it, in the same order. The answer is the same plain lines and the same instruction as `search skills`. The filter `is:trashed` lists the Trash. See [The pages](#the-pages) and [The Trash](#the-trash). |
| `show skill` | `skills.show` | `id` | Gives the fields of one skill as plain text, one line each: `id`, `name`, `description`, `path`, `layer` (the name and the root folder), `enabled` and `diagnostics`. The body follows after an empty line. The body is the text of the `SKILL.md`, not rendered, thus no shell command runs. It also shows a skill that is off, and a skill that the model surface hides. An unknown `id` returns the same `NOT_FOUND` tool answer as `use skill`; the query `skill(id:)` gives null. With no `id`, the shared tool of FoundationModelsExtras gives the first page of `list skills` in its place; a blank `id` is an error. `get skill` is the same operation. |
| `add skill` | `skills.add` | `id` (req), `description?`, `body?`, `content?` (the full `SKILL.md`), `enabled?` (default true), `layer?` | Needs `description` or `content`. Makes the folder `<id>/` and its `SKILL.md` in one writable layer. The layer must not hold the folder yet. The `SKILL.md` must load with no warning and no skip, and the syntax of its templates must be correct. The answer is one plain-text sentence that names the skill, the layer and the path of the file. After the write, `use skill` of the new id gives its body in the same session. See [Write a skill](#write-a-skill). |
| `edit skill` | `skills.update` | `id` (req), `path?` (default `SKILL.md`), `description?`, `body?`, `content?`, `enabled?`, `addTags?`, `removeTags?`, `layer?` | Changes the description, the body, `enabled` or the tags, and keeps the other keys of the frontmatter. `enabled` does what `enable skill` and `disable skill` do, and `addTags` and `removeTags` do what `tag skill` and `untag skill` do, in the same write. The fields are the fields of the `input` of `updateSkill`. With `content`, writes the full text of one file of the skill folder of one writable layer. The layer must hold the folder. `path` uses the path rules of `read resource`, but it must be relative. A write of `SKILL.md` must load with no warning and no skip, and the syntax of its templates must be correct. The answer is one plain-text sentence that names the skill, the layer and the path of the file. |
| `trash skill` | `skills.trash` | `id` (req), `layer?` | Moves the folder of the skill, with all its files, to the Trash of its writable layer, with one rename. It deletes nothing. A copy in another layer stays, and a copy in a lower layer then applies. The answer is one plain-text sentence that names the skill, the layer, the path in the Trash and the trash id, and the layer of the copy that applies now. A skill that only a read-only layer holds cannot go to the Trash: the correction names `enabled: false` of `update` in the group `skills`, through the `graphql` tool. See [The Trash](#the-trash). |
| `restore skill` | `skills.restore` | `id` (req), `trashID?`, `layer?` | Puts a trashed copy of the skill back in its layer. With no `trashID`, it puts back the newest copy; with no `layer`, it reads the Trash of each writable layer. A live skill with the same id in the layer of the copy refuses the restore, and nothing changes. The answer is one plain-text sentence that names the skill, the layer and the path, and the trash ids of the copies that stay in the Trash. |
| `empty trash` | `skills.emptyTrash` | `ids?`, `layer?` | Deletes skills in the Trash for good. It is the only operation that deletes a skill. The id of a skill deletes each of its trashed copies, and a trash id deletes one copy; with no `ids`, it deletes each trashed skill. With no `layer`, it empties the Trash of each writable layer. The answer gives the count, and the id, the layer and the trash id of each deleted copy. A folder of the Trash that is not a readable skill goes too, and the count has it. A call with no `op` never runs it. |
| `enable skill` | `enabled` of `skills.update` | `id` (req) | Turns a skill on: writes `enabled: true` into its `SKILL.md`, in the writable layer of the highest precedence that holds the skill. A read-only skill (only in a `defaults` or a `marketplace` layer) gets the value in the facts file of the user layer instead. See [Tags and the facts file](#tags-and-the-facts-file). The answer is one plain-text sentence that names the skill, the layer and the path of the file. |
| `disable skill` | `enabled` of `skills.update` | `id` (req) | Turns a skill off: writes `enabled: false`, with the same rules as `enable skill`. The files stay, and no model surface shows the skill. |
| `tag skill` | `addTags` of `skills.update` | `id` (req), `tags` (req) | Adds tags to a skill, with the same rule of storage as `enable skill`: the top-level `tags` key of the `SKILL.md` of a writable skill, or the facts file for a read-only skill. A tag that the skill has in another spelling does not come again. The answer is one plain-text sentence that names the skill, the layer and the path of the file. |
| `untag skill` | `removeTags` of `skills.update` | `id` (req), `tags` (req) | Removes tags from a skill, with the same rules as `tag skill`. A tag of the skill goes also when the call gives it in another spelling, from the file and from the facts entry. A tag of the file of a read-only skill cannot be removed: the whole call is refused. |
| `list diagnostics` | `skills.diagnostics` | `limit?`, `cursor?` | Lists one page of the findings of the load of the skills, one line each: the severity, the code, the id of the skill, the path of its `SKILL.md`, and the message. A skill that does not load is in the list too. See [The diagnostics](#the-diagnostics). |

### The other names of an operation

The tool reads the alias table of the noun `skill` (`NounAliasTable.skill`).
The names come from the catalog contract of `FoundationModelsExtras`.

| name | other names in the tool |
|---|---|
| `search skills`, `searchSkills` | `find`, `discover` |
| `list skills`, `skills` | `all` |
| `use skill`, `useSkill(input:)` | `call`, `invoke` |
| `run script`, `runScript(input:)` | — |
| `show skill`, `skill(id:)` | `get` |
| `list resource`, `listResources(id:first:after:)` | — |
| `read resource`, `readResource(id:path:start:end:)` | — |
| `add skill`, `addSkill` | `create`, `new` |
| `edit skill`, `updateSkill` | `update`, `change` |
| `trash skill`, `trashSkill` | `remove`, `delete`, `rm`, `del` |
| `restore skill`, `restoreSkill` | `untrash`, `putBack` |
| `empty trash`, `emptyTrash` | — |
| `enable skill`, `disable skill`; `enabled` in `updateSkill` | — |
| `tag skill`, `untag skill`; `addTags` and `removeTags` in `updateSkill` | `label`, `unlabel` |
| `list diagnostics`, `diagnostics` | `all` |

The parameters of the tool have other names: `name`, `skillName`, `skillId`
and `skillID` for `id`; `source` and `target` for `layer`; `text` for
`content`; and `document` and `file` for `path`. In a search, `text` and `q`
are other names of `query`, and the tool also accepts `first` for `limit` and
`after` for `cursor`. Each operation accepts `skill` and `skills`. `filter` of
`list skills`, `description`, `body` and `enabled` have no other name.

### The names of the endpoint

A GraphQL document is strict. The `skills` endpoint and the group `skills`
take only the names of their schema, and they rewrite no name. A wrong field,
argument or `input` field fails validation with the code
`GRAPHQL_VALIDATION_FAILED`. The `message` of the error is for a person. The
`extensions.correction` of the error is for a model: it states the wrong
name, asks "Did you mean" with the nearest real names, and lists the real
names of that position. For example, `{ skill(name: "review") { id } }` gives
this correction:

```
Query.skill has no argument "name". Did you mean "id"? The arguments of Query.skill are: id.
```

A name hint gives the real name of a wrong name that is too far by spelling
for the nearest search. A hint only adds text to the correction: the wrong
name still fails. The endpoint (`SkillsGraph.nameHints`) and the group
(`GraphQLCatalogGroup.nameHints` of `SkillsGraph.catalogGroup`) each have
hints in the names of their own schema:

| wrong name | real name in the endpoint | real name in the group |
|---|---|---|
| `name` for the id of one skill | `skill(id:)` | `show(id:)` |
| `name` in the input of `add`, `update`, `trash` and `restore` | `id` | `id` |
| `createSkill`; `create` in the group | `addSkill` | `add` |
| `deleteSkill`, `removeSkill`; `delete`, `remove` in the group | `trashSkill` | `trash` |
| `edit` in the group | — | `update` |
| `get` in the group | — | `show` |

The nearest search finds the real name of each other wrong name that the
endpoint once took, for example `skill` for `getSkill`, `updateSkill` for
`editSkill`, `useSkill` for `callSkill`, and `listResources` for `listFiles`.
The other names of the parameters of the tool, for example `source` for
`layer` or `text` for `content`, get no hint: the correction lists the real
fields.

The list of the tool has only the skills that the model can see. The query
`skills` gives also the skills that are off or hidden. The same `filter` finds
the same skills on the two sides.

`listResources` and `readResource` give the rows and the content of
`list resource` and `read resource`, with the same names of the fields. They
read the files of each skill that `skill(id:)` gives, also a skill that is off.
The endpoint does not cut a page or a file for the context of a model.

`useSkill(input:)` and `runScript(input:)` run the work of `use skill` and
`run script` of the tool, in the context of the tool: the same mode, the same
skills that the model can use, and the three gates of a script. They are
mutations: in the open mode the render of a body runs its shell commands, and a
script can do anything. Thus each one declares each fact of
`OperationFact` for the deny rules. The schema has `runScript` only in the open mode.
The field marks of the endpoint name the operation of each root field, with its
facts; a host calls `GraphQLGate.check` before it runs a call. The schema is
version 4. Version 3: the lists are pages, and the four fields of the files
and the work are new. Version 4: `Skill.tags`, and `addTags` and `removeTags`
of `updateSkill`, are new.

### The search

`search skills` and `searchSkills(query:filter:first:after:)` use one search: the
search of FoundationModelsMetadataRegistry. That package has the query syntax,
and this package has no syntax of its own. The description of each `query` and
`filter` has a summary of the syntax.

A `filter` of a list has the same syntax, but it is a test and not a search. A
skill is in the list only when it has each word and passes each term of the
filter. The order of the list does not change.

A skill gives this metadata to the search:

- Each key of the frontmatter, as it is. A key in the `metadata` map has the
  name `metadata.<key>`.
- `name` (the id), `description`, and `tags`. The tags are the effective tags:
  the top-level `tags` and the `tags` of the `metadata` map together, and the
  tags of the facts file. Thus `#tag` finds a tag that `tag skill` gave.
- `created` and `updated`. When the frontmatter does not have them, they are
  the dates of the `SKILL.md` file.
- `layer` and `enabled`, and a reference to the marketplace of the skill.

The rules of a search:

- `unknownKeys` has the keys of the query that no skill has. The tool writes
  them when the page is empty.
- A search finds the skills that the registry has at the time of the call. It
  does not wait for the embed of a new skill.
- A search reads the id and the metadata of a skill, its description, and its
  body as it is in the file. It renders no body, thus it starts no command.
- A snippet of the endpoint is the sentence of the description and the body
  that has the most different words of the query.
- The `SkillSearchPage` of the endpoint has `items`, `rows`, `nextCursor`,
  `unknownKeys` and `total`. `rows` has one `SearchRow` of
  FoundationModelsExtras for each item, in the same order, for the unified
  search of the app. The `noun` of a row is `skill`, the singular noun, and its `title` is the
  `name` key of the skill, which is its id.

In the tool, a wrong search gives the tool answer of the same coded error as
the endpoint (see [The two-part error](#the-two-part-error)).

### The pages

`search skills`, `list skills`, `list resource` and `list diagnostics` of the
tool, and the queries `skills`, `searchSkills`, `listResources` and
`diagnostics` of the endpoint, give pages. The page types and the
cursor come from FoundationModelsExtras, thus each noun of the family pages in
the same way.

- The default page size is 10 (a decision of the user). In the tool, `limit`
  is optional; in the endpoint, `first` is optional. A caller can give a larger
  size: there is no maximum, and no size is clamped.
- A size below 1 gives `INVALID_PAGE_SIZE`: "The page size must be 1 or more.
  Leave it out to get 10."
- The tool writes the cursor of the next page in the last line of the answer.
  `list resource` and the endpoint give it in `nextCursor`, which is null on
  the last page. In the endpoint, `skills` gives a `SkillPage` with `items`
  and `nextCursor`.
- The cursor of a list names the last item of the page by its id. The next
  page starts after that item. A cursor that is not a cursor of the list, or
  whose item is gone, gives `INVALID_CURSOR`.
- When the text of a page does not fit in the context of the model, the page
  shows the skills that fit whole, and the cursor gives the first skill that
  was cut. When the first skill alone does not fit, the page shows it cut, and
  the cursor follows it, so that each call moves forward.
- `list diagnostics` and `diagnostics` give pages too. A finding has no
  unique id, thus their cursor names a position with a check value of the
  finding (`CatalogDiagnostic.page(of:request:)` of FoundationModelsExtras).
  When the list changed so that the finding at that position is not the
  same, the call gives `INVALID_CURSOR`, and the caller starts again.

### The two-part error

Each coded error has two texts (FoundationModelsExtras
`docs/SHARED-SURFACES.md`, "The two-part error"). The `message` is for a
PERSON: it is in Apple's style, and it names no operation, field or argument.
The `correction` is for a MODEL: it tells what is wrong and names the next
step, or it is absent when there is no next step. A next step that is a write
of a skill names the field of the group `skills` and the `graphql` tool, for
example ``use `add` in the group `skills`, through the `graphql` tool``,
because the writes are in the group only. The endpoint gives the code in `extensions.code` and the correction in
`extensions.correction`. The tool answers with one JSON object of the same
value, `{"code", "message", "correction"}` (`CodedError.toolAnswer`). Each
error is stated one time: a refused write is a `SkillRefusal` of the writer,
and an unusable id is an `UnusableSkillID`, thus the tool and the endpoint give
the same code and the same two texts.

### The error codes of the endpoint

| code | when |
|---|---|
| `NOT_FOUND` | `updateSkill` or `trashSkill` of an id that no layer, or not the given layer, holds. `restoreSkill` or `emptyTrash` of an id or a trash id that the Trash does not hold. `useSkill` of an id that the tool cannot use. `listResources` or `readResource` of an id that no skill has, or `readResource` of a path that no layer of the skill holds. |
| `SKILL_EXISTS` | `addSkill` of an id that the layer already holds. `restoreSkill` of an id that the layer of the copy holds live. |
| `SKILL_READ_ONLY` | A write to a read-only layer, or a change of a skill that only read-only layers hold, other than `enabled`, `addTags` and `removeTags`. |
| `INVALID_SKILL` | The fields or the new file are not valid, or `readResource` or `runScript` has a path outside the skill (or outside `scripts/`), or a file that cannot be read or run. The message tells why. |
| `INVALID_TAGS` | `updateSkill` with a tag in `addTags` and in `removeTags`, or an empty tag (`TagEditError` of Extras). |
| `UNEDITABLE_FILE` | `addSkill` or `updateSkill` of a field of a frontmatter that the line edit cannot change, for example one flow mapping (`FrontmatterEditError` of Extras). Nothing is written. Give the full text with `content`, or change the file by hand. |
| `SKILLS_UNAVAILABLE` | `updateSkill` of `enabled` or of the tags of a read-only skill in a registry with no user layer, thus with no facts file. |
| `FILE_FAILED` | A write of tags could not write a file (`TagWriteError` of Extras). The message names the file, and says when the facts file changed and the `SKILL.md` did not. |
| `SCRIPT_REFUSED` | A gate of `run script` refused `runScript`: the tool mode or the grant of the skill. The message tells which. |
| `INVALID_PAGE_SIZE` | `skills`, `searchSkills` or `listResources` with a `first` below 1. |
| `INVALID_QUERY` | The text of a `query` or a `filter` is not a query. The message names the place. |
| `INVALID_CURSOR` | `skills`, `searchSkills` or `listResources` with an `after` that is not a cursor of the same list or query. |
| `RESYNC_REQUIRED` | `changes(after:)` with a cursor that cannot resume. |

## The combined view of a skill

The three resource operations read the combined view of the skill, and never
one layer directory alone. **The unit of override is the file.** More than one
layer can hold the same skill id. For each path of that skill, the copy in the
highest layer that holds it wins, and a file that only a lower layer holds
stays visible.

For a stack `defaults < user < project`, and these files on the disk:

```text
defaults/review/SKILL.md             user/review/SKILL.md           project/review/references/house-style.md
defaults/review/references/rules.md  user/review/scripts/lint.sh
defaults/review/scripts/lint.sh
defaults/review/scripts/report.sh
```

the skill `review` gives these files:

| path of the skill | the layer that gives it |
|---|---|
| `SKILL.md` | `user/review/SKILL.md` |
| `scripts/lint.sh` | `user/review/scripts/lint.sh` |
| `scripts/report.sh` | `defaults/review/scripts/report.sh` |
| `references/rules.md` | `defaults/review/references/rules.md` |
| `references/house-style.md` | `project/review/references/house-style.md` |

Thus `list resource` gives five rows, `read resource` of
`scripts/report.sh` gives the `defaults` copy, and `run script` of
`scripts/lint.sh` runs the `user` copy in `user/review/`.

`DiscoveredSkill.contributingDirectories` names each of the three layer
directories, lowest precedence first. A layer that holds the directory but no
`SKILL.md` of its own still contributes, as `project/review/` does here.

The layer that gives the winning `SKILL.md` gives the frontmatter, the body and
the provenance of the skill. Thus the `allowed-tools` grant of a script comes
from that one file, and never from the layer that gives the script.

## The Trash

A removal of a skill is a trash (decision of the user, 2026-12-07: "A Trash
folder inside each layer"). The Trash is the shared store of
FoundationModelsExtras (`LayerTrash`); this package keeps only the mapping of
a skill: which layer holds the id, a trash entry to a skill, and the reload.

- Only a writable layer (`user` or `project`) has a Trash. A trashed skill is
  in a hidden folder of the same layer: `<layer root>/.trash/skills/<ULID>/`,
  with one entry that the store names. The ULID of the folder is the trash id:
  it gives the time of the trash and keeps two trashes of one id apart. There
  is no second file beside it.
- The move is one rename, thus each file of the skill folder stays byte for
  byte. In a project layer, git sees the rename, thus the Trash goes with the
  project. No package writes a `.gitignore`; to keep the Trash out of git, add
  `.trash/` to it.
- Discovery never reads `.trash`. Thus a trashed skill is gone for `use skill`,
  `run script`, `search skills`, a plain `list skills`, the slash commands and
  the preload, the same as a removed one. A copy of the skill in a lower layer
  then applies, and the answer of `trash skill` names its layer.
- `list skills` with the filter `is:trashed` lists the Trash in pages: one
  line for each trashed copy, with its layer and its trash id, newest first in
  the one order of the Trash: the trash id descending (`Trash.isNewer(_:than:)`).
  A trashed copy gives the time of its trash as `updated`. Each item of a list has the key
  `trashed`: `true` for a trashed copy, `false` for a live skill. The filter of
  the metadata registry hides a trashed copy unless the query names `trashed`,
  thus a plain list acts as `not:trashed`; this package has no test of its own
  for the key. The query `skills(filter: "is:trashed")` gives the same copies,
  each with `trashID` and `trashedAt` (ISO 8601, UTC), and with `uncovered`:
  the live skill of the same id that now shows from a lower layer. A live skill
  has null in the three fields.
- A search has no trashed copy: the search index has only the live skills,
  because the index keys a skill by its id, and a trashed copy has the id of
  the live skill. `list skills` with the filter `is:trashed` is the one way to
  see the Trash.
- `restore skill` puts the newest copy back, or the copy of `trashID`. A live
  skill with the same id in the layer of the copy refuses the restore: nothing
  changes, and the two folders never merge. A skill with the same id in
  another layer does not refuse it.
- At the endpoint, `layer` of the three mutations is a `String`: `USER` or
  `PROJECT`, in any case. Another name gives `INVALID_SKILL`. `emptyTrash` with
  the input `{}` empties the Trash of each writable layer. Its answer gives
  `count` and `ids`, the shared payload of the contract. The answer of the
  tool `empty trash` also names each id of the input that selects no
  trashed copy.
- `empty trash` is the only operation that deletes a skill. The Trash has no
  size limit and no age limit.

## Write a skill

`add skill`, `edit skill`, `trash skill`, `restore skill`, `empty trash`,
`enable skill`, `disable skill`, `tag skill` and `untag skill` write through
`SkillWriter`. The first five have the optional string parameter `layer`, with
the values `user` and `project`. The guide text of `layer` is:

```text
Optional. Where to write: user (the user folder, for all projects) or project (the .skills folder of this project). With no layer, add skill writes user, restore skill and empty trash read the Trash of each layer, and each other operation writes the highest of these layers that holds the skill.
```

- `add skill` with no `layer` writes the `user` layer. `edit skill` and
  `trash skill` with no `layer` write the writable layer of the highest
  precedence that holds the skill. `addSkill`, `updateSkill` and `trashSkill`
  of the GraphQL endpoint obey the same rule.
- The tool accepts the value in each case: `USER` is `user`. `everywhere` is
  another name of `user`.
- A `layer` value that is not `user` or `project`, for example `global`, gives
  the corrective ``The layer `global` is not valid. Give `user` or `project`,
  or leave it out for `user`.`` The end of the sentence for `edit skill` and
  `trash skill` is ``or leave it out for the highest of these layers that
  holds the skill.`` The call writes nothing.
- The root of a layer is the root of the highest-precedence layer of that
  source in the registry. The host gives the roots. A registry with no layer
  of that source gives `INVALID_SKILL`, whose correction names the writable
  layers it has.
- The `defaults` and `marketplace` layers are read-only. To change a skill
  that only a read-only layer holds, use `add skill` with the same id in a
  writable layer. The new copy overrides it. The tags and `enabled` of such a
  skill are the exception: they go to the facts file of the user layer. See
  [Tags and the facts file](#tags-and-the-facts-file).
- `enable skill`, `disable skill` and `enabled` of `updateSkill` replace also an
  `enabled` value that is not a bool. A write of only `enabled` does not check
  the other parts of the file, thus a skill that loads with a warning can be
  turned off and on again.
- Each refused write changes no file. The writer throws a `SkillRefusal`: the
  tool gives its tool answer, and the endpoint gives the same coded error (see
  [The two-part error](#the-two-part-error)).
- A frontmatter that the line edit cannot change, for example one flow
  mapping, gives `UNEDITABLE_FILE` in the tool and in the endpoint: in `edit
  skill`, `enable skill`, `disable skill`, `tag skill`, `untag skill`,
  `addSkill` and `updateSkill`. `INVALID_SKILL` is only for a skill whose
  content is wrong.
- After each write, the registry reloads one time. Thus one write gives one
  catalog-change notice when the listed catalog changes, and one change event
  on the `skills` GraphQL endpoint.
- A client of the `skills` GraphQL endpoint writes through the same
  `SkillWriter` with `addSkill`, `updateSkill`, `trashSkill`, `restoreSkill`
  and `emptyTrash`.
- `add skill`, `edit skill`, `addSkill` and `updateSkill` take the separate
  fields `description` and `body`, or `content`, the full text of the file. A
  call with `content` and a separate field writes nothing, and a `path` with no
  `content` writes nothing. The tool gives a corrective, and the endpoint gives
  `INVALID_SKILL`. `edit skill` and `updateSkill` take also `path`, for another
  file of the skill folder. The path cannot leave the folder. An `updateSkill`
  with no field to change writes nothing and gives the skill as it is. An
  `edit skill` with no field gives a corrective.
- `add skill` and `addSkill` take `enabled` too. With `false`, the new skill is
  off. With no `enabled`, the file has no such key and the skill is on.
- `updateSkill` takes also `enabled`, `addTags` and `removeTags`, and all its
  changes are one write. `updateSkill` keeps each other key of the frontmatter.
- The endpoint has one layer enum, `SkillLayerName`: `MARKETPLACE`,
  `DEFAULTS`, `USER` and `PROJECT`. `Skill.layer { name root }` gives the layer
  of a skill. A mutation that names `MARKETPLACE` or `DEFAULTS` gives
  `SKILL_READ_ONLY`.
- A client with a valid token has full access: there is one kind of
  connection (decision of the user, 2026-12-08).
- No gate stands in front of a write. The host shows each write on the tool
  call card of the session.

## Tags and the facts file

`tag skill` and `untag skill` of the tool, and `addTags` and `removeTags` of
`updateSkill`, change the tags of a skill. `Skill.tags` gives the effective
tags. The tags design of `FoundationModelsExtras` gives the rules:

- Two tags are the same tag by `TagKey`: letter case does not count, and a
  space, a hyphen and an underscore are the same separator. Thus `Bug Fix`,
  `bug-fix` and `BUG_FIX` are one tag.
- The effective tags are the tags of the `SKILL.md` (the top-level `tags` and
  the `tags` of the `metadata` map), and then the tags of the facts file, each
  tag one time with its first spelling (`CatalogTags.effective(fileTags:facts:)`).
  `#tag` and `tags:` in a search or a filter read the effective tags.
- `CatalogTags.fileTags(of:)` of Extras reads the `tags` key. A scalar, for
  example `tags: git`, loads with the one tag `git` and the advisory
  diagnostic `INVALID_TAGS`. The one place of the tags is the top-level key:
  the `tags` of the `metadata` map of an old file are read too, with an
  advisory `INVALID_TAGS` that says to move them.
- A writable skill (in the `user` or the `project` layer) keeps its tags in
  the top-level `tags` key of its own `SKILL.md`. The write changes only the
  lines of that key, and each other byte of the file stays. A write that
  gives the same tags writes no line. Each `tag skill`, `untag skill` and
  `updateSkill` with tags is ONE call of `CatalogTags.write` of Extras: the
  field changes and the tags go to the file in one line edit, and `untag`
  removes the tag from the file AND from the entry of the skill in the facts
  file. Extras writes the facts file first, and puts its entry back when the
  write of the `SKILL.md` fails; a failed write gives `FILE_FAILED`. The
  body of an `updateSkill` goes in the same call, and the check of the new
  `SKILL.md` runs before any write. A write with no tag change is the same
  call with an empty tag change, thus each write of a writable skill has one
  path. An added tag that the facts entry has moves to the `SKILL.md`.
  `content` and a tag change in one `updateSkill` are refused with
  `INVALID_SKILL`: the new content holds the key `tags`. `untag` of a tag that only
  `metadata.tags` has is refused: move the tags to the top-level key first. The facts `enabled` of a writable
  skill has no effect, and the advisory `IGNORED_FACTS_ENABLED` says so.
- A read-only skill (only in a `defaults` or a `marketplace` layer) takes no
  write to its file. It keeps its tags and its `enabled` value in the facts
  file `<root of the highest user layer>/skills.facts.yaml`. Each top-level key of the file is the
  id of a skill, as `list skills` gives it, with `tags` and `enabled` under
  it. `CatalogItemFacts` of Extras edits the file by lines, and makes it when
  it is absent. The `enabled` value of the file replaces the `enabled` key of
  the `SKILL.md` of a read-only skill; it has no effect on a writable skill.
- `untag` of a tag that the read-only file of a skill has refuses the whole
  call, also when the facts entry has the same tag: the tool and the endpoint
  give `INVALID_SKILL`. Nothing changes. Copy
  the skill to a writable layer to change its file.
- Facts follow the id. A facts tag tags the skill that shows for that id, also
  when a user copy of a read-only skill wins.
- A registry with no user layer has no facts file: a change of the tags or of
  `enabled` of a read-only skill gives `SKILLS_UNAVAILABLE`.
- A change of the facts file is a change of the catalog. The `changes`
  subscription gives each id of `CatalogItemFacts.changedIDs(_:_:)` in
  `changed`.
- An entry of the facts file whose id names no skill gives the advisory
  `FACTS_ORPHAN` in `list diagnostics` and in the `diagnostics` query.
- A tag in the two lists (also in another spelling), and an empty tag, are
  refused with `INVALID_TAGS` in the tool and in the endpoint.
  No file changes.
- `updateSkill` of a read-only skill with no `layer` takes `enabled`,
  `addTags` and `removeTags`. With any other field it gives `SKILL_READ_ONLY`.
- `tag skill` and `untag skill` have no root field of their own: `addTags`
  and `removeTags` of `updateSkill` do their work.

## The diagnostics

The message of a finding is a text that a person reads in the app, thus it is
in Apple's style: plain words, contractions, and no code marks. The code of a
finding does not change, and a client matches on the code, never on the text
(decision of the user, 2026-12-08).

`list diagnostics`, the `diagnostics` query of the `skills` GraphQL endpoint and
`registry.diagnostics` give each finding of the load of the skills. The
`diagnostics` field of a `Skill` gives the findings of that one skill. The
endpoint uses the shared `Diagnostic` type of `FoundationModelsExtras`.

The severity is `ERROR`, `WARNING` or `ADVISORY`. In Swift, `ERROR` is
`SkillDiagnostic.Severity.skip`. The path is the path of the winning
`SKILL.md`.

| code | severity | finding |
|---|---|---|
| `FAILED_READ` | `ERROR` | The `SKILL.md` cannot be read as UTF-8 text. |
| `DECODE_FAILURE` | `ERROR` | The frontmatter does not decode. |
| `INVALID_ENABLED` | `ERROR` | The `enabled` value is not a bool. The skill is off. |
| `MISMATCHED_NAME` | `WARNING` | The `name` is not usable, or it is not the folder name. |
| `MISSING_DESCRIPTION` | `WARNING` | There is no `description`. The model cannot see the skill. |
| `LONG_DESCRIPTION` | `WARNING` | The `description` is longer than 1024 characters. |
| `LONG_COMPATIBILITY` | `WARNING` | The `compatibility` is longer than 500 characters. |
| `FAILED_RENDER` | `WARNING` or `ERROR` | The template of the `description`, of a `metadata` value or of the body does not render. The message names the text, the cause and the effect. It is a `WARNING` when a reader gets the raw text: the `description`, the `metadata` and a preloaded body. It is an `ERROR` for a body that is not preloaded, because `use skill` fails. |
| `RETIRED_PARTIAL` | `WARNING` | `partial: true` is retired. The skill is hidden. |
| `EMPTY_COMPATIBILITY` | `ADVISORY` | The `compatibility` is empty. |
| `HIDDEN_COPY` | `ADVISORY` | A lower layer holds the same id. |
| `LONG_BODY` | `ADVISORY` | The body has more than 500 lines. |
| `UNKNOWN_KEY` | `ADVISORY` | The frontmatter has a key that is not known. |
| `DECODE_NOTE` | `ADVISORY` | A note of the decode, for example a value with the wrong type. |
| `INVALID_TAGS` | `ADVISORY` | The `tags` key is not a list of texts, for example `tags: git`, or the tags are in the `metadata` map. The skill loads with the tags that are read. |
| `IGNORED_FACTS_ENABLED` | `ADVISORY` | The facts file gives `enabled` to a writable skill. Its own `SKILL.md` decides. |
| `FACTS_ORPHAN` | `ADVISORY` | An entry of the facts file names no skill. The finding has the id of the entry. |
| `MISMATCHED_ARGUMENTS` | `ADVISORY` | The sources of the arguments do not agree. |

- A skill that does not load, or that is hidden, has no `Skill` object. Thus
  only the `diagnostics` query and `list diagnostics` give its findings.
- The check of a body starts no command, and it does not read the text of a
  command as a template. For a body that is not preloaded, the load checks only
  the syntax, thus a missing partial shows only at `use skill`.
- `add skill`, `edit skill`, `addSkill` and `updateSkill` check the syntax of
  each template of the new `SKILL.md`, with the trust of the layer that they
  write. They refuse a wrong template with the cause, and write nothing. They
  open no partial, thus a missing partial shows only after the write.
- A command of a preloaded body that does not start gives a log record, and no
  finding.
- A skill that is off gives no finding, except `INVALID_ENABLED`.
- A change of the diagnostics of a skill is a change of the skill: `changes`
  gives its id in `changed`.

## Change the marketplace list

The `skills` tool has no marketplace operation. The GraphQL group
`marketplaces` of `FoundationModelsMarketplaces` has them (D249), and a model
reaches it through the `graphql` tool. An `op` of the `skills` tool that names a
marketplace runs nothing, and its answer names that group:

```text
The `skills` tool has no operation `add marketplace`. To read or change a marketplace, use the group `marketplaces` through the `graphql` tool.
```

The `skills` GraphQL endpoint has no marketplace query, mutation or
subscription from its version `2`. The `marketplaces` endpoint of
`FoundationModelsMarketplaces` has them. `Skill.marketplaceId` is the id of the
marketplace that gives a skill, and it is null for a local skill. `show skill`
gives the same id in a `marketplaceId` line. `Skill.marketplace` stays: it gives
the id with the short commit.

## The `use skill` answer

The model reads the answer of `use skill` as the procedure to follow. Thus
the answer starts with the rendered body of the skill. It is plain text: no
JSON object, no `body` key, no `id` key, and no escape sequences. The tool
adds no tag, marker, or wrapper. We cannot be sure that each model knows a
tag that we make.

For the call `{"op": "use", "id": "explore"}`, the answer is the text of
the skill, with its line breaks, as the render pipeline gives it:

```text
…the rendered body of explore, line for line…
```

When the skill has files other than `SKILL.md`, the list of the files follows
the body, after one blank line. The list is plain text too. It gives the same
rows as `list resource`, in path order, with the same kind, and the exact
calls that read a file or run a script. For the call
`{"op": "use", "id": "release-notes"}`, the answer is:

```text
…the rendered body of release-notes, line for line…

Files of this skill:
- assets/logo.bin (asset)
- references/changelog.md (reference)
- references/style.md (reference)
- scripts/build.sh (script)

To read a file, call the `skills` tool with {"op": "read resource", "id": "release-notes", "path": "<path>"}. Give the path as it is in this list.
To run a script, call the `skills` tool with {"op": "run script", "id": "release-notes", "path": "scripts/<name>"}.
```

- The list gives each file of the skill.
- The `run script` line is in the answer only when a file of the skill is a
  `script` and the tool mode is `.open`. In `.sandboxed` the tool has no
  `run script` operation.
- A skill with no file other than `SKILL.md` gets no list. Its answer is the
  rendered body alone.
- The `/` command of the user gives the rendered body alone.

Before, the answer was a JSON object:
`{"body": "…the rendered body, with \n escapes…", "id": "explore"}`.

An error is a plain sentence too. It says what is wrong. For an unknown or
hidden id, it names the closest ids that the model can use, then the exact
`search skills` call. A small model can guess an id, because the `id` field is
a plain string, thus the sentence points to the right one:

```text
The skill id `explor` is not currently usable. Closest usable ids: explore, explain, lint. To find a skill, call the `skills` tool with {"op": "search", "query": "<the kind of work>"}.
```

- The closeness is the edit distance: the fewest one-character insertions,
  deletions, and substitutions that turn the given id into a usable id. Ids at
  the same distance are in id order. Thus the same catalog and the same id
  always give the same sentence.
- The sentence names five ids at most.
- When no skill is usable, the sentence is
  ``The skill id `<id>` is not currently usable, and no skills are currently usable.``
- `list resource`, `read resource`, and `run script` give the same sentence
  for an id that is not usable.

The resource operations keep their JSON answers. The command line
(`SkillsCLI`) prints the JSON of each operation, thus `skills skill search`,
`skills skill list`, and `skills skill use` print the text as one JSON string.

## The `search skills` and `list skills` answers

A list of matches alone is a menu. A model can read it as information and
continue with no skill. Thus the answer names the exact call that loads a
skill, and tells the model to load each skill that helps with any part of its
task, and to search again when the work changes. The answer is plain text: no
JSON object, no `use` field, no `next` field, and no body of a skill.
`use skill` is the one way to get a skill. The tool adds no tag, marker, or
wrapper.

For the call `{"op": "search", "query": "explore codebase and find symbol"}`,
the answer is:

```text
Skills that match "explore codebase and find symbol":

- explore: Understand how unfamiliar code works before planning or changing it.
- code-context: Find symbols, callers, and the blast radius of a change.
- lsp: Diagnose the language servers of the workspace.

To load a skill, call the `skills` tool with {"op": "use", "id": "<id>"}.
For example: {"op": "use", "id": "explore"}
The answer is the text of the skill: the steps of the work and the tools to use.
If a skill in this list helps with any part of your task, load it now, and do the work the way it says. Load each skill that helps. More than one can apply. Search again when the work changes.
```

- The first line names the query of the call.
- Each match is on one line, `- <id>: <description>`, in rank order. `limit`
  sets the most lines; the default is 10. A description on more than one line becomes one line.
- The example call loads the first match.
- When more skills match, the last line gives the cursor of the next page.

A search with no match gives one line, with no load instruction. Thus the
answer never tells the model to load a skill that is not there:

```text
No skill matches this search.
```

`list skills` gives the same lines and the same four instruction lines, in
catalog order, with no first line. A `filter` does not change the order. For the call `{"op": "list"}`, the
answer is:

```text
- code-context: Find symbols, callers, and the blast radius of a change.
- explore: Understand how unfamiliar code works before planning or changing it.

To load a skill, call the `skills` tool with {"op": "use", "id": "<id>"}.
For example: {"op": "use", "id": "code-context"}
The answer is the text of the skill: the steps of the work and the tools to use.
If a skill in this list helps with any part of your task, load it now, and do the work the way it says. Load each skill that helps. More than one can apply. Search again when the work changes.
```

A `filter` that matches no skill gives the one line
`No skill matches this filter.` With no visible skill, `search skills` and
`list skills` give `No skills are available.`

Before, the answer was a JSON object with `matches`, `total`, a `use` object
for each match, a `next` field, and, when the selection tier chose the first
match, the rendered body of that match in a `skill` field.

## Marketplaces

The `skills` tool holds no marketplace operation. A marketplace skill is an
ordinary skill of the same catalog, thus `search skills`, `list skills`, and `use
skill` show it with no change. A `search skills` or `list skills` line gives the
id and the description only. The `/` command listing
(`registry.commandListing()`) names the marketplace that the skill came from,
for example `swissarmyhammer-skills@1a2b3c4`. This tool cannot add, remove or
sync a marketplace: the GraphQL group `marketplaces` does that work. See
[marketplaces.md](marketplaces.md).

## Verb aliases

The `op` choices of the schema are the model form of each operation
(`ModelOperationName` of Extras): the verb alone for an operation on the noun
of the tool, `skills`, and the verb and the noun for another noun. Thus the
choices are `search`, `list`, `use`, `show`, `list resource`, `read resource`,
`run script`, `add`, `edit`, `trash`, `restore`, `empty trash`, `enable`,
`disable`, `tag`, `untag` and `list diagnostics`. Each answer and each
corrective of the tool names an operation in this form. The long form, such as
`use skill`, also resolves.

`find` and `discover` resolve to `search`. `call` and `invoke`
resolve to `use`. `get` resolves to `show`. `start`, `run` and `use` are one
verb family, thus `run skill` and `start skill` resolve to `use skill`.
`create` and `new` resolve to `add`.
`update` resolves to `edit`. `delete`, `rm`, and `del` resolve to `remove`.
`label` resolves to `tag`, and `unlabel` resolves to `untag`; `tag` is another
name of the parameter `tags`. These names come from the shared tables of
Extras.

The noun `file` resolves to `resource`, thus `read file` is `read resource`.
An `op` of one word tries the operations on the noun of the tool first: thus
`list` is `list skills`, and `use`, `run` and `start` are each `use skill`.
`run script` needs its noun. When no operation on the noun of the tool has
the word, the word runs the one operation whose verb or noun it names: `read`
is `read resource`, and `script` is `run script`. A word that names several
of these operations resolves to nothing.

## A payload with no `op`

Some models leave `op` out, or put the whole payload in one `arguments` key.
The resolver of the `Operations` runtime unwraps a lone `arguments` object,
and infers a missing `op` from the keys of the payload: an operation fits when
each key names one of its parameters and the payload holds each of its
required parameters.

The resolver of the tool infers over the tool operations only (the model
view): `search skills`, `use skill`, `list resource`, `read resource` and, in
the `.open` mode, `run script`. A call with no `op` never runs an operation of
the group `skills` only, thus it never writes a skill and never empties the
Trash. When the keys fit several operations, `defaultOp` settles the tie: the
tool sets `use skill` as the `defaultOp` of its resolver. A call with no `op`
that fits no operation, or that fits several operations and not `use skill`,
does not run. Its answer tells the model to name the operation, and lists the
operations that fit the keys and each valid operation.

- `{"id": "kanban"}` fits `use skill` and `list resource`. `defaultOp` settles
  the tie on `use skill`, thus the call loads the skill. In `ToolMode.open` the
  body of the skill can run its shell commands, the same as for a call that
  names `use skill`.
- `{"id": "kanban", "path": "notes.md"}` fits `read resource` and, in the
  `.open` mode, `run script`. No one of them runs: the answer asks for the
  operation.
- `{"id": "kanban", "arguments": []}` fits only `use skill`, and loads the
  skill with no arguments.
- `{"id": "kanban", "layer": "project"}` and `{"id": "kanban", "tags":
  ["review"]}` fit no tool operation: the answer asks for the operation.
- `{"arguments": {"op": "use", "id": "kanban"}}` is the same call as
  `{"op": "use", "id": "kanban"}`.

The answer of an inferred or unwrapped call is the answer of the operation it
resolves to: the plain text of a skill operation, or the JSON of a resource
operation. `PlainTextOperations` resolves each payload over one marker for each
operation of the tool, with the same resolver, so it finds the same operation
as the dispatch.

## Visibility

| Frontmatter | User `/` menu | Model surface | In context at start |
|---|---|---|---|
| *(default)* | listed | searchable + usable | no (body on use) |
| `disable-model-invocation: true` | listed | hidden | no |
| `user-invocable: false` | hidden | searchable + usable | no |
| `preload: true` | listed | searchable + usable | **yes** (body injected into `Instructions`) |
| `enabled: false` | hidden | hidden | no |

`ListSkill`, `UseSkill`, and the resource operations obey
`context.visibilityPredicate`. `SkillsTool.make` sets it to
`isModelVisible` as the default. `SkillsCLI` supplies a different
predicate: id membership in `registry.commandListing()`. Thus the CLI
shows the user-facing surface. `show skill` does not read the predicate: it is a
read of the catalog, as `skill(id:)` of the endpoint.

## Turn a skill off

`enabled: false` turns a skill off. The key comes from `FoundationModelsExtras`.

- A skill that is off is not in the catalog. Thus no surface shows it: not
  `metadata()`, not the list in the tool description, not `search skills` or
  `list skills`, not the preload, not the `/` menu, and not the CLI.
- `use skill` and each resource operation give a skill that is off the same
  corrective as an unknown id.
- A missing key leaves the skill on. A value that is not `true` or `false`,
  for example `enabled: "yes"`, turns the skill off, and
  `registry.diagnostics` holds one `.skip` diagnostic for it. A skill with
  `enabled: false` gives no diagnostic.
- The layer rule runs first. A higher layer turns off a skill of a lower layer
  with a `SKILL.md` that holds only `enabled: false`. The lower copy does not
  come back.
- A change of the key in a watched file is an ordinary reload. The session
  gets a catalog-change notice: `Removed` when the skill turns off, `New` when
  it turns on again.

The `/` menu hides a skill that is off too. Every surface reads the one
catalog, and the view that holds a skill that is off is for a settings UI,
which this package does not have. Such a UI reads `FrontmatterDocumentStack.items`
of Extras, where each document carries its `enablement`.
