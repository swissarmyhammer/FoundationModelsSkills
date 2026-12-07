import FoundationModelsExtras
import FoundationModelsMetadataRegistry

extension SkillFrontmatter {
    /// The text of the advisory `INVALID_TAGS` of a `SKILL.md` that has tags
    /// in its `metadata` map: the one place of the tags is the top-level key
    /// (rules d2 and t of the tags design of FoundationModelsExtras).
    ///
    /// - Parameter file: The path of the `SKILL.md`.
    /// - Returns: The text.
    static func nestedTagsMessage(file: String) -> String {
        "\(file) has tags under metadata.tags. Move them to the top-level key tags."
    }

    /// The tags that the `SKILL.md` gives, as `CatalogTags.fileTags(of:)` of
    /// FoundationModelsExtras reads them: the top-level `tags` key, and then
    /// the `tags` of the `metadata` map of an old file, in the order of the
    /// file.
    ///
    /// Each diagnostic is the text of an advisory `INVALID_TAGS`: the text
    /// of Extras for a top-level value that is not a list of texts, and
    /// ``nestedTagsMessage(file:)`` for tags in the `metadata` map. The skill
    /// still loads.
    ///
    /// - Parameter file: The path of the `SKILL.md`, which the text of a
    ///   nested key names.
    /// - Returns: The tags and the texts of the diagnostics.
    func fileTags(file: String) -> (tags: [String], diagnostics: [String]) {
        let topLevel = CatalogTags.fileTags(of: values[SearchMetadata.Key.tags]?.plainValue)
        let nested = nestedTags
        let nestedDiagnostic = nested.isEmpty ? [] : [Self.nestedTagsMessage(file: file)]
        return (topLevel.tags + nested, [topLevel.diagnostic].compactMap { $0 } + nestedDiagnostic)
    }

    /// The tags that the `SKILL.md` gives, with no diagnostic.
    var fileTagList: [String] {
        fileTags(file: "").tags
    }

    /// The tags of the top-level `tags` key only: the key that `tag skill`
    /// and `untag skill` write for a writable skill.
    var topLevelTags: [String] {
        CatalogTags.fileTags(of: values[SearchMetadata.Key.tags]?.plainValue).tags
    }

    /// The tags of the `metadata` map of an old file. The line edit cannot
    /// change a nested key, thus `untag` of a tag that only this map has is
    /// refused.
    var nestedTags: [String] {
        CatalogTags.fileTags(of: metadata[SearchMetadata.Key.tags]?.plainValue).tags
    }
}

extension FrontmatterValue {
    /// This value as the plain YAML value that a reader of
    /// FoundationModelsExtras takes: a text, a number, a bool, a list or a
    /// mapping of these, or `nil` for a null, in the types that Yams gives:
    /// a list of texts is `[String]`, and another list is `[Any]`. It reads
    /// nothing; it only changes the type.
    var plainValue: Any? {
        switch self {
        case .string(let text): return text
        case .int(let number): return number
        case .double(let number): return number
        case .bool(let flag): return flag
        case .array(let items):
            let values = items.compactMap(\.plainValue)
            return (values as? [String]) ?? values
        case .dictionary(let map): return map.compactMapValues(\.plainValue)
        case .null: return nil
        }
    }
}
