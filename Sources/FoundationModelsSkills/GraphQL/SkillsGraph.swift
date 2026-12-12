import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL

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

    /// The scope of the endpoint: the folder of a session.
    public let scope = endpointScope

    /// The scope of each endpoint of this type: the folder of a session.
    static let endpointScope = GraphQLEndpointScope.sessionFolder

    /// The Graphiti engine of the endpoint: its resolver is its own, and its
    /// schema is the one that each endpoint of the mode shares.
    let api: SkillsGraphAPI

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
        try self.init(context: context)
    }

    /// Makes the endpoint over the context of a `skills` tool, thus the tool
    /// and the endpoint give the same items for the same query, and
    /// `useSkill` and `runScript` run the operations of the tool with the
    /// same mode and the same gates.
    ///
    /// The endpoint takes the schema of its mode from the one that the
    /// process shares (`SkillsGraphAPI.sharedSchema(mode:)`), and its
    /// registry, search and change log are its own resolver. The endpoint
    /// makes its change log, and it is the one writer of the log. The log
    /// keeps the newest change of each skill id, thus it needs no capacity.
    ///
    /// - Parameter context: The context of the tool, with the registry whose
    ///   skills the endpoint gives and its search.
    /// - Throws: An error of the schema builder.
    init(context: SkillsToolContext) throws {
        let changeLog = KeyedChangeLog<ChangedIDs, String>()
        api = try SkillsGraphAPI(
            resolver: SkillsGraphResolver(
                registry: context.registry, search: context.search, toolContext: context, changeLog: changeLog))
        feed = SkillChangeFeed(registry: context.registry, changeLog: changeLog)
    }

    /// The name hints of the corrections of a wrong name: the same hints
    /// that `execute` and `subscribe` give to the engine.
    public var nameHints: [String: String] {
        Self.nameHints
    }

    /// The schema of the endpoint in SDL.
    public var schema: String {
        api.sdl
    }

    /// Runs one GraphQL document.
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
