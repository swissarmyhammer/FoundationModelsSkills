import FoundationModelsExtras
import FoundationModelsMetadataRegistry

extension SearchMetadata {
    /// The key of the layer of a skill, the name of the field of the endpoint.
    private static let layerKey = "layer"

    /// The key of the tags in the `metadata` map, where the Agent Skills
    /// specification puts the keys that it does not define.
    private static let nestedTagsKey = "metadata.tags"

    /// The noun of the item that gives a marketplace skill. A query names the
    /// marketplace with `marketplace:<id>` or `@<id>`.
    private static let marketplaceNoun = "marketplace"

    /// Makes the search metadata of one skill.
    ///
    /// The frontmatter goes to the registry as it is. The id is the name of a
    /// skill, the rendered description replaces the raw one, and a date of the
    /// file is there only when the frontmatter does not have that date. The tags
    /// are the top-level `tags` and the `tags` of the `metadata` map together.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - description: The rendered description.
    ///   - frontmatter: Each top-level key of the `SKILL.md` with its value.
    ///   - dates: The dates of the `SKILL.md`.
    ///   - layer: The layer that gives the skill.
    ///   - isEnabled: Whether the skill is on. The key `enabled` always has this
    ///     value, also when the frontmatter does not have the key.
    ///   - marketplaceID: The id of the marketplace, or `nil` for a local
    ///     skill.
    init(
        ofSkill id: String, description: String, frontmatter: [String: FrontmatterValue], dates: SkillFileDates,
        layer: DotfolderStack.Source, isEnabled: Bool, marketplaceID: String?
    ) {
        var values = frontmatter.mapValues(MetadataValue.init)
        let nestedTags = SearchMetadata(values)[Self.nestedTagsKey].map(MetadataValue.scalar)
        values[Key.tags] = .list([values[Key.tags] ?? .null] + nestedTags)
        values[Key.name] = .text(id)
        values[Key.description] = .text(description)
        values[Self.layerKey] = .text(SkillsGraphLayerName(layer).rawValue)
        values[FrontmatterEnablement.key] = .bool(isEnabled)
        for (key, date) in [(Key.created, dates.created), (Key.updated, dates.updated)] where values[key] == nil {
            values[key] = date.map(MetadataValue.date)
        }
        self.init(
            values, references: marketplaceID.map { [MetadataReference(noun: Self.marketplaceNoun, id: $0)] } ?? [])
    }
}

extension MetadataValue {
    /// The value of the registry for a value of the frontmatter, case by case.
    ///
    /// - Parameter value: The value of the frontmatter.
    init(_ value: FrontmatterValue) {
        switch value {
        case .string(let text): self = .text(text)
        case .int(let number): self = .number(Double(number))
        case .double(let number): self = .number(number)
        case .bool(let bool): self = .bool(bool)
        case .array(let items): self = .list(items.map(MetadataValue.init))
        case .dictionary(let map): self = .map(map.mapValues(MetadataValue.init))
        case .null: self = .null
        }
    }
}
