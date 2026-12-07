import FoundationModelsExtras

extension NounAliasTable {
    /// The names and the aliases of the noun `skill`, for the `skills` tool
    /// and for the `skills` GraphQL endpoint (D250, D251).
    ///
    /// The resolver of `SkillsTool` and the name rules of `SkillsGraph` both
    /// read this one table, thus the two sides accept the same names. The
    /// catalog table of Extras gives each name of the catalog contract, for
    /// example `name` for `id`, `create` for `add`, `showSkill` for `skill`,
    /// and `find` for `search`. This table adds only the verbs that are special
    /// to a skill: `discover` for `search`, and `call` and `invoke` for `use`.
    ///
    /// `run` is not an alias of `use`: it is the verb of `run script`.
    /// The tool name of the page size of `list resource`.
    private static let listResourceLimitName = "limit"

    /// The tool name of the cursor of `list resource`.
    private static let listResourceCursorName = "cursor"

    /// The aliases that ``skill`` gives a parameter of a skill operation,
    /// for example `name`, `skillName`, `skillId` and `skillID` for `id`.
    ///
    /// An operation whose noun is not `skill`, such as `list resource` or
    /// `run script`, gets no alias from ``skill``, because the resolver finds
    /// a table by the noun of the operation. Its `id` and its `path` are
    /// still the id and a path of a skill, as in the endpoint, thus it
    /// declares these aliases.
    ///
    /// - Parameter name: The name of the parameter.
    /// - Returns: The aliases, or none.
    static func skillAliases(ofParameter name: String) -> [String] {
        skill.parameters[name] ?? []
    }

    static let skill: NounAliasTable = {
        var table = makeCatalog(singular: skillOperationNoun, plural: SkillsTool.toolName)
        table.verbs[SearchSkill.verb, default: []].append("discover")
        table.verbs[UseSkill.verb] = ["call", "invoke"]
        // `listResources` gives a page, thus its arguments `first` and
        // `after` take the names of the tool, `limit` and `cursor`, as the
        // list and the search of a skill do.
        table.arguments["Query.listResources"] = [
            GraphQLPage.firstArgument: [listResourceLimitName], GraphQLPage.afterArgument: [listResourceCursorName],
        ]
        // The root fields of the work verbs and of the files of a skill are
        // fields of the noun too, thus the aliases of `id` reach their
        // arguments and their `input` fields. They have no other name.
        table.rootFields["Query", default: [:]]["listResources"] = []
        table.rootFields["Query", default: [:]]["readResource"] = []
        table.rootFields["Mutation", default: [:]]["useSkill"] = []
        table.rootFields["Mutation", default: [:]]["runScript"] = []
        return table
    }()
}
