import FoundationModelsExtras

extension NounAliasTable {
    /// Gives the aliases that ``skill`` gives a parameter of a skill
    /// operation, for example `name`, `skillName`, `skillId` and `skillID`
    /// for `id`.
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

    /// The names and the aliases of the noun `skill` (D250, D251).
    ///
    /// The resolver of the `op` string of `SkillsTool` reads the aliases. The
    /// catalog table of Extras gives each name of the catalog contract, for
    /// example `name` for `id`, `create` for `add`, and `find` for `search`.
    /// This table adds only the verbs that are special to a skill: `discover`
    /// for `search`, and `call` and `invoke` for `use`.
    ///
    /// The `skills` GraphQL endpoint and its group read only the singular and
    /// the plural of the table. A GraphQL document is strict: the endpoint
    /// rewrites no name, and a wrong name fails validation with a correction
    /// (`SkillsGraph.nameHints`).
    ///
    /// `start` and `run` are no alias of `use`: the verb family of Extras
    /// makes `start`, `run` and `use` one verb, thus `run skill` is `use
    /// skill`. A one-word `start` or `run` is `use skill` too, because a
    /// one-word op prefers the operations on the noun of the tool. `run
    /// script` needs its noun.
    static let skill: NounAliasTable = {
        var table = makeCatalog(singular: skillOperationNoun, plural: SkillsTool.toolName, trash: true)
        table.verbs[SearchSkill.verb, default: []].append(discoverVerb)
        table.verbs[UseSkill.verb] = useVerbAliases
        return table
    }()

    /// The verb aliases of `use skill` in the tool.
    private static let useVerbAliases = ["call", "invoke"]

    /// The verb alias of `search skills` in the tool.
    private static let discoverVerb = "discover"
}
