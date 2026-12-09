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
            nameHints: Self.groupNameHints,
            feeds: GraphQLCatalogGroup.feeds(ofGroup: Self.endpointName),
            fieldMarks: fieldMarks,
            endpoint: { [self] _ in self })
    }
}
