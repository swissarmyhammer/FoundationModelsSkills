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
    /// to a skill: `discover` for `search`, and `call` and `invoke` for `use`,
    /// and the verbs of the tags: `label` for `tag` and `unlabel` for `untag`.
    /// A verb that the catalog table of Extras already gives does not come
    /// again.
    ///
    /// `run` is not an alias of `use`: it is the verb of `run script`.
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
        table.verbs[SearchSkill.verb, default: []].append(discoverVerb)
        table.verbs[UseSkill.verb] = useVerbAliases
        for (verb, alias) in tagVerbAliases where !table.verbs[verb, default: []].contains(alias) {
            table.verbs[verb, default: []].append(alias)
        }
        // `listResources` gives a page, thus its arguments `first` and
        // `after` take the names of the tool, `limit` and `cursor`, as the
        // list and the search of a skill do.
        table.arguments["Query.listResources"] = Dictionary(
            uniqueKeysWithValues: PageParameter.renames.map { tool, endpoint in (endpoint, [tool]) })
        // The root fields of the work verbs and of the files of a skill are
        // fields of the noun too, thus the aliases of `id` reach their
        // arguments and their `input` fields. They have no other name.
        // The endpoint takes the same other names as the tool: the verbs
        // `call` and `invoke` for `use`, `discover` for `search`, and the
        // noun `file` for `resource`. Until Extras derives the aliases of
        // the root fields from the verbs, this table states them.
        table.rootFields["Query", default: [:]]["listResources"] = ["listFiles"]
        table.rootFields["Query", default: [:]]["readResource"] = ["readFile"]
        table.rootFields["Query", default: [:]]["searchSkills", default: []].append(discoverVerb + "Skills")
        table.rootFields["Mutation", default: [:]]["useSkill"] = useVerbAliases.map { $0 + "Skill" }
        table.rootFields["Mutation", default: [:]]["runScript"] = []
        return table
    }()

    /// The verb aliases of `use skill` in the tool, and the start of the
    /// aliases of `useSkill` in the endpoint.
    private static let useVerbAliases = ["call", "invoke"]

    /// The verb alias of `search skills` in the tool, and the start of the
    /// alias of `searchSkills` in the endpoint.
    private static let discoverVerb = "discover"

    /// The verb alias of `tag skill` and of `untag skill` in the tool, by the
    /// verb of the operation. The two operations have no root field of their
    /// own: `addTags` and `removeTags` of `updateSkill` do their work.
    private static let tagVerbAliases = [(TagSkill.verb, "label"), (UntagSkill.verb, "unlabel")]
}
