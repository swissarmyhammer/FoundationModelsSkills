import FoundationModelsExtras
import FoundationModelsMetadataRegistry

extension SkillFrontmatter {
    /// The tags that the `SKILL.md` gives, as `CatalogTags.fileTags(of:)` of
    /// FoundationModelsExtras reads them: the top-level `tags` key, and then
    /// the `tags` of the `metadata` map, in the order of the file.
    ///
    /// The diagnostic is the diagnostic of the top-level key: a scalar such as
    /// `tags: git` gives the one tag and an `INVALID_TAGS` message. The skill
    /// still loads. The `tags` of the `metadata` map give no diagnostic.
    var fileTags: (tags: [String], diagnostic: String?) {
        let topLevel = CatalogTags.fileTags(of: values[SearchMetadata.Key.tags]?.plainValue)
        let nested = CatalogTags.fileTags(of: metadata[SearchMetadata.Key.tags]?.plainValue)
        return (topLevel.tags + nested.tags, topLevel.diagnostic)
    }

    /// The tags of the top-level `tags` key only: the key that `tag skill`
    /// and `untag skill` write for a writable skill.
    var topLevelTags: [String] {
        CatalogTags.fileTags(of: values[SearchMetadata.Key.tags]?.plainValue).tags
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
