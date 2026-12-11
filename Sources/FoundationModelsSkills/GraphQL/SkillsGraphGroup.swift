import FoundationModelsExtras
import GraphQL

/// The group `skills` of the unified GraphQL namespace of a host (Extras
/// `docs/SHARED-SURFACES.md`, "The unified namespace", parts 3 to 5).
///
/// Each field of the group delegates to a root field of this endpoint, thus
/// the endpoint, its resolvers and its goldens do not change.
extension SkillsGraph {
    /// The columns of the catalog noun `skill`.
    static let catalogColumns: Set<GraphQLCatalogColumn> = [
        .layer, .enabled, .diagnostics, .content, .path, .search, .tags, .trash,
    ]

    /// The Swift package that gives the group.
    static let owner = "FoundationModelsSkills"

    /// The name hints of the group, in the names of the group: `Query` and
    /// `Mutation` mean the root fields of the group, for example
    /// `SkillsMutation` in the one composed schema of a host. A hint gives
    /// the real name of a wrong name that is too far by spelling for the
    /// nearest search. The wrong name still fails.
    ///
    /// - `get` gives `show`, and `show(name:)` gives `id`.
    /// - `create` gives `add`, and `edit`, the verb of the tool, gives
    ///   `update`.
    /// - `remove` and `delete` give `trash`: a skill has no remove.
    /// - `name` in each `input` that names one skill gives `id`
    ///   (``idInputHints``).
    static let groupNameHints = idInputHints.merging([
        "Query.get": "show",
        "Query.show.name": idName,
        "Mutation.create": "add",
        "Mutation.edit": "update",
        "Mutation.remove": "trash",
        "Mutation.delete": "trash",
    ]) { input, _ in input }

    /// The group of this endpoint.
    ///
    /// The standard fields come from the noun table and the columns: `list`,
    /// `show`, `search`, `diagnostics`, `cursor`, `add`, `update`, `trash`,
    /// `restore` and `emptyTrash`. `update(input: { id, enabled })` turns a
    /// skill on and off, and `addTags` and `removeTags` of `update` tag it.
    /// `listResources` and `readResource` are the declared fields that are
    /// not standard: their noun is `resource`, not `skill`, thus they keep
    /// their names. `useSkill` and `runScript` have no group field: a model
    /// does that work with the tool, and the app never shows it (the user,
    /// 2026-12-08, TestudoApp `features/catalog-contract.md`, the tool
    /// table). The group is a `.catalog`
    /// group, so it has `skillsChanged` and `cursor`, and its texts are the
    /// texts that Extras makes from the noun table. The group gives this
    /// endpoint for each session, because one endpoint serves one session
    /// folder.
    public var catalogGroup: GraphQLCatalogGroup {
        Self.group(sdl: schema, fieldMarks: fieldMarks) { [self] _ in self }
    }

    /// The group of this endpoint with no registry: the same schema text,
    /// field marks, fields, feeds and name hints as ``catalogGroup`` of an
    /// endpoint of the `skills` tool in `mode`. It opens no store, starts no
    /// task and reads no file. A host composes its schema from it before a
    /// session exists, and binds the endpoint of a session at the call with
    /// `GraphQLCatalogGroup.with(endpoint:)`. Until then, the endpoint of the
    /// group refuses each call (`SchemaOnlyGraphQLEndpoint` of Extras).
    ///
    /// The schema depends on the mode: only `ToolMode.open` has `runScript`.
    /// Thus the mode is required, and has no default.
    ///
    /// - Parameter mode: The mode of the tools of the host, which is also the
    ///   mode of each registry of the host.
    /// - Returns: The group.
    /// - Throws: An error of the schema builder.
    public static func schemaOnlyGroup(mode: ToolMode) throws -> GraphQLCatalogGroup {
        let executable = try SkillsGraphAPI.makeSchema(mode: mode).schema
        let sdl = printSchema(schema: executable)
        let descriptors = SkillsTool.operationDescriptors(for: mode)
        // The marks before the derivation, as an endpoint with no tool has
        // them: the derivation reads only the fields of the group.
        let firstGroup = schemaOnlyGroup(
            sdl: sdl, executableSchema: executable,
            fieldMarks: GraphQLFieldMarks(operationMarks(descriptors: descriptors)))
        return schemaOnlyGroup(
            sdl: sdl, executableSchema: executable,
            fieldMarks: derivedFieldMarks(of: firstGroup, toolName: SkillsTool.toolName, descriptors: descriptors))
    }

    /// Makes the group with a schema-only endpoint of `sdl` and
    /// `fieldMarks`.
    ///
    /// - Parameters:
    ///   - sdl: The schema of the endpoint in SDL.
    ///   - executableSchema: The schema that the resolvers run on, built in
    ///     Swift: the gate reads it, and not the SDL.
    ///   - fieldMarks: The marks of the root fields of the endpoint.
    /// - Returns: The group.
    private static func schemaOnlyGroup(
        sdl: String, executableSchema: GraphQLSchema, fieldMarks: GraphQLFieldMarks
    ) -> GraphQLCatalogGroup {
        let endpoint = SchemaOnlyGraphQLEndpoint(
            name: endpointName, version: schemaVersion, scope: endpointScope, schema: sdl,
            executableSchema: executableSchema, fieldMarks: fieldMarks, nameHints: nameHints)
        return group(sdl: sdl, fieldMarks: fieldMarks) { _ in endpoint }
    }

    /// Makes the group from the values that depend on the endpoint: the
    /// other values are the same for each endpoint of this type.
    ///
    /// - Parameters:
    ///   - sdl: The schema of the endpoint in SDL.
    ///   - fieldMarks: The marks of the root fields of the endpoint.
    ///   - endpoint: Gives the endpoint of the group.
    /// - Returns: The group.
    private static func group(
        sdl: String, fieldMarks: GraphQLFieldMarks,
        endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint
    ) -> GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: endpointName,
            owner: owner,
            noun: .skill,
            scope: endpointScope,
            form: .catalog,
            sdl: sdl,
            standardFields: GraphQLCatalogGroup.standardFields(of: .skill, columns: catalogColumns),
            declaredExtraFields: [
                GraphQLCatalogGroup.ExtraField(root: .query, packageField: "listResources", verb: "list", noun: "resource"),
                GraphQLCatalogGroup.ExtraField(root: .query, packageField: "readResource", verb: "read", noun: "resource"),
            ],
            nameHints: groupNameHints,
            feeds: GraphQLCatalogGroup.feeds(ofGroup: endpointName),
            fieldMarks: fieldMarks,
            endpoint: endpoint)
    }
}
