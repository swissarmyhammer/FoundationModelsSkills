import FoundationModelsExtras
import FoundationModelsMetadataRegistry

extension SkillFrontmatter {
    /// The text of the advisory `INVALID_TAGS` of a `SKILL.md` that has tags
    /// in its `metadata` map: the one place of the tags is the top-level key
    /// (rule d2 of the tags design of FoundationModelsExtras).
    static let nestedTagsMessage =
        "The tags of `metadata.tags` are read, but the one place of the tags is the top-level key `tags`. "
        + "Move them to the top-level key."

    /// The tags that the `SKILL.md` gives, as `CatalogTags.fileTags(of:)` of
    /// FoundationModelsExtras reads them: the top-level `tags` key, and then
    /// the `tags` of the `metadata` map of an old file, in the order of the
    /// file.
    ///
    /// Each diagnostic is the text of an advisory `INVALID_TAGS`: the text
    /// of Extras for a top-level value that is not a list of texts, and
    /// ``nestedTagsMessage`` for tags in the `metadata` map. The skill still
    /// loads.
    var fileTags: (tags: [String], diagnostics: [String]) {
        let topLevel = CatalogTags.fileTags(of: values[SearchMetadata.Key.tags]?.plainValue)
        let nested = nestedTags
        let nestedDiagnostic = nested.isEmpty ? [] : [Self.nestedTagsMessage]
        return (topLevel.tags + nested, [topLevel.diagnostic].compactMap { $0 } + nestedDiagnostic)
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
    /// mapping of these, or `nil` for a null. It reads nothing; it only
    /// changes the type.
    var plainValue: Any? {
        switch self {
        case .string(let text): text
        case .int(let number): number
        case .double(let number): number
        case .bool(let flag): flag
        case .array(let items): items.compactMap(\.plainValue)
        case .dictionary(let map): map.compactMapValues(\.plainValue)
        case .null: nil
        }
    }
}
