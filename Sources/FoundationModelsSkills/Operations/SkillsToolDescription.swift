/// Builds the description that the fused `skills` tool gives the model.
///
/// A model reads the description of a tool before it plans, thus the
/// description is where the model learns which skills exist. The text has
/// three fixed parts: what a skill is, the rule to load each skill that helps
/// with the task, and the sentence that tells the model that a skill can have
/// files and how to read one with a path relative to the skill. The guidance
/// lines of the group `skills` follow them: Extras makes them from the group
/// and the operations of the tool. A list of the visible skills comes last,
/// one skill on each line with its description.
///
/// The list has no character limit of its own: each skill shows with its full
/// description. A host that knows the context of its model can give a limit.
/// The limit counts the list alone, thus a longer rule takes no character from
/// the room of the skill lines. With a limit, the builder tries four steps in
/// order and stops at the first one that fits:
///
/// 1. Each skill with its full description.
/// 2. Each description shortened to one length, the longest one that makes the
///    list fit the limit. A shortened description ends with an ellipsis and
///    keeps a minimum of one full word.
/// 3. The ids only, on one comma-separated line.
/// 4. As many ids as fit, then a line with the count of the ids that are
///    not listed, and the tip to find them with `search skills`.
///
/// The fixed sentences are never cut. The text holds no tag, XML, or other
/// wrapper.
internal enum SkillsToolDescription {
    /// The first fixed sentence: what a skill is.
    private static let purpose = "Skills are procedures for kinds of work."

    /// The second fixed sentence: what a skill gives the model.
    private static let guidance = "Each one tells you how to do the work and which tools to use."

    /// The rule that tells the model to load each skill that helps with its
    /// task, with the exact `use skill` call.
    private static let useRule = SkillCatalogText.descriptionUseRule

    /// The sentence that tells the model that a skill can have files, with
    /// the exact `read resource` call that reads one.
    private static let filesRule = SkillCatalogText.descriptionFilesRule

    /// The line that replaces the list when no skill is visible.
    private static let noSkillsLine = "No skills are installed now."

    /// The words after the count on the last line of step 4.
    private static let notListedNote = "more skills are not listed. Find them with `\(SearchSkill.modelOp)`."

    /// The text between two ids on the id line of steps 3 and 4.
    private static let idSeparator = ", "

    /// The mark at the end of a shortened description.
    private static let ellipsis = "…"

    /// The text between two lines of the description.
    private static let lineBreak = SkillCatalogText.lineBreak

    /// Builds the description for `catalog`.
    ///
    /// - Parameters:
    ///   - catalog: The skills the tool shows, in the order the list gives
    ///     them. The caller filters it to the visible skills.
    ///   - characterLimit: The most characters the list may have, or `nil`
    ///     for no limit. The fixed sentences and the guidance lines do not
    ///     count against it.
    ///   - groupGuidance: The lines that tell the model the GraphQL group
    ///     `skills` and the operations that a model reaches only through the
    ///     `graphql` tool, from Extras
    ///     (`GraphQLCatalogGroup.toolGuidance(operations:)`). No line of it is
    ///     written by hand.
    /// - Returns: The fixed sentences, the guidance lines and the list. For an
    ///   empty `catalog`, the first sentence, the guidance lines and the
    ///   no-skills line.
    internal static func make(catalog: [SkillMetadata], characterLimit: Int?, groupGuidance: [String]) -> String {
        let guidanceLines = groupGuidance.map { $0 + lineBreak }.joined()
        guard !catalog.isEmpty else {
            return purpose + lineBreak + guidanceLines + noSkillsLine
        }
        let header = "\(purpose) \(guidance)" + lineBreak + useRule + lineBreak + filesRule + lineBreak + guidanceLines
            + lineBreak
        return header + list(for: catalog, characterLimit: characterLimit)
    }

    /// Gives the entries that the list shows for `catalog`: each skill that
    /// `isListed` accepts, with its id and its description on one line.
    ///
    /// A catalog-change notice compares these entries. The list of the
    /// description is made from the same entries, thus the notice and the
    /// list cannot differ on what a skill shows.
    ///
    /// - Parameters:
    ///   - catalog: The skills, not filtered.
    ///   - isListed: Which skills the list shows: the visibility predicate
    ///     of the tool.
    /// - Returns: The entries, in the order of `catalog`.
    internal static func catalogEntries(
        for catalog: [SkillMetadata], isListed: (SkillMetadata) -> Bool
    ) -> [CatalogEntry] {
        entries(for: catalog.filter(isListed))
    }

    /// Gives one entry for each skill of `catalog`: its id and its
    /// description on one line.
    ///
    /// - Parameter catalog: The skills the list gives.
    /// - Returns: The entries, in the order of `catalog`.
    private static func entries(for catalog: [SkillMetadata]) -> [CatalogEntry] {
        catalog.map { CatalogEntry(name: $0.id, description: SkillCatalogText.oneLine($0.description)) }
    }

    /// Gives the list of the first step that fits `characterLimit`, or the
    /// full list when there is no limit.
    ///
    /// - Parameters:
    ///   - catalog: The skills the list gives. It is not empty.
    ///   - characterLimit: The most characters the list may have, or `nil`
    ///     for no limit.
    /// - Returns: The list.
    private static func list(for catalog: [SkillMetadata], characterLimit: Int?) -> String {
        let listed = entries(for: catalog)
        let fullList = describedList(listed)
        guard let characterLimit, fullList.count > characterLimit else {
            return fullList
        }
        if let shortenedList = shortenedList(listed, characterLimit: characterLimit) {
            return shortenedList
        }
        let ids = listed.map(\.name)
        let idLine = ids.joined(separator: idSeparator)
        return idLine.count <= characterLimit ? idLine : partialIDList(ids, characterLimit: characterLimit)
    }

    /// Gives the list with each description shortened to one length: the
    /// longest length that makes the list fit `characterLimit`.
    ///
    /// A longer length never gives a shorter list, thus a binary search finds
    /// the length.
    ///
    /// - Parameters:
    ///   - entries: The ids and the descriptions. The list with the full
    ///     descriptions does not fit.
    ///   - characterLimit: The most characters the list may have.
    /// - Returns: The list, or `nil` when no length gives a list that fits.
    private static func shortenedList(_ entries: [CatalogEntry], characterLimit: Int) -> String? {
        var best: String?
        var low = 1
        var high = entries.map(\.description.count).max() ?? 0
        while low <= high {
            let length = low + (high - low) / 2
            if let shortened = shortened(entries, to: length) {
                let candidate = describedList(shortened)
                guard candidate.count <= characterLimit else {
                    high = length - 1
                    continue
                }
                best = candidate
            }
            low = length + 1
        }
        return best
    }

    /// Gives the entries with each description shortened to `length`.
    ///
    /// - Parameters:
    ///   - entries: The ids and the descriptions.
    ///   - length: The most characters of a description, without the
    ///     ellipsis.
    /// - Returns: The entries, or `nil` when the first word of a description
    ///   is longer than `length`.
    private static func shortened(_ entries: [CatalogEntry], to length: Int) -> [CatalogEntry]? {
        var result: [CatalogEntry] = []
        for entry in entries {
            guard let description = shortened(entry.description, to: length) else { return nil }
            result.append(CatalogEntry(name: entry.name, description: description))
        }
        return result
    }

    /// Shortens `text` to `length` characters and an ellipsis, at the end of
    /// a word.
    ///
    /// - Parameters:
    ///   - text: The description, on one line.
    ///   - length: The most characters of the text, without the ellipsis.
    /// - Returns: `text` when it fits, the shortened text, or `nil` when the
    ///   first word is longer than `length`. A text with no space, for
    ///   example in a script that does not use one, is cut at `length`.
    private static func shortened(_ text: String, to length: Int) -> String? {
        guard text.count > length else { return text }
        guard let firstSpace = text.firstIndex(of: " ") else { return String(text.prefix(length)) + ellipsis }
        let end = text.index(text.startIndex, offsetBy: length)
        guard firstSpace <= end else { return nil }
        let wordEnd = text[...end].lastIndex(of: " ") ?? firstSpace
        return String(text[..<wordEnd]) + ellipsis
    }

    /// Gives one line for each entry: `- <id>: <description>`, or `- <id>`
    /// when the description is empty.
    ///
    /// - Parameter entries: The ids and the descriptions, each on one line.
    /// - Returns: The lines, joined with line breaks.
    private static func describedList(_ entries: [CatalogEntry]) -> String {
        entries.map { SkillCatalogText.line(id: $0.name, description: $0.description) }.joined(separator: lineBreak)
    }

    /// Gives as many ids as fit `characterLimit` on one line, then the line
    /// that counts the ids that are not listed.
    ///
    /// The count line always shows, thus the model always learns that the
    /// list is not complete. When not even one id fits beside it, the count
    /// line is the whole list.
    ///
    /// - Parameters:
    ///   - ids: Every id, in list order.
    ///   - characterLimit: The most characters the list may have.
    /// - Returns: The ids that fit and the count line.
    private static func partialIDList(_ ids: [String], characterLimit: Int) -> String {
        var shown: [String] = []
        var idLineLength = 0
        for id in ids {
            let separatorLength = shown.isEmpty ? 0 : idSeparator.count
            let lengthWithID = idLineLength + separatorLength + id.count
            let countLine = notListedLine(count: ids.count - shown.count - 1)
            guard lengthWithID + lineBreak.count + countLine.count <= characterLimit else { break }
            shown.append(id)
            idLineLength = lengthWithID
        }
        let countLine = notListedLine(count: ids.count - shown.count)
        return shown.isEmpty ? countLine : shown.joined(separator: idSeparator) + lineBreak + countLine
    }

    /// Gives the line that counts the ids that are not listed.
    ///
    /// - Parameter count: The number of ids that are not listed.
    /// - Returns: The count line.
    private static func notListedLine(count: Int) -> String {
        "\(count) \(notListedNote)"
    }
}
