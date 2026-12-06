import FoundationModelsExtras
import Yams

/// Makes and changes the text of a `SKILL.md` from its parts: the
/// description, the body and the `enabled` key.
///
/// The `skills` GraphQL endpoint (D190) edits a skill by its fields, not by
/// the full text of the file. This type turns the fields into the full text,
/// and `SkillWriter` then checks and writes that text, the same as for the
/// `add skill` and `edit skill` operations of the `skills` tool.
enum SkillFileText {
    /// The fence line that opens and closes the frontmatter block.
    private static let fence = "---"

    /// The frontmatter key of the name.
    private static let nameKey = "name"

    /// The frontmatter key of the description.
    private static let descriptionKey = "description"

    /// The text of a new `SKILL.md`: a frontmatter block with the name, the
    /// description and the `enabled` key, and then the body.
    ///
    /// - Parameters:
    ///   - name: The name of the skill: the name of its folder.
    ///   - description: The description of the skill.
    ///   - body: The Markdown body of the skill.
    ///   - enabled: The `enabled` value, or `nil` for a file with no such key,
    ///     which is a skill that is on.
    /// - Returns: The full text of the file.
    /// - Throws: An error of the YAML emitter.
    static func make(name: String, description: String, body: String, enabled: Bool?) throws -> String {
        var mapping = Node.Mapping([
            (Node(nameKey), quoted(name)),
            (Node(descriptionKey), quoted(description)),
        ])
        setEnabled(enabled, in: &mapping)
        return try joined(frontmatter: Yams.serialize(node: .mapping(mapping)), body: body)
    }

    /// The text of an existing `SKILL.md` with a new description, a new
    /// body, a new `enabled` value, or more than one of them.
    ///
    /// A change of the description or of the `enabled` key writes the
    /// frontmatter again from its YAML node,
    /// thus the other keys stay, in their order. A body change keeps the
    /// frontmatter text as it is.
    ///
    /// - Parameters:
    ///   - current: The frontmatter text and the body of the current file,
    ///     as `SkillWriter` splits them.
    ///   - description: The new description, or `nil` for no change.
    ///   - body: The new body, or `nil` for no change.
    ///   - enabled: The new `enabled` value, or `nil` for no change. It
    ///     replaces each current value, also one that is not a bool.
    /// - Returns: The full new text, or `nil` when the frontmatter is not a
    ///   YAML mapping, thus no key of it can change.
    /// - Throws: An error of the YAML emitter.
    static func changed(
        _ current: (frontmatter: String?, body: String), description: String?, body: String?, enabled: Bool?
    ) throws -> String? {
        var frontmatter = current.frontmatter ?? ""
        if description != nil || enabled != nil {
            guard case .mapping(var mapping)? = try? Yams.compose(yaml: frontmatter) ?? .mapping([:]) else {
                return nil
            }
            if let description {
                mapping[descriptionKey] = quoted(description)
            }
            setEnabled(enabled, in: &mapping)
            frontmatter = try Yams.serialize(node: .mapping(mapping))
        }
        return joined(frontmatter: frontmatter, body: body ?? current.body)
    }

    /// A scalar node of `text` that the emitter writes in double quotes,
    /// thus each text reads back as the same string.
    ///
    /// - Parameter text: The text.
    /// - Returns: The node.
    private static func quoted(_ text: String) -> Node {
        Node(text, Tag(.str), .doubleQuoted)
    }

    /// Writes the `enabled` key of a frontmatter mapping, as a bool with no
    /// quotes.
    ///
    /// - Parameters:
    ///   - enabled: The value, or `nil` to leave the mapping as it is.
    ///   - mapping: The mapping to change.
    private static func setEnabled(_ enabled: Bool?, in mapping: inout Node.Mapping) {
        guard let enabled else { return }
        mapping[FrontmatterEnablement.key] = Node(String(enabled), Tag(.bool), .plain)
    }

    /// The frontmatter block and the body as one text.
    ///
    /// - Parameters:
    ///   - frontmatter: The YAML text between the fences, which ends in a
    ///     newline or is empty.
    ///   - body: The body.
    /// - Returns: The full text of the file.
    private static func joined(frontmatter: String, body: String) -> String {
        let block = frontmatter.isEmpty || frontmatter.hasSuffix("\n") ? frontmatter : frontmatter + "\n"
        let text = body.isEmpty || body.hasSuffix("\n") ? body : body + "\n"
        return "\(fence)\n\(block)\(fence)\n\(text)"
    }
}
