import FoundationModelsMetadataRegistry

extension SkillFrontmatter {
    /// The tags that the `SKILL.md` gives: the top-level `tags`, and then the
    /// `tags` of the `metadata` map, in the order of the file.
    ///
    /// The effective tags of a skill join these tags and the tags of the
    /// facts file (`CatalogTags.effective(fileTags:facts:)`).
    var fileTags: [String] {
        [values[SearchMetadata.Key.tags], metadata[SearchMetadata.Key.tags]].compactMap { $0 }.flatMap(\.tagTexts)
    }

    /// The tags of the top-level `tags` key only. `tag skill` and `untag
    /// skill` write this key of a writable skill; they do not write the
    /// `tags` of the `metadata` map.
    var topLevelTags: [String] {
        values[SearchMetadata.Key.tags]?.tagTexts ?? []
    }
}

extension FrontmatterValue {
    /// The tags of one value of a `tags` key: a text is one tag, a number is
    /// one tag with the text of the number, and a list gives the tags of each
    /// item. A bool, a mapping and a null give no tag.
    fileprivate var tagTexts: [String] {
        switch self {
        case .string(let text): [text]
        case .int(let number): [String(number)]
        case .double(let number): [String(number)]
        case .array(let items): items.flatMap(\.tagTexts)
        case .bool, .dictionary, .null: []
        }
    }
}
