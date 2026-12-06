/// The `filter` of `list skills` of the `skills` tool and of the query
/// `skills` of the endpoint: a text that the id or the description of a skill
/// must hold, in any case.
///
/// The two sides use this one type, thus the same filter gives the same skills
/// (D251).
struct SkillFilter: Sendable {
    /// The text to find, in lower case, or `nil` when each skill matches.
    private let needle: String?

    /// Makes a filter.
    ///
    /// - Parameter text: The text to find. With `nil` or a blank text, each
    ///   skill matches.
    init(_ text: String?) {
        needle = text.flatMap { $0.isBlank ? nil : $0.lowercased() }
    }

    /// Whether the filter can refuse a skill.
    var isActive: Bool {
        needle != nil
    }

    /// Whether a skill matches.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - description: The rendered description of the skill.
    /// - Returns: `true` when the id or the description holds the text.
    func matches(id: String, description: String) -> Bool {
        guard let needle else { return true }
        return id.lowercased().contains(needle) || description.lowercased().contains(needle)
    }
}
