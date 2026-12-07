import FoundationModelsExtras

/// Makes and changes the text of a `SKILL.md` from its parts: the
/// description, the body and the `enabled` key.
///
/// The `skills` GraphQL endpoint (D190) edits a skill by its fields, not by
/// the full text of the file. This type turns the fields into the full text,
/// and `SkillWriter` then checks and writes that text, the same as for the
/// `add skill` and `edit skill` operations of the `skills` tool. Each change
/// is a line edit of FoundationModelsExtras, thus the bytes that a change does
/// not name stay as they are.
enum SkillFileText {
    /// The frontmatter key of the name.
    private static let nameKey = "name"

    /// The frontmatter key of the description.
    private static let descriptionKey = "description"

    /// The text of a new `SKILL.md`: a frontmatter block with the name, the
    /// description and the `enabled` key, and then the body.
    ///
    /// The line edit of FoundationModelsExtras writes the keys into a text
    /// with no frontmatter, thus a new file and an edit have one writer.
    ///
    /// - Parameters:
    ///   - name: The name of the skill: the name of its folder.
    ///   - description: The description of the skill.
    ///   - body: The Markdown body of the skill.
    ///   - enabled: The `enabled` value, or `nil` for a file with no such key,
    ///     which is a skill that is on.
    /// - Returns: The full text of the file.
    /// - Throws: `FrontmatterEditError` when a value does not read back as
    ///   itself.
    static func make(
        name: String, description: String, body: String, enabled: Bool?
    ) throws(FrontmatterEditError) -> String {
        var changes: [FrontmatterChange] = [.set(nameKey, .scalar(name)), .set(descriptionKey, value(of: description))]
        if let enabled {
            changes.append(.set(FrontmatterEnablement.key, .boolean(enabled)))
        }
        return try FrontmatterLineEdit.edited(bodyText(body), changes: changes)
    }

    /// The text of an existing `SKILL.md` with a new description, a new
    /// body, a new `enabled` value, or more than one of them.
    ///
    /// The change is a line edit of the frontmatter (`FrontmatterLineEdit` of
    /// FoundationModelsExtras): it changes only the lines of the keys that it
    /// sets. Each comment, each quote, the style and the order of the other
    /// keys, the blank lines and the line breaks stay byte for byte. A body
    /// change keeps the frontmatter text as it is. The frontmatter is never
    /// written again from its parsed form, because that loses each comment.
    ///
    /// - Parameters:
    ///   - fileText: The full text of the current file.
    ///   - description: The new description, or `nil` for no change. A text
    ///     with a line break is a block literal.
    ///   - body: The new body, or `nil` for no change.
    ///   - enabled: The new `enabled` value, or `nil` for no change. It
    ///     replaces each current value, also one that is not a bool.
    /// - Returns: The full new text.
    /// - Throws: `FrontmatterEditError` when the frontmatter cannot be edited
    ///   by lines; then nothing changes.
    static func changed(
        _ fileText: String, description: String?, body: String?, enabled: Bool?
    ) throws(FrontmatterEditError) -> String {
        var changes: [FrontmatterChange] = []
        if let description {
            changes.append(.set(descriptionKey, value(of: description)))
        }
        if let enabled {
            changes.append(.set(FrontmatterEnablement.key, .boolean(enabled)))
        }
        return try FrontmatterLineEdit.edited(fileText, changes: changes, body: body.map(bodyText))
    }

    /// Gives a body that ends with a line break, as a new file has it.
    ///
    /// - Parameter body: The body.
    /// - Returns: The body, with a line break at the end when it has text.
    private static func bodyText(_ body: String) -> String {
        body.isEmpty || body.hasSuffix("\n") ? body : body + "\n"
    }

    /// The value of a description: a block literal for a text with a line
    /// break, and else a scalar.
    ///
    /// - Parameter description: The description.
    /// - Returns: The value.
    private static func value(of description: String) -> FoundationModelsExtras.FrontmatterValue {
        description.contains(where: \.isNewline) ? .text(description) : .scalar(description)
    }

}
