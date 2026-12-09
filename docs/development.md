# Development notes and known deviations

## Known deviations

- **A body render suspends, and a host can limit the shell pass.** The render
  has three passes, and a shell command runs fresh on each render. The design gave no limit on that command, and it showed a
  synchronous render. The implementation gives the shell pass the same
  process control that `run script` has: the `ProcessRunner` of `FoundationModelsExtras` starts each command
  in a process group of its own, the pid stands in `ProcessRegistry.global`
  while it runs, and the whole group dies with `SIGKILL` at a cancel of the
  render. The host can give a timeout (`RenderPolicy.shellCommandTimeout`) and
  a limit of the output (`RenderPolicy.shellOutputByteLimit`). There is no
  default for the two. A command that passes a limit of the host
  gives an inert marker in place of its output, and the render of the rest of
  the body goes on. That runner is `async`, thus pass 2 is `async`, and with
  it `RenderPipeline.renderBody`, `SkillsRegistry.call(id:arguments:)` and
  `SkillsRegistry.preloadedBodies()`. A blocking bridge was refused: a render
  runs on the cooperative pool, and a blocked cooperative thread for each
  parallel render can starve the pool. The metadata render runs passes 1 and 3
  only, thus it stays synchronous and every catalog reader keeps its
  signature. The pass protocol splits in two for that reason: `RenderPass`
  for the synchronous passes 1 and 3, and `ShellRenderPass` for pass 2.
- **The context of the model limits `read resource`.** The design gives one
  cap: 500 lines maximum for each call. The implementation has no number of
  its own. The host gives the free room of the context with each call, as
  `ToolContext.modelTextBudget` of `FoundationModelsExtras`. With no budget
  there is no cut. When the JSON of the result does not fit,
  `ModelText.fitted` cuts the content, and the mark gives the `start` of the
  next call. `end` reports the last full line, thus the model pages on from
  `end + 1`. If not even the first line of the window fits, the mark says so
  and names the next line. The operation streams the file in 64 KiB parts and
  holds only the lines of the window. Each call scans to the end of the file,
  thus `totalLines` is exact.
  A file that is not UTF-8 text is not refused:
  a binary file gives its absolute path and its size, not its content.
  The scan stops at the first invalid byte, and the byte size comes from
  `stat`, thus the operation never loads the whole binary file. The
  absolute path is the path of the winning copy, and `read resource`
  accepts that path again through the absolute-path rule.
- **Op-level correctives do not count toward upstream's retry cap.**
  The design says: "upstream's retry cap (default 2) stops loops." `OperationTool.call(arguments:)`, in the `Operations` module of
  `FoundationModelsExtras`, only counts *resolver-level* failures —
  an unknown op, a missing required parameter, an unparseable value —
  through `recordCorrective`. When dispatch reaches an operation's own
  `execute(in:)`, that call counts as a success and resets the counter
  (`retryState.reset()`), also when the op returns
  `CorrectiveOutcome.corrective(_:)` (for example, `use skill` with an
  unknown id, or `read resource` with an inaccessible path). Thus a model
  that loops on a bad `id` never hits the cap. A correct repair needs an
  upstream signal on `AnyOperation.run`'s result (an `isCorrective` flag,
  or an enum that separates the two cases). `OperationTool.Output` is an
  opaque `String` at this time, thus the fused tool cannot see which
  channel an operation's own JSON came from. That is a protocol-level
  change to the `Operations` module of `FoundationModelsExtras`, which
  other consumers also use. (`FoundationModelsOperationTool` was retired
  on 2026-08-29; it held that module until then.) It is out of this
  package's scope to land alone. It is not yet coordinated upstream;
  this note tracks it.
  `SkillOperationsTests.repeatedUnknownIDUseSkillDispatchesAreNeverCappedByUpstreamsRetryLimit`
  pins the current (uncapped) behavior, thus a future upstream repair
  shows here as a test failure, not silently.

## Development

- **The loading boundary: the raw work of loading lives in
  `FoundationModelsExtras`** *(the user, 2026-09-20)*, and the marketplace
  engine in `FoundationModelsMarketplaces`. This package keeps only the work of
  the skill schema. One table states the rule:

  | # | where | what does the work |
  |---|---|---|
  | 1 | Marketplaces | `Marketplace` — fetch a marketplace, and materialize a layer root |
  | 2 | Extras | `DotfolderStack` — find a file in the combined view; say which layer gave it; confine the path |
  | 3 | Extras | `DotfolderStackWatch` — say that a layer root changed, over the one `DotfolderWatchService` of the host |
  | 4 | Extras | `FrontmatterDocumentStack` — split the frontmatter from the body |
  | 5 | Extras | `StenciledDotfolderStack` — Stencil, with the trust and the partial scope of the layer |
  | 6 | here | everything above it: the skill schema |

  Row 6 is the decode of the frontmatter into `SkillFrontmatter`, the
  validation rules, the catalog, the two grammar passes of the skill format
  (arguments and shell injection), `allowed-tools` and the script gate, the
  resource operations as contracts (the paging, the caps, the kinds, the
  correctives), the search, the operations, and the CLI.

  Thus no file of `Sources/FoundationModelsSkills/` opens a file, watches a
  folder, splits a frontmatter, or runs Stencil. A change that needs one of
  those goes to the package that the table names, and this package calls it.
  `Tests/FoundationModelsSkillsTests/LoadingBoundaryTests.swift` holds one
  table of the forbidden names, with the reason of each one, and it walks
  every Swift file of the package. Its walk reads the full text of a file,
  comments included, thus a stale doc comment fails it as well as a line of
  code. Two files carry an exemption, and the suite holds each exemption to a
  real line: `CLI/StandardStream.swift` names `FileHandle` for the two
  standard streams, and `SeamReexports.swift` names `TemplateEngine` in the
  comment that tells a host what the re-export of Extras gives.

  `Resources/ScriptGate.swift` is in no rule of the table, and its doc comment
  says why: its `fnmatch` call matches a path against the glob of an
  `allowed-tools` grant, which is text work on two strings.
- **Sibling dependencies are remote, not local `path:`.**
  `FoundationModelsExtras`, `FoundationModelsMarketplaces` and
  `FoundationModelsMetadataRegistry` all pin to
  `git@github.com:swissarmyhammer/<name>.git` (`main` branch) in
  `Package.swift`. This matches the family convention: each sibling reaches
  the next one the same way, for example
  `FoundationModelsMetadataRegistry -> FoundationModelsRanker`. A local
  `path:` dependency here caused a SwiftPM "Conflicting identity" warning:
  this package pulled one and the same sibling in two times, once by path
  and once transitively by URL. SwiftPM says this "will be escalated to an
  error in future versions." Remote wiring for each sibling resolves the
  identity to a single reference. It also matches the family's shared
  `swift-ci.yaml` reusable workflow, which only checks out the calling
  repository — a `path:` dependency on an uncommitted sibling checkout
  would not exist there.
- **The marketplace resolves from `FoundationModelsMarketplaces`.**
  `Marketplace` and `MarketplaceFixtures` are two products of that package on
  `main`. The library target takes `Marketplace`; the test target alone takes
  `MarketplaceFixtures`, and with it libgit2, which that package pins for its own
  `Marketplace` target. Thus no manifest entry here names a git package. A
  change to the behavior of a marketplace — the store, the cache, the git
  transport, the folder scan, the snapshot writer, or `marketplaces.yaml` —
  goes to that repository. What stays here is the skill knowledge around the
  product: `SkillMarketplaceLayout`, the registry hookup, and the provenance in
  the diagnostics.
