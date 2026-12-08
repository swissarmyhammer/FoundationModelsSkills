import FoundationModelsExtras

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

    /// The name of the field of the group that delegates to `useSkill`: the
    /// noun is the group, thus the field is the verb only.
    static let useGroupField = "use"

    /// The root field of the endpoint that loads a skill.
    static let useField = "useSkill"

    /// The root field of the endpoint that runs a script of a skill. The
    /// schema has it in the open mode only.
    static let runScriptField = "runScript"

    /// The root fields of the endpoint that read the files of a skill. Their
    /// noun is `resource`, not `skill`, thus the group keeps their names.
    static let resourceFields = ["listResources", "readResource"]

    /// The group of this endpoint.
    ///
    /// The standard fields come from the noun table and the columns: `list`,
    /// `show`, `search`, `diagnostics`, `cursor`, `add`, `update`, `trash`,
    /// `restore` and `emptyTrash`. `update(input: { id, enabled })` turns a
    /// skill on and off, and `addTags` and `removeTags` of `update` tag it.
    /// `use`, `runScript`, `listResources` and `readResource` are the fields
    /// of the noun that are not standard. `runScript` is in the group only
    /// when the schema has it: in the open mode. The group is a `.catalog`
    /// group, so it has `skillsChanged` and `cursor`, and its texts are the
    /// texts that Extras makes from the noun table. The group gives this
    /// endpoint for each session, because one endpoint serves one session
    /// folder.
    public var catalogGroup: GraphQLCatalogGroup {
        let scriptFields = fieldMarks["Mutation.\(Self.runScriptField)"] == nil
            ? [:] : [Self.runScriptField: Self.runScriptField]
        return GraphQLCatalogGroup(
            name: Self.endpointName,
            noun: .skill,
            scope: scope,
            form: .catalog,
            sdl: schema,
            standardFields: GraphQLCatalogGroup.standardFields(of: .skill, columns: Self.catalogColumns),
            extraFields: GraphQLCatalogGroup.Fields(
                query: Dictionary(uniqueKeysWithValues: Self.resourceFields.map { ($0, $0) }),
                mutation: [Self.useGroupField: Self.useField].merging(scriptFields) { use, _ in use }),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: Self.endpointName),
            fieldMarks: fieldMarks,
            endpoint: { [self] _ in self })
    }
}
