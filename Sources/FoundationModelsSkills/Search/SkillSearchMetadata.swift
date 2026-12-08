import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry

extension SearchMetadata {
    /// The key of the layer of a skill, the name of the field of the endpoint.
    private static let layerKey = "layer"

    /// The noun of the item that gives a marketplace skill. A query names the
    /// marketplace with `marketplace:<id>` or `@<id>`.
    private static let marketplaceNoun = "marketplace"

    /// Makes the search metadata of one skill.
    ///
    /// The frontmatter goes to the registry as it is. The id is the name of a
    /// skill, the rendered description replaces the raw one, and a date of the
    /// file is there only when the frontmatter does not have that date. The tags
    /// are the effective tags of the skill: the top-level `tags` and the `tags`
    /// of the `metadata` map together, and the tags of the facts file of the
    /// user layer. Thus `#tag` and `tags:` find a tag that `tag skill` gave.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - description: The rendered description.
    ///   - frontmatter: Each top-level key of the `SKILL.md` with its value.
    ///   - tags: The effective tags of the skill (`SkillRecord.tags`).
    ///   - dates: The dates of the `SKILL.md`.
    ///   - layer: The layer that gives the skill.
    ///   - isEnabled: Whether the skill is on. The key `enabled` always has this
    ///     value, also when the frontmatter does not have the key.
    ///   - marketplaceID: The id of the marketplace, or `nil` for a local
    ///     skill. It gives the keys of the shared reference form of the
    ///     registry (`SearchMetadata.noun(_:id:name:)`): `marketplace` and
    ///     `marketplace.id`. A marketplace has no display name here, thus
    ///     there is no `marketplace.name`.
    ///   - trashedAt: The time of the trash of a skill in the Trash, or `nil`
    ///     for a live skill. The key `trashed` (`Trash.metadataKey`) is `true`
    ///     for a trashed skill and `false` for a live one, thus the terms
    ///     `is:trashed` and `not:trashed` know the key also when the Trash is
    ///     empty. A trashed skill gives this time as `updated`, thus an
    ///     unranked `is:trashed` query is newest first.
    init(
        ofSkill id: String, description: String, frontmatter: [String: FrontmatterValue], tags: [String],
        dates: FileDates, layer: DotfolderStack.Source, isEnabled: Bool, marketplaceID: String?,
        trashedAt: Date? = nil
    ) {
        var values = frontmatter.mapValues(MetadataValue.init)
        values[Key.tags] = tags.isEmpty ? nil : .list(tags.map(MetadataValue.text))
        values[Key.name] = .text(id)
        values[Key.description] = .text(description)
        values[Self.layerKey] = .text(SkillsGraphLayerName(layer).rawValue)
        values[FrontmatterEnablement.key] = .bool(isEnabled)
        values[Trash.metadataKey] = .bool(trashedAt != nil)
        if let trashedAt {
            values[Key.updated] = .date(trashedAt)
        }
        for (key, date) in [(Key.created, dates.created), (Key.updated, dates.updated)] where values[key] == nil {
            values[key] = date.map(MetadataValue.date)
        }
        if let marketplaceID {
            values.merge(SearchMetadata.noun(Self.marketplaceNoun, id: marketplaceID, name: nil)) { _, shared in shared }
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
