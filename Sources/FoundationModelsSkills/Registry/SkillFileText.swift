import FoundationModelsExtras

/// Makes and changes the text of a `SKILL.md` from its parts: the
/// description, the body and the `enabled` key, and reads its tags.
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
        try FrontmatterLineEdit.edited(
            fileText, changes: fieldChanges(description: description, enabled: enabled), body: body.map(bodyText))
    }

    /// The frontmatter changes of a new description, a new `enabled` value,
    /// or the two. `SkillWriter` gives them to `CatalogTags.write(id:itemFile:changes:tags:facts:)`
    /// of Extras for a write with tags, and to ``changed(_:description:body:enabled:)``
    /// for a write with no tags.
    ///
    /// - Parameters:
    ///   - description: The new description, or `nil` for no change. A text
    ///     with a line break is a block literal.
    ///   - enabled: The new `enabled` value, or `nil` for no change.
    /// - Returns: The changes, in the order of the parameters.
    static func fieldChanges(description: String?, enabled: Bool?) -> [FrontmatterChange] {
        var changes: [FrontmatterChange] = []
        if let description {
            changes.append(.set(descriptionKey, value(of: description)))
        }
        if let enabled {
            changes.append(.set(FrontmatterEnablement.key, .boolean(enabled)))
        }
        return changes
    }

    /// The tags of a `SKILL.md`: the top-level `tags` and the `tags` of the
    /// `metadata` map (`SkillFrontmatter.fileTags`).
    ///
    /// - Parameter fileText: The full text of the file.
    /// - Returns: The tags, or no tag when the file has no frontmatter or a
    ///   frontmatter that does not decode.
    static func fileTags(in fileText: String) -> [String] {
        frontmatter(in: fileText)?.fileTags.tags ?? []
    }

    /// The first tag of `tags` that only the `metadata` map of a `SKILL.md`
    /// has, by `TagKey`. The line edit cannot change a nested key, thus an
    /// `untag` of such a tag is refused (rule d2 of the tags design).
    ///
    /// - Parameters:
    ///   - tags: The tags to remove.
    ///   - fileText: The full text of the file.
    /// - Returns: The tag as the call writes it, or `nil`.
    static func nestedOnlyTag(in tags: [String], of fileText: String) -> String? {
        guard let frontmatter = frontmatter(in: fileText) else { return nil }
        return tags.first { tag in
            !frontmatter.topLevelTags.contains { TagKey.isSame($0, as: tag) }
                && frontmatter.nestedTags.contains { TagKey.isSame($0, as: tag) }
        }
    }

    /// The decoded frontmatter of a `SKILL.md`.
    ///
    /// - Parameter fileText: The full text of the file.
    /// - Returns: The frontmatter, or `nil` when the file has none or it does
    ///   not decode.
    private static func frontmatter(in fileText: String) -> SkillFrontmatter? {
        guard let text = FrontmatterDocument.split(text: fileText).frontmatter,
            case .decoded(let decoded, _) = FrontmatterDecoder.decode(frontmatter: text)
        else {
            return nil
        }
        return decoded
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
