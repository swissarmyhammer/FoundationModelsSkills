import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL
import Synchronization

/// The `skills` GraphQL endpoint (SK-5): the skills of one registry for the
/// clients of a host, under the endpoint conventions of EXTRAS-9.
///
/// The endpoint has the session folder scope: a registry comes from the
/// dotfolder stack of the working folder of a session, thus one endpoint
/// over one registry serves one folder. A host keeps one endpoint for each
/// folder, and checks the folder of each call itself.
///
/// - `Query.skills` gives each skill that loads, the skills that their
///   `enabled` key turns off included, each with `enabled`. The model
///   surface of the `skills` tool keeps its own filter: it shows only the
///   skills that are on.
/// - `Query.skill(id:)` gives one skill, or `null` when no skill has the id.
///   The id is the name of the skill.
/// - `Query.diagnostics` gives each finding of the load of the skills, and
///   `Skill.diagnostics` gives the findings of one skill (D251). A skill that
///   does not load is only in `Query.diagnostics`.
/// - `Query.skills` gives one page of the skills, and `Query.searchSkills`
///   gives one page of a search, with the query syntax of the metadata
///   registry. The default page size is 10. The errors are `INVALID_QUERY`
///   for a wrong query, `INVALID_CURSOR` for a wrong `after`, and
///   `INVALID_PAGE_SIZE` for a `first` below 1.
/// - `Query.cursor` and `Subscription.changes(after:)` give the changes of
///   the skills (rule 9): one `SkillChange` for each reload of the registry
///   that adds, changes or removes a skill, the skills that are off included.
///   A cursor that the change log cannot resume after gives
///   `RESYNC_REQUIRED`.
///
/// - `Mutation.addSkill`, `Mutation.updateSkill` and `Mutation.trashSkill`
///   add, edit and move to the Trash a skill in the user layer or the project
///   layer (D190). `Mutation.restoreSkill` puts a skill back from the Trash,
///   and `Mutation.emptyTrash` deletes trashed skills for good. Each write
///   goes to `SkillWriter`, the writer of the operations of the `skills`
///   tool, and a write that changes the catalog reloads the registry, thus
///   `changes` gives one `SkillChange` for it. The errors are `NOT_FOUND`
///   of the toolkit and the codes of `SkillsGraphError`: `SKILL_EXISTS`,
///   `SKILL_READ_ONLY` and `INVALID_SKILL`.
/// - `Skill.tags` gives the effective tags of a skill, and `addTags` and
///   `removeTags` of `updateSkill` change them. `enable skill`, `disable
///   skill`, `tag skill` and `untag skill` of the tool have no root field of
///   their own: `enabled`, `addTags` and `removeTags` of `updateSkill` do
///   their work. A read-only skill keeps its tags and its `enabled` value in
///   the facts file of the user layer.
/// - Each client with a valid token has full access: there is one kind of
///   connection (decision of the user, 2026-12-08).
/// - A document is strict: the endpoint rewrites no name. A wrong field,
///   argument or `input` field fails validation with
///   `GRAPHQL_VALIDATION_FAILED`, and `extensions.correction` names the
///   nearest real names and the real name of a name hint (``nameHints``).
///
/// The endpoint has no marketplace field: the `marketplaces` endpoint of
/// `FoundationModelsMarketplaces` has them (D249). `Skill.marketplaceId` is the
/// id of an item of that endpoint.
///
/// The endpoint is a class because its identity is part of its contract:
/// one endpoint serves one registry, with one change log. `SkillsTool.make(context:)`
/// makes it one time, and each copy and each fork of the `skills` tool gives
/// that same instance, and thus that same change log, through
/// `GraphQLEndpointTool`.
public final class SkillsGraph: GraphQLEndpoint {
    /// The name of the endpoint: the noun of the `skills` tool.
    public static let endpointName = "skills"

    /// The name hints of the endpoint, for the correction of a wrong name
    /// (`GraphQLNameCorrection` of Extras): the real name of a wrong name
    /// that is too far by spelling for the nearest search. A hint only adds
    /// text to the correction. The wrong name still fails.
    ///
    /// - `skill(name:)` gives `id`, and so does `name` in each `input` that
    ///   names one skill (``idInputHints``).
    /// - `createSkill` gives `addSkill`: the nearest search gives
    ///   `updateSkill`, `trashSkill` and `restoreSkill`.
    /// - `removeSkill` and `deleteSkill` give `trashSkill`: a skill has no
    ///   remove, because a removal is a trash.
    ///
    /// The nearest search finds the real name of each other name that the
    /// endpoint once rewrote, for example `skill` for `getSkill` and
    /// `updateSkill` for `editSkill`, thus they need no hint.
    static let nameHints = idInputHints.merging([
        "Query.skill.name": idName,
        "Mutation.createSkill": "addSkill",
        "Mutation.removeSkill": TrashSkill.mutation,
        "Mutation.deleteSkill": TrashSkill.mutation,
    ]) { input, _ in input }

    /// The hints of `name` for `id` in each `input` that names one skill:
    /// the id of a skill is its name, and `Skill.name` has the same value.
    /// The `input` types keep their names in the one composed schema of a
    /// host, thus the group gives these hints too.
    static let idInputHints = Dictionary(
        uniqueKeysWithValues: [AddSkillInput.self, UpdateSkillInput.self, TrashSkillInput.self, RestoreSkillInput.self]
            .map { input in ("\(String(describing: input)).name", idName) })

    /// The name of the argument and of the `input` field that names one
    /// skill.
    static let idName = "id"

    /// The name of the endpoint.
    public let name = endpointName

    /// The version of the schema. Version 2 has no marketplace field (D249).
    /// Version 3: `skills` and `diagnostics` give pages, and `useSkill`,
    /// `runScript`, `listResources` and `readResource` are new. Version 4:
    /// `Skill.tags`, and `addTags` and `removeTags` of `updateSkill`, are new.
    public let version = schemaVersion

    /// The version of the schema of each endpoint of this type: see
    /// ``version``.
    static let schemaVersion = "4"

    /// The marks of the root fields: each field names the declared
    /// operations of its work, with their facts, thus the rule gate reads the
    /// facts of the operation and a plain edit is a `change` only.
    ///
    /// The tool gives itself to `deriveFieldMarks(from:)` when it is made:
    /// then Extras derives the marks from the group and the tool. Before
    /// that, and for an endpoint with no tool, the marks name the operation
    /// of each field of `operationFields`.
    public var fieldMarks: GraphQLFieldMarks {
        marks.withLock { $0 }
    }

    /// The marks of the root fields.
    private let marks: Mutex<GraphQLFieldMarks>

    /// The root fields whose mark comes from their operation of the tool,
    /// not from the group: the work of a skill, which is tool only and has no
    /// field in the group (the user, 2026-12-08), and `listResources`, whose
    /// page parameters have other names in the endpoint (`first` and
    /// `after`), which a declared extra field does not give.
    ///
    /// `useSkill` and `runScript` stay root fields of this endpoint: the
    /// endpoint is the delegate of the group, and a host can still call them
    /// on it. Their operations are not in the field view, thus their marks
    /// come from all the operations of the tool. The gate refuses a mutation
    /// with no mark (`UNMARKED_MUTATION`).
    private static let ownMarkFields = ["Mutation.useSkill", "Mutation.runScript", "Query.listResources"]

    /// The mutation fields of the group, by their names in the group, that
    /// only a person can select, and that a child run cannot select: none.
    /// The user's decision D100 (a) (TestudoApp/features/decisions.md): the
    /// agent can do each thing that the user can do in the UI. A model and a
    /// child run could add, change and remove a skill before 2026-12-09,
    /// with the rule gate of the host, thus the marks state that.
    static let personOnlyGroupFields: Set<String> = []

    /// The root field that gives the cursor of the newest change. It only
    /// reads and runs no operation of the tool, thus its mark names none, as
    /// the mark of a feed.
    private static let cursorField = "Query.cursor"

    /// Derives the marks of the root fields from the group and the field
    /// view of the tool (`OperationDescribing.fieldOperationDescriptors`:
    /// each operation that is in the group), and keeps the marks of the
    /// fields of `ownMarkFields`, so that no root field, no feed and no field
    /// that gives content has no mark.
    ///
    /// A GraphQL-only operation is not in the model view of the tool, and it
    /// stays behind its field with its mark.
    ///
    /// - Parameter tool: The `skills` tool of this endpoint.
    func deriveFieldMarks(from tool: any OperationDescribing) {
        let derived = Self.derivedFieldMarks(
            of: catalogGroup, toolName: tool.name, descriptors: tool.operationDescriptors)
        marks.withLock { $0 = derived }
    }

    /// Derives the marks of the root fields from `group` and the
    /// descriptors of the operations of the tool, as
    /// ``deriveFieldMarks(from:)`` tells. The tool and the schema-only group
    /// (``schemaOnlyGroup(mode:)``) read this one derivation.
    ///
    /// - Parameters:
    ///   - group: The group whose standard fields the marks name.
    ///   - toolName: The name of the tool.
    ///   - descriptors: The descriptors of each operation of the tool, in
    ///     its mode. The group fields read the field view: each descriptor
    ///     whose exposure includes GraphQL.
    /// - Returns: The marks.
    static func derivedFieldMarks(
        of group: GraphQLCatalogGroup, toolName: String, descriptors: [OperationDescriptor]
    ) -> GraphQLFieldMarks {
        var derived = group.derivedFieldMarks(
            toolName: toolName, descriptors: descriptors.filter(\.exposure.includesGraphQL),
            personOnly: personOnlyGroupFields, parentOnly: personOnlyGroupFields)
        let own = operationMarks(descriptors: descriptors)
        for coordinate in ownMarkFields {
            derived[coordinate] = own[coordinate]
        }
        derived[cursorField] = GraphQLFieldMark()
        return GraphQLFieldMarks(derived)
    }

    /// The scope of the endpoint: the folder of a session.
    public let scope = endpointScope

    /// The scope of each endpoint of this type: the folder of a session.
    static let endpointScope = GraphQLEndpointScope.sessionFolder

    /// The Graphiti engine of the endpoint.
    private let api: SkillsGraphAPI

    /// The schema that the gate of the direct door reads, built one time from
    /// the schema of ``api``.
    private let gateSchema: GraphQLGateSchema

    /// The feed that appends one event to the change log for each reload of
    /// the registry that changes a skill. The endpoint owns it, and its
    /// deinit stops the feed.
    ///
    /// Held for its lifetime only: the deinit of the endpoint releases it,
    /// and its own deinit cancels the feed task; periphery sees no read.
    // periphery:ignore
    private let feed: SkillChangeFeed

    /// Makes the endpoint over a registry, with a search of its own that uses
    /// no model.
    ///
    /// - Parameter registry: The registry whose skills the endpoint gives. Each
    ///   call reads its current catalog generation, and each reload feeds the
    ///   change log.
    /// - Throws: An error of the schema builder, or the error of the mode of
    ///   the registry (`ToolMode.validate(probe:)`).
    public convenience init(registry: SkillsRegistry) throws {
        let agent = SkillSearchAgent(searcher: MetadataSearcher(items: registry.searchItems(), mode: .retrieval))
        let context = try SkillsToolContext(registry: registry, searchAgent: agent, mode: registry.mode)
        try self.init(context: context, descriptors: SkillsTool.operationDescriptors(for: context))
    }

    /// Makes the endpoint over the context of a `skills` tool, thus the tool
    /// and the endpoint give the same items for the same query, and
    /// `useSkill` and `runScript` run the operations of the tool with the
    /// same mode and the same gates.
    ///
    /// The endpoint makes its change log, and it is the one writer of the
    /// log. The log keeps the newest change of each skill id, thus it needs
    /// no capacity.
    ///
    /// - Parameters:
    ///   - context: The context of the tool, with the registry whose skills
    ///     the endpoint gives and its search.
    ///   - descriptors: The operations of the tool, which the field marks
    ///     name.
    /// - Throws: An error of the schema builder.
    init(context: SkillsToolContext, descriptors: [OperationDescriptor]) throws {
        let changeLog = KeyedChangeLog<ChangedIDs, String>()
        api = try SkillsGraphAPI(
            resolver: SkillsGraphResolver(
                registry: context.registry, search: context.search, toolContext: context, changeLog: changeLog))
        gateSchema = GraphQLGateSchema(schema: api.schema.schema)
        feed = SkillChangeFeed(registry: context.registry, changeLog: changeLog)
        marks = Mutex(GraphQLFieldMarks(Self.operationMarks(descriptors: descriptors)))
    }

    /// The root field of each operation of the tool, by the op of the
    /// operation, and the parameters whose name in the endpoint is another
    /// name.
    private static let operationFields: [(coordinate: String, op: String, renamed: [String: String])] = [
        ("Query.skills", "list skills", pageRenames),
        ("Query.searchSkills", "search skills", pageRenames),
        ("Query.skill", "show skill", [:]),
        ("Query.listResources", "list resource", pageRenames),
        ("Query.readResource", "read resource", [:]),
        ("Query.diagnostics", "list diagnostics", pageRenames),
        ("Mutation.addSkill", "add skill", [:]),
        ("Mutation.updateSkill", "edit skill", [:]),
        ("Mutation.\(TrashSkill.mutation)", TrashSkill.opString, [:]),
        ("Mutation.\(RestoreSkill.mutation)", RestoreSkill.opString, [:]),
        ("Mutation.\(EmptyTrash.mutation)", EmptyTrash.opString, [:]),
        ("Mutation.useSkill", "use skill", [:]),
        ("Mutation.runScript", "run script", [:]),
    ]

    /// The names of the page parameters: `limit` and `cursor` in the tool,
    /// `first` and `after` in the endpoint.
    private static let pageRenames = PageParameter.renames

    /// The root fields that run no operation of the tool. They only read.
    private static let readFieldsWithNoOperation = ["Query.cursor", "Subscription.changes"]

    /// Makes the marks of the root fields.
    ///
    /// A field whose operation the tool does not have in its mode (`run
    /// script` in the sandboxed mode) has no mark, and the schema has no
    /// such field.
    ///
    /// - Parameter descriptors: The operations of the tool in its mode.
    /// - Returns: The marks.
    static func operationMarks(descriptors: [OperationDescriptor]) -> [String: GraphQLFieldMark] {
        var marks: [String: GraphQLFieldMark] = [:]
        for field in operationFields {
            guard let descriptor = descriptors.first(where: { $0.opString == field.op }) else { continue }
            let operation = GraphQLFieldOperation(
                tool: SkillsTool.toolName, descriptor: descriptor, renamedParameters: field.renamed)
            if field.coordinate.hasPrefix("Mutation.") {
                // D100 (a): a model and a child run can run each mutation of the skills tool.
                marks[field.coordinate] = GraphQLFieldMark(operation: operation, parentOnly: false, personOnly: false)
            } else {
                marks[field.coordinate] = GraphQLFieldMark(operation: operation)
            }
        }
        for coordinate in readFieldsWithNoOperation {
            marks[coordinate] = GraphQLFieldMark()
        }
        return marks
    }

    /// The name hints of the corrections of a wrong name: the same hints
    /// that `execute` and `subscribe` give to the engine and to the gate.
    public var nameHints: [String: String] {
        Self.nameHints
    }

    /// The schema of the endpoint in SDL.
    public var schema: String {
        api.sdl
    }

    /// The schema that the resolvers run on, built in Swift: the gate reads
    /// it, and not the SDL.
    public var executableSchema: GraphQLSchema? {
        api.schema.schema
    }

    /// Runs one GraphQL document.
    ///
    /// The gate of Extras runs first, with `refusesUnknownCaller`: a mutation
    /// of a call with no viewer and no `ToolContext` gets `UNKNOWN_CALLER`,
    /// and its resolver does no work. A host that calls this endpoint
    /// directly, outside the composed endpoint, thus gets the same refusal.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent.
    ///     Each client sees the same skills: the host checks the folder of
    ///     the call before it reaches the endpoint of that folder.
    /// - Returns: The GraphQL response as JSON text.
    /// - Throws: A fault that is not a GraphQL error.
    public func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        // A resolver does not see the viewer, thus the gate makes the refusal of a mutation of a call whose origin
        // is not known: no viewer, and no `ToolContext`. A call in the `ToolContext` of a session with a parent
        // session is a child run.
        if let denial = await GraphQLGate.check(
            query: query, variables: variables, operationName: operationName, endpoint: self, schema: gateSchema,
            viewer: viewer, checks: [], isChildRun: ToolContext.current?.parentSessionID != nil, refusesUnknownCaller: true,
            nameHints: Self.nameHints)
        {
            return try denial.responseJSON()
        }
        return try await api.respond(
            to: query, variables: variables, operationName: operationName, nameHints: Self.nameHints,
            formattedWith: .sortedKeys, context: SkillsGraphContext())
    }

    /// Starts one GraphQL subscription.
    ///
    /// `changes(after:)` gives one response for each change after the
    /// cursor that is still the newest change of one of its skills. A cursor
    /// that the change log cannot resume after gives one final response with
    /// `RESYNC_REQUIRED`, and the stream then ends.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent.
    /// - Returns: The GraphQL response of each event as JSON text.
    /// - Throws: A fault that is not a GraphQL error.
    public func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await api.subscribe(
            to: query, variables: variables, operationName: operationName, nameHints: Self.nameHints,
            formattedWith: .sortedKeys, context: SkillsGraphContext())
    }
}
