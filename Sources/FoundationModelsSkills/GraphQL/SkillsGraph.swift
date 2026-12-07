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
///   The id is the name of the skill, thus `skill(name:)` is an alias.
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
///   `RESYNC_REQUIRED`. `skillChanges` and `skillsChanges` are aliases of
///   `changes`, and `since` is an alias of `after`.
///
/// - `Mutation.addSkill`, `Mutation.updateSkill` and `Mutation.removeSkill`
///   add, edit and delete a skill in the user layer or the project layer
///   (D190). Each write goes to `SkillWriter`, the writer of the `add skill`,
///   `edit skill` and `remove skill` operations of the `skills` tool, and
///   reloads the registry, thus `changes` gives one `SkillChange` for it. The
///   errors are `NOT_FOUND` of the toolkit and the codes of
///   `SkillsGraphError`: `SKILL_EXISTS`, `SKILL_READ_ONLY` and
///   `INVALID_SKILL`.
/// - Each mutation refuses a viewer with the trust `external` with
///   `EXTERNAL_CLIENT_READ_ONLY` of the toolkit (D251). A device of the user and the agent can make a change.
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

    /// The other names that a call can write for the names of the schema:
    /// the aliases of `NounAliasTable.skill`, the table that the resolver of
    /// the `skills` tool reads too.
    static let rules = GraphQLNameRules(nouns: [.skill])

    /// The name of the endpoint.
    public let name = endpointName

    /// The version of the schema. Version 2 has no marketplace field (D249).
    public let version = "2"

    /// The scope of the endpoint: the folder of a session.
    public let scope = GraphQLEndpointScope.sessionFolder

    /// The Graphiti engine of the endpoint.
    private let api: SkillsGraphAPI

    /// The feed that appends one event to the change log for each reload of
    /// the registry that changes a skill. The endpoint owns it, and its
    /// deinit stops the feed.
    ///
    /// Held for its lifetime only: the deinit of the endpoint releases it,
    /// and its own deinit cancels the feed task; periphery sees no read.
    // periphery:ignore
    private let feed: SkillChangeFeed

    /// Makes the endpoint over a registry, with a new change log of the
    /// default size.
    ///
    /// - Parameter registry: The registry whose skills the endpoint gives. Each
    ///   call reads its current catalog generation, and each reload feeds the
    ///   change log.
    /// - Throws: An error of the schema builder.
    public convenience init(registry: SkillsRegistry) throws {
        try self.init(registry: registry, changeLog: ChangeLog())
    }

    /// Makes the endpoint over a registry and a change log, with a search of
    /// its own that uses no model.
    ///
    /// A test gives a small change log, so that a cursor can fall out of its
    /// buffer.
    ///
    /// - Parameters:
    ///   - registry: The registry whose skills the endpoint gives.
    ///   - changeLog: The change log of the endpoint. The endpoint is its one
    ///     writer.
    /// - Throws: An error of the schema builder.
    convenience init(registry: SkillsRegistry, changeLog: ChangeLog<ChangedIDs>) throws {
        let agent = SkillSearchAgent(searcher: MetadataSearcher(items: registry.searchItems(), mode: .retrieval))
        try self.init(search: SkillSearch(agent: agent, registry: registry), changeLog: changeLog)
    }

    /// Makes the endpoint over the search of a `skills` tool, thus the tool
    /// and the endpoint give the same items for the same query.
    ///
    /// - Parameters:
    ///   - search: The search, with the registry whose skills the endpoint
    ///     gives.
    ///   - changeLog: The change log of the endpoint. The endpoint is its one
    ///     writer.
    /// - Throws: An error of the schema builder.
    init(search: SkillSearch, changeLog: ChangeLog<ChangedIDs>) throws {
        api = try SkillsGraphAPI(
            resolver: SkillsGraphResolver(registry: search.registry, search: search, changeLog: changeLog))
        feed = SkillChangeFeed(registry: search.registry, changeLog: changeLog)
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
    ///     the call before it reaches the endpoint of that folder. Each
    ///     mutation refuses a client with the trust `external`.
    /// - Returns: The GraphQL response as JSON text.
    /// - Throws: A fault that is not a GraphQL error.
    public func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        try await api.respond(
            to: query, variables: variables, operationName: operationName, rules: Self.rules,
            formattedWith: .sortedKeys, context: SkillsGraphContext(viewer: viewer))
    }

    /// Starts one GraphQL subscription.
    ///
    /// `changes(after:)` gives one response for each change after the
    /// cursor. A cursor that the change log cannot resume after gives one
    /// final response with `RESYNC_REQUIRED`, and the stream then ends.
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
            to: query, variables: variables, operationName: operationName, rules: Self.rules,
            formattedWith: .sortedKeys, context: SkillsGraphContext(viewer: viewer))
    }
}
