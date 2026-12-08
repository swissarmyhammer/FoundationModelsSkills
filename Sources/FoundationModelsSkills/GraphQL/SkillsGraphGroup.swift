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

    /// The Swift package that gives the group.
    static let owner = "FoundationModelsSkills"

    /// The root fields of the endpoint that run the work of a skill. They
    /// have no field in the group: a model does that work with the tool, and
    /// the app never shows it (the user, 2026-12-08, TestudoApp
    /// `features/catalog-contract.md`, the tool table).
    static let toolOnlyFields: Set<String> = ["useSkill", "runScript"]

    /// The group of this endpoint.
    ///
    /// The standard fields come from the noun table and the columns: `list`,
    /// `show`, `search`, `diagnostics`, `cursor`, `add`, `update`, `trash`,
    /// `restore` and `emptyTrash`. `update(input: { id, enabled })` turns a
    /// skill on and off, and `addTags` and `removeTags` of `update` tag it.
    /// `listResources` and `readResource` are the declared fields that are
    /// not standard: their noun is `resource`, not `skill`, thus they keep
    /// their names. ``toolOnlyFields`` have no group field. The group is a `.catalog`
    /// group, so it has `skillsChanged` and `cursor`, and its texts are the
    /// texts that Extras makes from the noun table. The group gives this
    /// endpoint for each session, because one endpoint serves one session
    /// folder.
    public var catalogGroup: GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: Self.endpointName,
            owner: Self.owner,
            noun: .skill,
            scope: scope,
            form: .catalog,
            sdl: schema,
            standardFields: GraphQLCatalogGroup.standardFields(of: .skill, columns: Self.catalogColumns),
            declaredExtraFields: [
                GraphQLCatalogGroup.ExtraField(root: .query, packageField: "listResources", verb: "list", noun: "resource"),
                GraphQLCatalogGroup.ExtraField(root: .query, packageField: "readResource", verb: "read", noun: "resource"),
            ],
            feeds: GraphQLCatalogGroup.feeds(ofGroup: Self.endpointName),
            fieldMarks: fieldMarks,
            endpoint: { [self] _ in self })
    }
}
