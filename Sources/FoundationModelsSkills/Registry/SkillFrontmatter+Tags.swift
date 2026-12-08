import FoundationModelsExtras

extension SkillFrontmatter {
    /// The tags that the `SKILL.md` gives, as `CatalogTags.fileTags(inFrontmatter:file:)`
    /// of FoundationModelsExtras reads them: the top-level `tags` key, and
    /// the tags of an old nested `metadata.tags` (rule d2 of the tags design).
    ///
    /// Each diagnostic is the text of an advisory `INVALID_TAGS` of Extras:
    /// a top-level value that is not a list of texts, or tags under
    /// `metadata.tags`. The skill still loads.
    ///
    /// - Parameter file: The path of the `SKILL.md`, which the text of a
    ///   nested key names.
    /// - Returns: The tags of the two keys, the tags of `metadata.tags`, and
    ///   the texts of the diagnostics.
    func fileTags(file: String) -> (tags: [String], nestedTags: [String], diagnostics: [String]) {
        CatalogTags.fileTags(inFrontmatter: values.compactMapValues(\.plainValue), file: file)
    }

    /// The tags of the top-level `tags` key only: the key that `tag skill`
    /// and `untag skill` write for a writable skill.
    var topLevelTags: [String] {
        CatalogTags.fileTags(of: values[CatalogTags.key]?.plainValue).tags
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
