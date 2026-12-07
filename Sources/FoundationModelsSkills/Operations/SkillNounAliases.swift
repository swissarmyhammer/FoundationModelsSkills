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
    static let skill: NounAliasTable = {
        var table = makeCatalog(singular: skillOperationNoun, plural: SkillsTool.toolName)
        table.verbs[SearchSkill.verb, default: []].append("discover")
        table.verbs[UseSkill.verb] = ["call", "invoke"]
        return table
    }()
}
