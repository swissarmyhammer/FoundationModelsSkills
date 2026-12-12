# Security and platform posture

## Security

- **The `ToolMode` of the host controls each process.** The host gives one
  of two modes, `open` or `sandboxed`. The mode controls the `` !`shell` ``
  injection and `run script`. No other switch turns them on or off.
- **The open mode runs child processes with the rights of the user.** In
  `ToolMode.open`, the `` !`shell` `` injection and `run script` run as
  child processes with the rights of the user that runs the host. Each child
  process gets the full environment. This package adds no filesystem limit
  and no network limit. The gates are the tool mode, the `allowed-tools`
  grants of the skill for a script, and the process control that follows.
- **The sandboxed mode starts no process.** In `ToolMode.sandboxed`, the App
  Sandbox is the sandbox. The `skills` tool has no `run script` operation,
  and the shell injection of a body leaves each `` !`command` `` and
  ` ```! ` block as text. A host in the App Sandbox gives `.sandboxed`.
  `SkillsToolContext` refuses `.open` in a sandboxed process with
  `ToolModeError.openModeInSandbox`.
- **Every child process has a group that a cancel kills.** This
  applies to the open mode. Both paths start their process with the
  `ProcessRunner` of
  `FoundationModelsExtras`. Each command runs in a process group of its own,
  its pid stands in `ProcessRegistry.global` while it runs, and the whole
  group dies with `SIGKILL` at a cancel or at the timeout. The command writes
  its output to a temporary file, thus a command
  that writes without end does not use the memory of the host. It uses the
  disk until a cancel or a timeout. There is no default timeout and no default
  output limit. For the `` !`shell` `` injection the host can set the two with
  `RenderPolicy.shellCommandTimeout` and `RenderPolicy.shellOutputByteLimit`,
  and a command that passes a limit writes an inert marker into the body
  instead of its output. For `run script` the caller can set the `timeout`
  parameter. A process that a command left in the background continues after
  the command ends.
- **The package deletes an output file when the result holds the output.** The
  package deletes a file at once when the result has the full output, and
  after an error or a cancel. When `run script` cuts the
  output, the result names the file, and the file stays:
  - The host can give a folder for the session, with
    `ToolContext.toolOutputFolder` of `FoundationModelsExtras`. The host removes
    that folder. This package never does.
  - With no folder of the host, the files are in the folder
    `skill-output-<UUID>` in the temporary folder of the user. The package
    deletes it when the host releases the tool and each copy of it. After a
    crash, or an exit that does not release the tool, the folder stays, and this
    package does not delete it later.
- **A body renders as one template, with limits.** The stenciled stack of
  `FoundationModelsExtras` bounds each render with include-depth, output-size,
  and iteration budgets. These budgets bound the *template* pass only. Shell
  injection and scripts have their own gates. The budgets apply for each
  *render*: a body renders as one template. The pipeline gives each argument
  value, and each shell output, to Stencil as a variable of the render, and
  puts only a reference of the variable (`{{ __substituted_0 }}`) into the text.
  Thus no later pass reads a value: Stencil never reads `{{ x }}`, `{% if`,
  `${{ matrix.os }}` or any other text of a value as a tag, and the shell pass
  never reads an argument as a command. A command runs only where the text of
  the skill writes it, and its output is not scanned again. The reference
  takes its name from a prefix that the text of the skill does not hold, thus
  a skill that writes the same spelling renders as it wrote it. This is
  correct templating, and it is not a defense: a command that the skill itself
  writes, with an argument inside it (`` !`echo $1` ``), still gets the value
  in its command line.
  `$1` to `$9` and `$ARGUMENTS` are substituted in the text of the skill, and
  not inside a `{% %}` tag, because a reference cannot nest in a tag. A skill
  branches on an argument with its declared name:
  `{% if mode == "fast" %}`, with `arguments: [mode]`.
- **An include reads only files in the scope of the skill.** An
  `{% include %}` can name a file of the skill, such as
  `references/changelog.md`, before the `_partials/` search. The name must be
  relative, must hold a minimum of one `/`, must not be `SKILL.md`, and must
  not hold `..` or a hidden component (a component that starts with `.`). The
  `DotfolderStack` of `FoundationModelsExtras` reads the file. The search
  reads only the layer directories in the partial scope of the layer that won
  the skill: a marketplace skill reads its own marketplace and the local
  layers, and a local skill reads the local layers only. Thus a
  `.defaults` skill never renders text that only a marketplace gives. The
  included file renders with the budgets of the skill that includes it.
- **Server-side providers see the transcript.** A rendered skill body —
  with all environment variables exposed and shell output inlined — goes
  off-device if a session routes to a cloud provider. The search agent
  never sees a rendered body. A selection model gets only metadata. The
  embedder of the host also gets the body as it is in the file, with no
  environment values and no shell output. This limits exposure during
  discovery. A used skill's full rendered body goes to the provider. This
  is a deliberate, accepted trade for the on-device-Mac use case.
- **Trust-gate untrusted project layers yourself.** A project `.skills/`
  directory from a freshly cloned repository can inject instructions into
  a session. `SkillsRegistry` gets its layer roots as a plain,
  caller-supplied list. It has no opinion about which directories are
  safe. Thus a host must only construct a registry (specially one in the
  open mode) over roots it trusts. Each `SkillDiagnostic`
  carries the winning layer's provenance
  (`SkillDiagnostic.Provenance.root`), thus a host can show *where* a
  skill came from.

## Marketplaces

A marketplace is a git repository, or a folder on this computer, that gives a
skill layer below the full local stack. The `Marketplace` product of
`FoundationModelsMarketplaces` implements it, and this package consumes that
product.
[`marketplaces.md`](marketplaces.md) is the host guide. These are the rules that
hold for every marketplace:

1. **A marketplace gets no permission switch of its own.** The `ToolMode` of the host is the one gate of the `` !`shell` ``
   injection and of `run script`, for every layer, and the `allowed-tools`
   grant of the skill is still necessary for a script.
2. **The allow-list and the block-list run before any I/O.**
   `MarketplacePolicy.allowedSources` and `MarketplacePolicy.blockedSources`
   are pure functions of the URL. A refused source gets a diagnostic, and the
   store makes no cache folder and opens no connection for it.
3. **A project `marketplaces.yaml` can add a remote source.** A repository that
   you cloned can carry that file. Load it only for a folder that you trust.
4. **No package of this family starts the `git` binary.** Git work goes
   through libgit2, which runs no hooks, fetches no submodules, and runs no
   large file storage filters. HTTPS uses the system trust store. SSH URLs are
   not supported: the libgit2 build has no SSH transport, thus no `ssh` process
   starts, and an SSH URL gives the diagnostic `unsupported URL protocol`. The
   `FoundationModelsSkills` library links no libgit2 and starts no `git`
   process; the test bundle links libgit2 only through the
   `MarketplaceFixtures` product of `FoundationModelsMarketplaces`, and libgit2
   itself is a dependency of `FoundationModelsMarketplaces`.
5. **A credential stays out of every record.** A credential never appears in a
   stored URL, in a log line, in a diagnostic, or in an error message. An HTTPS
   URL that holds a user name or a password is refused when the store parses
   it, thus no such URL reaches `marketplaces.yaml`, `state.json`, a line of
   output, or a message. A credential comes only from
   `MarketplacePolicy.credentials`, and the transport sends it only to the
   origin of that one source.
6. **The materializer validates every file that it writes.** It refuses a path
   that holds `..` or `/`, a symlink that points out of the skill folder, a
   submodule entry, and content above the size and file-count limits of the
   policy. A snapshot that fails validation is deleted, and the last good
   snapshot stays.
7. **The model cannot change the source list.** The model surface gets no
   marketplace operation. Only the host adds, removes, pins, or updates a
   marketplace.
8. **A marketplace file can never win over a local file of the same path.**
   The order is `url[0] < … < url[n] < defaults < user < project`.
   **The unit of override is the file**: for each path of a skill, the copy in
   the highest layer that holds it wins. Thus a local copy of a path always
   wins over each marketplace copy of that path, and a marketplace can win
   only over a marketplace that is before it in the list.
9. **A file that only a marketplace holds stays visible in the skill.** This
   is the other half of the rule above. A marketplace that ships
   `commit/scripts/publish.sh` adds that script to a local skill `commit`,
   also when the local layers hold no such path. The local `SKILL.md` still
   decides the frontmatter, thus a script runs only when that local
   `SKILL.md` grants `allowed-tools: Script(<glob>)` for its path and the
   tool mode of the host is `open`. Read `list resource` of a skill to see each file
   that the combined view gives.

## Context compaction (note for hosts)

A used skill's rendered body is durable guidance. The session depends on
it for the remainder of the conversation. A host that summarizes or
prunes its own transcript must keep skill tool outputs out of that
pruning. This package has no opinion on transcript management, but if a
host silently drops a skill's body in the middle of a conversation, the
skill's behavior silently degrades.

## Platform

- **macOS is the primary, fully supported platform**: argument
  substitution, shell injection, environment and Stencil templating, and
  scripts all work.
- **iOS is unsupported, not stubbed.** A graceful "unavailable on
  platform" runtime stub is only possible when each dependency in the
  graph declares an iOS floor. The three sibling dependencies of this
  package (`FoundationModelsExtras`, `FoundationModelsMarketplaces`,
  `FoundationModelsMetadataRegistry`) are macOS-only, thus no iOS build
  of this package is possible at all. See the doc comment on the
  `FoundationModelsSkills` namespace enum
  (`Sources/FoundationModelsSkills/FoundationModelsSkills.swift`) for the
  full record of which dependency causes this.
