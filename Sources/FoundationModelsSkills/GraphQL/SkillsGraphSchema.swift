import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Graphiti
import GraphQL
import Synchronization

// The GraphQL schema of the `skills` endpoint (SK-5): the `SkillLayerName`
// enum, the `SkillLayer`, `Skill` and `SkillChange` object types, the arguments, the resolver and
// the Graphiti API over one `SkillsRegistry` and its change log. The `ID`
// scalar is the toolkit `ToolkitID`.

// MARK: - Enums

/// The kind of a layer of the dotfolder stack, as the `skills` endpoint names
/// it. A skill that the endpoint gives and a mutation both use this one enum
/// (D251).
enum SkillsGraphLayerName: String, Codable, CaseIterable, Sendable {
    /// A cached remote skill marketplace. It is read-only.
    case marketplace = "MARKETPLACE"

    /// The defaults folder of the host. It is read-only.
    case defaults = "DEFAULTS"

    /// The user layer, for all projects.
    case user = "USER"

    /// The project layer, for this project only.
    case project = "PROJECT"

    /// Gives the GraphQL name of a layer of the stack.
    ///
    /// - Parameter source: The source of the layer.
    init(_ source: DotfolderStack.Source) {
        switch source {
        case .marketplace:
            self = .marketplace
        case .defaults:
            self = .defaults
        case .user:
            self = .user
        case .project:
            self = .project
        }
    }

    /// The layer of `SkillWriter` that this value names, or `nil` for a
    /// read-only layer.
    var writeLayer: SkillWriteLayer? {
        SkillWriteLayer.allCases.first { Self($0.source) == self }
    }
}

// MARK: - Object types

/// The `SkillLayer` object: the layer that gives a skill.
struct SkillsGraphLayer: Codable, Sendable {
    /// The kind of the layer.
    let name: SkillsGraphLayerName

    /// The absolute path of the root folder of the layer. A skill always has
    /// one. The type is optional because each noun of the catalog contract has
    /// the same layer type, and a built-in item has no root (D251).
    let root: String?
}

/// The `Skill` object: one skill on disk.
struct SkillsGraphSkill: Sendable {
    /// The id of the skill: its directory name.
    let id: ToolkitID

    /// The name of the skill, the same text as the id.
    let name: String

    /// The rendered description.
    let description: String

    /// The placeholder of each parameter.
    let parameters: [String]

    /// The layer that gives the skill.
    let layer: SkillsGraphLayer

    /// The marketplace of the skill, or `nil` for a local skill.
    let marketplace: String?

    /// The id of the marketplace of the skill, or `nil` for a local skill.
    let marketplaceId: ToolkitID?

    /// Whether the skill is on.
    let enabled: Bool

    /// The effective tags of the skill: the tags of its `SKILL.md` and the
    /// tags of the facts file of the user layer, each tag one time.
    let tags: [String]

    /// The description as the `SKILL.md` gives it, not rendered.
    let rawDescription: String

    /// The Markdown body of the `SKILL.md`, not rendered.
    let body: String

    /// The absolute path of the `SKILL.md` that gives the skill.
    let path: String

    /// The findings of the load of the skill.
    let diagnostics: [CatalogDiagnostic]

    /// The trash id of a trashed copy, or `nil` for a live skill.
    let trashID: ToolkitID?

    /// The time of the trash of a trashed copy, in ISO 8601 and UTC, or `nil`
    /// for a live skill.
    let trashedAt: String?

    /// The box of ``uncovered``: the live skill of the same id that the trash
    /// of this copy uncovered in a lower layer, or `nil`.
    let uncoveredBox: SkillsGraphSkillBox?

    /// Makes the object of the content of one skill of the registry.
    ///
    /// - Parameter content: The record, the frontmatter and the body of the
    ///   skill.
    init(_ content: SkillContent) {
        let record = content.record
        id = ToolkitID(record.id)
        name = record.id
        description = record.description
        parameters = record.parameters
        let layerName = SkillsGraphLayerName(record.layer)
        layer = SkillsGraphLayer(name: layerName, root: content.layerRoot)
        marketplace = record.marketplace
        marketplaceId = record.marketplaceID.map { ToolkitID($0) }
        enabled = record.isEnabled
        tags = record.tags
        rawDescription = content.frontmatter.description ?? ""
        body = content.body
        path = content.path
        diagnostics = content.diagnostics
        trashID = nil
        trashedAt = nil
        uncoveredBox = nil
    }
}

/// The `SkillSearchItem` object: one skill that a search found.
struct SkillsGraphSearchItem: Sendable {
    /// The skill.
    let item: SkillsGraphSkill

    /// The parts of the searched text with the words of the query.
    let snippets: [String]
}

/// The `SkillSearchPage` object: one page of a search.
struct SkillsGraphSearchPage: Sendable {
    /// The skills, the best match first.
    let items: [SkillsGraphSearchItem]

    /// The row of each item in the unified search, in the order of
    /// ``items``.
    let rows: [SearchRow]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The metadata keys of the query that no skill has.
    let unknownKeys: [String]

    /// The count of the skills that match the query and the filter, on each
    /// page together.
    let total: Int?
}

// MARK: - Arguments

/// The arguments of `Query.skills`.
struct SkillsGraphSkillsArguments: Codable, Sendable {
    /// The query that each skill must pass, or `nil` for each skill.
    let filter: String?

    /// The most skills of the page, or `nil` for `ListPaging.defaultSize`.
    let first: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page.
    let after: String?
}

/// The arguments of `Query.searchSkills`.
struct SkillsGraphSearchArguments: Codable, Sendable {
    /// The text of the query.
    let query: String

    /// The text of a query that each skill must pass, or `nil`.
    let filter: String?

    /// The most items of the page, or `nil` for `ListPaging.defaultSize`.
    let first: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page.
    let after: String?
}

/// The arguments of `Query.skill`.
struct SkillsGraphSkillArguments: Codable, Sendable {
    /// The id of the skill.
    let id: ToolkitID
}

/// The arguments of `Subscription.changes`.
struct SkillsGraphChangesArguments: Codable, Sendable {
    /// The cursor to resume after, or `nil` for the new changes only.
    let after: String?
}

// MARK: - Resolver and context

/// The context of one call of the `skills` endpoint.
struct SkillsGraphContext: GraphQLRunContext {
    /// The warnings of the call.
    let warnings = ResponseWarnings()
}

/// The root resolver of the `skills` endpoint over one registry and the
/// change log of its reloads.
struct SkillsGraphResolver: Sendable {
    /// The registry whose skills the endpoint gives.
    let registry: SkillsRegistry

    /// The search of the endpoint, over ``registry``.
    let search: SkillSearch

    /// The context of the `skills` tool: `useSkill` and `runScript` run the
    /// operations of the tool in it, with the mode and the gates of the
    /// tool.
    let toolContext: SkillsToolContext

    /// The change log that `SkillChangeFeed` fills from the reloads of
    /// ``registry``, keyed by the skill id.
    let changeLog: KeyedChangeLog<ChangedIDs, String>

    /// Resolves `Query.cursor`.
    ///
    /// - Returns: The cursor of the newest change of the skills.
    func cursor(context _: SkillsGraphContext, arguments _: NoArguments) async -> String {
        await changeLog.cursor
    }

    /// Resolves the source stream of `Subscription.changes`.
    ///
    /// - Parameter arguments: The cursor to resume after.
    /// - Returns: The changes after the cursor, or only the new changes when
    ///   there is no cursor: the newest change of each skill, in the order of
    ///   the reloads. The stream ends with `RESYNC_REQUIRED` when the log
    ///   cannot resume after the cursor.
    func changes(
        context _: SkillsGraphContext, arguments: SkillsGraphChangesArguments
    ) async -> KeyedChangeLog<ChangedIDs, String>.Changes {
        await changeLog.changes(after: arguments.after)
    }

    /// Resolves `Query.skills`.
    ///
    /// - Parameter arguments: The filter.
    /// - Returns: Each skill of the registry that passes the filter, the
    ///   skills that are off included, sorted by id. With no filter, each
    ///   live skill. The filter `is:trashed` gives the Trash, newest first.
    /// - Throws: `SearchQueryError` (INVALID_QUERY) for a filter that is not a
    ///   query, `PageError` for a wrong `first` or `after`, or a `TrashError`
    ///   of the file system.
    func skills(
        context _: SkillsGraphContext, arguments: SkillsGraphSkillsArguments
    ) async throws -> Page<SkillsGraphSkill> {
        try listPage(
            filter: arguments.filter, request: try PageRequest(size: arguments.first, cursor: arguments.after))
    }

    /// Resolves `Query.searchSkills`.
    ///
    /// - Parameter arguments: The query and the page.
    /// - Returns: The page, the skills that are off included.
    /// - Throws: `SearchQueryError` (INVALID_QUERY) for a query or a filter
    ///   that does not parse, `PageError` for a wrong `first` or `after`, or
    ///   the error of the search.
    func searchSkills(
        context _: SkillsGraphContext, arguments: SkillsGraphSearchArguments
    ) async throws -> SkillsGraphSearchPage {
        let contents = registry.skillContents()
        let page = try await search.page(
            arguments.query, filter: arguments.filter, limit: arguments.first ?? ListPaging.defaultSize, cursor: arguments.after, hasSnippets: true,
            visibleIDs: Set(contents.keys))
        // A hit and its item are kept or dropped together, thus the rows and
        // the items agree.
        let found = page.items.compactMap { hit in contents[hit.id].map { (hit, $0) } }
        return SkillsGraphSearchPage(
            items: found.map { hit, content in
                SkillsGraphSearchItem(item: SkillsGraphSkill(content), snippets: hit.snippet.map { [$0.text] } ?? [])
            },
            // The noun of a row is the singular noun of the noun table (the
            // coordinator; registry 9447702).
            rows: found.map { hit, _ in hit.row(noun: skillOperationNoun) },
            nextCursor: page.nextCursor, unknownKeys: page.unknownKeys, total: page.total)
    }

    /// Resolves `Query.skill`.
    ///
    /// - Parameter arguments: The id of the skill.
    /// - Returns: The skill, or `nil` when no skill has the id.
    func skill(context _: SkillsGraphContext, arguments: SkillsGraphSkillArguments) -> SkillsGraphSkill? {
        skill(id: arguments.id.text)
    }

    /// Resolves `Query.diagnostics`.
    ///
    /// - Returns: Each finding of the load of the skills, sorted by the id of
    ///   the skill, and then each finding of the facts file of the user layer
    ///   (`FACTS_ORPHAN`). A skill that does not load has no `Skill`, thus only
    ///   this query gives its finding.
    func diagnostics(context _: SkillsGraphContext, arguments _: NoArguments) async -> [CatalogDiagnostic] {
        registry.catalogDiagnostics
    }
}

// MARK: - The API

/// The Graphiti engine of the `skills` endpoint.
struct SkillsGraphAPI: API {
    /// The root resolver.
    let resolver: SkillsGraphResolver

    /// The schema.
    let schema: Schema<SkillsGraphResolver, SkillsGraphContext>

    /// Takes the shared schema over a resolver, in the mode of its tool
    /// context.
    ///
    /// - Parameter resolver: The root resolver.
    /// - Throws: An error of the schema builder.
    init(resolver: SkillsGraphResolver) throws {
        self.resolver = resolver
        schema = try Self.sharedSchema(mode: resolver.toolContext.mode)
    }

    /// The schemas of the process, one for each mode, built by the first use.
    private static let schemas = OncePerKeyCache<ToolMode, Schema<SkillsGraphResolver, SkillsGraphContext>> { mode in
        try buildSchema(mode: mode)
    }

    /// The count of the builds of the schema of each mode, whoever builds,
    /// for the test that proves each mode builds one time.
    private static let buildCounts = Mutex<[ToolMode: Int]>([:])

    /// Gives the schema of the endpoint in a mode, built the first time in
    /// the process and shared after that: GraphQLSwift never frees the types
    /// of a built schema, thus a schema for each tool is a leak for each
    /// session. The schema depends only on the mode, with no resolver: the
    /// registry, the search and the viewer of a call are the resolver and the
    /// `SkillsGraphContext` of the call, never a part of the schema. The
    /// schema-only group (`SkillsGraph.schemaOnlyGroup(mode:)`) gives its text
    /// with no registry.
    ///
    /// - Parameter mode: The mode of the tools of the host. Only
    ///   `ToolMode.open` has `runScript`.
    /// - Returns: The schema of the mode, the same object for each call.
    /// - Throws: An error of the schema builder.
    static func sharedSchema(mode: ToolMode) throws -> Schema<SkillsGraphResolver, SkillsGraphContext> {
        try schemas.value(for: mode)
    }

    /// The count of the builds of the schema of a mode in this process.
    ///
    /// - Parameter mode: The mode of the tools of the host.
    /// - Returns: Zero before the first use of the mode, and one after it.
    static func schemaBuildCount(mode: ToolMode) -> Int {
        buildCounts.withLock { $0[mode, default: 0] }
    }

    /// Builds the schema of the endpoint in a mode.
    ///
    /// - Parameter mode: The mode of the tools of the host.
    /// - Returns: A new schema.
    /// - Throws: An error of the schema builder.
    private static func buildSchema(mode: ToolMode) throws -> Schema<SkillsGraphResolver, SkillsGraphContext> {
        buildCounts.withLock { $0[mode, default: 0] += 1 }
        let builder = SchemaBuilder(SkillsGraphResolver.self, SkillsGraphContext.self)
            .addToolkitScalars()
            .addToolkitIDScalar()
            .addUnifiedSearchTypes()
            .addDiagnostics(at: SkillsGraphResolver.diagnostics)
            .add {
                Enum(SkillsGraphLayerName.self, as: "SkillLayerName") {
                    Value(.marketplace).description("A cached remote skill marketplace. It is read-only.")
                    Value(.defaults).description("The defaults folder of the host. It is read-only.")
                    Value(.user).description("The user layer, for all projects.")
                    Value(.project).description("The project layer, for this project only.")
                }
                .description("The kind of a layer of the dotfolder stack. A mutation can write only USER and PROJECT.")
                Type(SkillsGraphLayer.self, as: "SkillLayer") {
                    Field("name", at: \.name).description("The kind of the layer.")
                    Field("root", at: \.root).description("The absolute path of the root folder of the layer, or null for a layer with no folder.")
                }
                .description("The layer that gives a skill. The highest layer that holds a skill wins it.")
                Type(SkillsGraphSkill.self, as: "Skill") {
                    Field("id", at: \.id).description("The id of the skill: its directory name.")
                    Field("name", at: \.name).description("The name of the skill, the same text as the id.")
                    Field("description", at: \.description)
                        .description("The rendered description, or an empty text when the skill has none.")
                    Field("parameters", at: \.parameters)
                        .description("The placeholder of each parameter, in order, for example <message> or [env].")
                    Field("layer", at: \.layer).description("The layer that gives the SKILL.md of the skill.")
                    Field("marketplace", at: \.marketplace)
                        .description("The marketplace of the skill, for example name@1a2b3c4, or null for a local skill.")
                    Field("marketplaceId", at: \.marketplaceId)
                        .description("The id of the marketplace that gives the skill, or null for a local skill.")
                    Field("enabled", at: \.enabled)
                        .description("False when the enabled key of the skill turns it off. The model does not see it then.")
                    Field("tags", at: \.tags)
                        .description(
                            "The tags of the skill: the tags of its SKILL.md and the tags of the facts file of the "
                                + "user layer, each tag one time. The filter #tag finds them.")
                    Field("rawDescription", at: \.rawDescription)
                        .description("The description as the SKILL.md gives it, not rendered. An editor shows this text.")
                    Field("body", at: \.body).description("The Markdown body of the SKILL.md, not rendered.")
                    Field("path", at: \.path)
                        .description(
                            "The absolute path of the SKILL.md that gives the skill, in the layer that wins. "
                                + "A client shows the file, for example with Reveal in Finder.")
                    Field("diagnostics", at: \.diagnostics).description("The findings of the load of the skill.")
                    Field("trashID", at: \.trashID)
                        .description("The trash id of a skill in the Trash, or null for a live skill.")
                    Field("trashedAt", at: \.trashedAt)
                        .description("The time of the trash in ISO 8601 and UTC, or null for a live skill.")
                    Field("uncovered", at: \.uncovered)
                        .description(
                            "For a skill in the Trash, the live skill with the same id that now shows from a lower "
                                + "layer. Null when no such copy exists, and for a live skill.")
                }
                .description("One skill on disk, also one that is off.")
                Type(SkillsGraphSearchItem.self, as: "SkillSearchItem") {
                    Field("item", at: \.item).description("The skill.")
                    Field("snippets", at: \.snippets)
                        .description("The parts of the searched text with the words of the query.")
                }
                .description("One skill that a search found.")
                GraphQLPage.objectType(of: SkillsGraphSkill.self, itemType: "Skill")
                Type(SkillsGraphResource.self, as: "SkillResource") {
                    Field("path", at: \.path).description("The path of the file, relative to the skill directory.")
                    Field("kind", at: \.kind)
                        .description("The kind of the file, from its top folder: script, reference, asset or other.")
                    Field("bytes", at: \.bytes).description("The size of the file in bytes.")
                    Field("executable", at: \.executable).description("True when the execute bit of the file is set.")
                }
                .description("One file of the combined view of a skill, from the layer that wins for its path.")
                Type(SkillsGraphResourcePage.self, as: GraphQLPage.typeName(itemType: "SkillResource")) {
                    Field(GraphQLPage.itemsField, at: \.items).description("The files of the page, sorted by path.")
                    Field(GraphQLPage.nextCursorField, at: \.nextCursor)
                        .description("The cursor of the next page, for the argument after. Null on the last page.")
                    Field("total", at: \.total).description("The count of the files of the skill, on each page together.")
                }
                .description("One page of the files of a skill, SKILL.md not included.")
                Type(SkillsGraphResourceContent.self, as: "SkillResourceContent") {
                    Field("id", at: \.id).description("The id of the skill.")
                    Field("path", at: \.path).description("The path of the file, relative to the skill directory.")
                    Field("content", at: \.content)
                        .description("The lines from start to end, as the file has them, not rendered. For a binary file, one sentence.")
                    Field("start", at: \.start).description("The first line of content, from 1. 0 for a binary file.")
                    Field("end", at: \.end).description("The last line of content. 0 for a binary file.")
                    Field("totalLines", at: \.totalLines).description("The count of the lines of the file. 0 for a binary file.")
                    Field("binary", at: \.binary).description("True when the file is not UTF-8 text.")
                    Field("absolutePath", at: \.absolutePath)
                        .description("The absolute path of the winning copy of a binary file. Null for a text file.")
                    Field("byteSize", at: \.byteSize).description("The size of a binary file in bytes. Null for a text file.")
                }
                .description("The lines of one file of a skill, or the location and the size of a binary file.")
                Type(SkillsGraphSearchPage.self, as: "SkillSearchPage") {
                    Field("items", at: \.items).description("The skills, the best match first.")
                    Field("rows", at: \.rows)
                        .description("The row of each skill in the unified search, in the order of items.")
                    Field("nextCursor", at: \.nextCursor)
                        .description("The cursor of the next page, or null on the last page.")
                    Field("unknownKeys", at: \.unknownKeys)
                        .description("The metadata keys of the query that no skill has. They say why a page is empty.")
                    Field(GraphQLPage.totalField, at: \.total)
                        .description("The count of the skills that match the query and the filter, on each page together.")
                }
                .description("One page of a search.")
                Input(UseSkillInput.self) {
                    InputField("id", at: \.id).description("The id of the skill, which is its name.")
                    InputField("arguments", at: \.arguments).description("The arguments of the skill, in order.")
                }
                .description("The skill that useSkill loads, and its arguments.")
                Input(AddSkillInput.self) {
                    InputField("id", at: \.id).description("The id of the new skill: the name of its folder.")
                    InputField("description", at: \.description)
                        .description("The description of the new skill. Omit it only with content.")
                    InputField("body", at: \.body).description("The Markdown body of the new skill. Omit it for no body.")
                    InputField("content", at: \.content)
                        .description("The full text of the SKILL.md, in place of description, body and enabled.")
                    InputField("enabled", at: \.enabled)
                        .description("False to make a skill that is off. Omit it for a skill that is on.")
                    InputField("layer", at: \.layer).description("The layer to write. Omit it for USER.")
                }
                .description("The fields of addSkill.")
                Input(UpdateSkillInput.self) {
                    InputField("id", at: \.id).description("The id of the skill to change.")
                    InputField("description", at: \.description)
                        .description("The new description. Omit it for no change.")
                    InputField("body", at: \.body).description("The new Markdown body. Omit it for no change.")
                    InputField("enabled", at: \.enabled)
                        .description("False to turn the skill off, true to turn it on. Omit it for no change.")
                    InputField("content", at: \.content)
                        .description("The full new text of one file, in place of description, body and enabled.")
                    InputField("path", at: \.path)
                        .description(
                            "The file that content goes to, relative to the skill folder. Omit it for SKILL.md.")
                    InputField("layer", at: \.layer)
                        .description(
                            "The layer to write, which must hold the skill. "
                                + "Omit it for the writable layer of the highest precedence that holds the skill.")
                    InputField("addTags", at: \.addTags)
                        .description(
                            "The tags to add. A tag that the skill has in another spelling does not come again. "
                                + "Omit it for no change.")
                    InputField("removeTags", at: \.removeTags)
                        .description(
                            "The tags to remove, also in another spelling. A tag in addTags and in removeTags "
                                + "gives INVALID_TAGS. Omit it for no change.")
                }
                .description(
                    "The fields of updateSkill. A field that you omit does not change. A skill that is only in a "
                        + "read-only layer takes only enabled, addTags and removeTags, with no layer.")
                Type(IDChange.self, as: "SkillChange") {
                    Field("cursor", at: \.cursor).description("The cursor that resumes after this change.")
                    Field("at", at: \.at).description("The time of the reload that made the change.")
                    Field("added", at: \.added).description("The ids of the skills that the reload added.")
                    Field("changed", at: \.changed)
                        .description("The ids of the skills whose SKILL.md the reload changed, also to turn one off.")
                    Field("removed", at: \.removed).description("The ids of the skills that the reload removed.")
                }
                .description("One reload of the skills of the folder that added, changed or removed a skill.")
            }
            .addQuery {
                Field("cursor", at: SkillsGraphResolver.cursor)
                    .description("The cursor of the newest change of the skills, for changes(after:).")
                Field("skills", at: SkillsGraphResolver.skills) {
                    Argument("filter", at: \.filter).description(SearchQuery.syntaxSummary)
                    Argument(GraphQLPage.firstArgument, at: \.first).defaultValue(ListPaging.defaultSize)
                        .description(ListPaging.firstText)
                    Argument(GraphQLPage.afterArgument, at: \.after).description(ListPaging.afterText)
                }
                .description(
                    "One page of the skills of the folder, also the skills that are off, sorted by id. "
                        + "With a filter, only the skills that pass it, in the same order.")
                Field("searchSkills", at: SkillsGraphResolver.searchSkills) {
                    Argument("query", at: \.query).description(SearchQuery.syntaxSummary)
                    Argument("filter", at: \.filter).description(SearchQuery.syntaxSummary)
                    Argument(GraphQLPage.firstArgument, at: \.first).defaultValue(ListPaging.defaultSize)
                        .description(ListPaging.firstText)
                    Argument(GraphQLPage.afterArgument, at: \.after).description(ListPaging.afterText)
                }
                .description(
                    "The skills that a query finds, also the skills that are off, the best match first. "
                        + "Gives INVALID_QUERY for a wrong query, INVALID_CURSOR for a wrong after, and INVALID_PAGE_SIZE for a first below 1.")
                Field("listResources", at: SkillsGraphResolver.listResources) {
                    Argument("id", at: \.id).description("The id of the skill, which is its name.")
                    Argument(GraphQLPage.firstArgument, at: \.first).defaultValue(ListPaging.defaultSize)
                        .description(ListPaging.firstText)
                    Argument(GraphQLPage.afterArgument, at: \.after).description(ListPaging.afterText)
                }
                .description(
                    "One page of the files of a skill, SKILL.md not included, sorted by path, also for a skill that is off. "
                        + "Gives NOT_FOUND for an unknown id, INVALID_CURSOR for a wrong after, and INVALID_PAGE_SIZE for a first below 1.")
                Field("readResource", at: SkillsGraphResolver.readResource) {
                    Argument("id", at: \.id).description("The id of the skill, which is its name.")
                    Argument("path", at: \.path).description(ResourcePathRules.pathParameterDescription)
                    Argument("start", at: \.start).description("The first line to read, from 1. Leave it out to start at line 1.")
                    Argument("end", at: \.end).description("The last line to read. Leave it out to read to the end of the file.")
                }
                .description(
                    "The lines of one file of a skill, as the file has them, not rendered. "
                        + "Gives NOT_FOUND for an unknown id or file, and INVALID_SKILL for a file that cannot be read.")
                Field("skill", at: SkillsGraphResolver.skill) {
                    Argument("id", at: \.id).description("The id of the skill, which is its name.")
                }
                .description("One skill, or null when no skill has the id.")
            }
            .addMutation {
                Field("useSkill", at: SkillsGraphResolver.useSkill) {
                    Argument("input", at: \.input).description("The skill to load and its arguments.")
                }
                .description(
                    "Loads a skill: gives its rendered body and its files, as `\(UseSkill.modelOp)` of the "
                        + "`\(SkillsTool.toolName)` tool. In the open mode the render runs the shell commands of "
                        + "the body. Gives NOT_FOUND for an id that the tool cannot use.")
                Field("addSkill", at: SkillsGraphResolver.addSkill) {
                    Argument("input", at: \.input).description("The new skill.")
                }
                .description(
                    "Makes a new skill: its folder and its SKILL.md. Gives the skill that wins for the id, "
                        + "or SKILL_EXISTS, SKILL_READ_ONLY, INVALID_SKILL or UNEDITABLE_FILE.")
                Field("updateSkill", at: SkillsGraphResolver.updateSkill) {
                    Argument("input", at: \.input).description("The skill and its changes.")
                }
                .description(
                    "Writes a new description, body, enabled key or tags into the SKILL.md of a skill, or the full text of one file. "
                        + "The enabled key and the tags of a read-only skill go to the facts file of the user layer. "
                        + "Gives the skill that wins for the id, or NOT_FOUND, SKILL_READ_ONLY, INVALID_SKILL, "
                        + "INVALID_TAGS, UNEDITABLE_FILE or FILE_FAILED.")
            }
            .addSubscription {
                SubscriptionField(
                    "changes",
                    at: { (entry: KeyedChangeLogEntry<ChangedIDs, String>) in
                        { (_: SkillsGraphContext, _: SkillsGraphChangesArguments) async throws -> IDChange in
                            IDChange(cursor: entry.cursor, at: entry.at, ids: entry.event)
                        }
                    },
                    atSub: SkillsGraphResolver.changes
                ) {
                    Argument("after", at: \.after)
                        .description("The cursor to resume after, from cursor or a change. Omit it for the new changes only.")
                }
                .description(
                    "One change for each reload that adds, changes or removes a skill. A change means: read "
                        + "its skills again. A client that is behind gets the newest change of each skill. "
                        + "A cursor that cannot resume gives RESYNC_REQUIRED.")
            }
        Self.addTrash(to: builder)
        if mode == .open {
            Self.addRunScript(to: builder)
        }
        return try builder.build()
    }

    /// Adds `runScript` and its type. The schema has them only in the open
    /// mode, because the tool has `run script` only in that mode.
    ///
    /// - Parameter builder: The builder of the schema.
    private static func addRunScript(to builder: SchemaBuilder<SkillsGraphResolver, SkillsGraphContext>) {
        builder
            .add {
                Type(SkillsGraphScriptRun.self, as: "SkillScriptRun") {
                    Field("id", at: \.id).description("The id of the skill.")
                    Field("path", at: \.path).description("The path of the script, relative to the skill directory.")
                    Field("status", at: \.status).description("completed, timed_out or failed.")
                    Field("exitCode", at: \.exitCode)
                        .description("The exit code of the process, or null when it did not exit normally.")
                    Field("durationMs", at: \.durationMs).description("The time of the run, in milliseconds.")
                    Field("lines", at: \.lines).description("The count of the lines of the output, also when output is cut.")
                    Field("output", at: \.output)
                        .description("The lines of the output and of the errors, in order, each as n: text.")
                }
                .description("The result of one run of a script of a skill.")
            }
            .add {
                Input(RunScriptInput.self) {
                    InputField("id", at: \.id).description("The id of the skill, which is its name.")
                    InputField("path", at: \.path)
                        .description("The path of the script, in the scripts folder of the skill, for example scripts/build.sh.")
                    InputField("arguments", at: \.arguments).description("The arguments of the script, in order.")
                    InputField("timeout", at: \.timeout)
                        .description("The time limit of the run in seconds. Leave it out for no limit.")
                }
                .description("The script that runScript runs, its arguments and its time limit.")
            }
            .addMutation {
                Field("runScript", at: SkillsGraphResolver.runScript) {
                    Argument("input", at: \.input).description("The script to run.")
                }
                .description(
                    "Runs a script of a skill, with the gates of the tool: the tool mode and the grant of the skill. "
                        + "Gives NOT_FOUND, INVALID_SKILL or SCRIPT_REFUSED.")
            }
    }
}
