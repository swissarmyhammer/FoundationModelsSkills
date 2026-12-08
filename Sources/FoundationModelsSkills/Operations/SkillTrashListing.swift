import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry

/// The items of a list of skills with the Trash in them: the live skills and
/// each trashed copy of the writable layers, and the answer of `list skills`
/// for a page that has a trashed copy.
///
/// Each item has the key `trashed` (`Trash.metadataKey`): `true` for a trashed
/// copy, `false` for a live skill. The one list with a filter of the registry
/// (`SearchQuery.listPage`) hides a trashed copy unless the query names
/// `trashed`, thus a plain list acts as `not:trashed` and `is:trashed` lists
/// the Trash. This package writes no test of its own for the key.
///
/// A list with a trashed copy gives the trashed copies in the one order of the
/// Trash, the trash id descending (`Trash.isNewer(_:than:)`), and then the live
/// skills by id. Another list
/// gives the skills by id. The line of a trashed copy names its layer and its
/// trash id, and the page ends with the call that puts a skill back.
struct SkillTrashListing: Sendable {
    /// The text of the filter, or `nil` for no filter.
    let filter: String?

    /// One item of the list: a live skill, or one trashed copy of a skill.
    ///
    /// The id of a trashed copy is the id of the skill and the trash id, thus
    /// the page of the registry keys each copy apart from the live skill and
    /// from each other copy.
    struct Item: SearchableMetadata {
        /// The metadata that the filter tests.
        let metadata: SkillMetadata

        /// The trashed copy, or `nil` for a live skill.
        let trashed: TrashedSkill?

        /// The id of the item in the list and in its cursor: the id of a live
        /// skill, or the id and the trash id of a trashed copy.
        var id: String {
            trashed.map { "\($0.name) \($0.trashID)" } ?? metadata.id
        }

        /// The keys and the values that a term of the filter tests: the search
        /// metadata of the skill.
        var searchMetadata: SearchMetadata {
            metadata.searchMetadata
        }

        /// The text that a selection model reads: the block of the skill.
        ///
        /// - Returns: The text.
        func renderBlock() -> String {
            metadata.renderBlock()
        }

        /// The body of the `SKILL.md` as it is in the file.
        ///
        /// - Parameter block: The text of `renderBlock()`.
        /// - Returns: The body.
        func renderBody(from block: String) -> String? {
            metadata.renderBody(from: block)
        }

        /// The line of the item.
        var line: String {
            let description = SkillCatalogText.oneLine(metadata.description)
            guard let trashed else {
                return SkillCatalogText.line(id: metadata.id, description: description)
            }
            let place = "in the Trash of the \(trashed.layer.rawValue) layer, trash id `\(trashed.trashID)`"
            return SkillCatalogText.line(id: "\(trashed.name) (\(place))", description: description)
        }
    }

    /// The live skills that the caller can see and each trashed copy, in the
    /// order of the list: the trashed copies in the one order of the Trash
    /// (`Trash.isNewer(_:than:)`), and then the live skills by id. The filter
    /// keeps this order, thus `is:trashed` lists the newest copy first, and a
    /// plain list gives the live skills by id.
    ///
    /// - Parameters:
    ///   - live: The live skills that the caller can see.
    ///   - registry: The registry whose writable layers hold the Trash.
    /// - Returns: The items.
    /// - Throws: A `TrashError` of the file system.
    static func items(live: [SkillMetadata], registry: SkillsRegistry) throws -> [Item] {
        let trashed = try SkillWriter(registry: registry).trashedSkills().map { skill in
            Item(metadata: file(of: skill).metadata, trashed: skill)
        }
        return trashed + live.sorted { $0.id < $1.id }.map { Item(metadata: $0, trashed: nil) }
    }

    /// Gives the text of a page that has a trashed copy.
    ///
    /// - Parameter page: The page.
    /// - Returns: The text.
    /// - Throws: The error of the token counter of the host.
    func text(of page: Page<Item>) async throws -> String {
        guard !page.items.isEmpty else { return SkillCatalogText.noMoreSkillsMessage }
        let restore = page.items.contains { $0.trashed != nil } ? [Self.restoreInstruction] : []
        let next = page.nextCursor.map { [nextPageInstruction(cursor: $0)] } ?? []
        let text = ([page.items.map(\.line).joined(separator: SkillCatalogText.lineBreak)] + restore + next)
            .joined(separator: SkillCatalogText.partBreak)
        return try await ModelText.fitted(
            text, in: ToolContext.current?.modelTextBudget, readingRest: { _ in Self.smallerPageInstruction }
        ).text
    }

    /// Gives the sentence that tells the model how to get the next page.
    ///
    /// - Parameter cursor: The cursor of the next page.
    /// - Returns: The sentence.
    private func nextPageInstruction(cursor: String) -> String {
        Self.moreSkillsSentence + " "
            + SkillCatalogText.nextPageInstruction(
                op: ListSkill.opString, sameAs: filter.map { _ in "filter" }, cursor: cursor)
    }

    /// The `SKILL.md` of a trashed copy, as the list and the endpoint read it.
    struct TrashedFile: Sendable {
        /// The metadata, with the key `trashed` set to `true` and the time of
        /// the trash as `updated`.
        let metadata: SkillMetadata

        /// Whether the `enabled` key of the file leaves the skill on.
        let isEnabled: Bool

        /// The tags of the file: the top-level `tags` and the tags of the
        /// `metadata` map.
        let tags: [String]

        /// The `SKILL.md` in the Trash.
        let fileURL: URL
    }

    /// The `SKILL.md` of a trashed copy, in the Trash as it is, not rendered.
    /// A file that cannot be read or decoded gives a copy with no
    /// description: the copy still lists, thus it can be restored or deleted.
    ///
    /// `FrontmatterDocumentStack` of Extras reads the file, over a stack of
    /// one layer: the folder of the trash, which holds the copy as its one
    /// entry.
    ///
    /// - Parameter skill: The trashed copy.
    /// - Returns: The metadata and the `enabled` value of the file.
    static func file(of skill: TrashedSkill) -> TrashedFile {
        let folder = URL(fileURLWithPath: skill.path, isDirectory: true)
        let fileURL = SkillDiscovery.skillFileURL(in: folder)
        let layer = DotfolderStack.Layer(source: skill.layer.source, root: folder.deletingLastPathComponent())
        let document = FrontmatterDocumentStack(
            base: DotfolderStack(layers: [layer]), decode: { FrontmatterDecoder.decode(frontmatter: $0) }
        ).items(in: nil, named: SkillDiscovery.skillFileName)[folder.lastPathComponent]?.value
        let frontmatter: SkillFrontmatter
        if case .decoded(let decoded, _) = document?.metadata {
            frontmatter = decoded
        } else {
            frontmatter = SkillFrontmatter()
        }
        let description = frontmatter.description ?? ""
        let isEnabled = document?.isEnabled ?? true
        let tags = frontmatter.fileTags(file: fileURL.path).tags
        var row = SkillMetadata(id: skill.name, description: description, isModelVisible: false)
        row.searchMetadata = SearchMetadata(
            ofSkill: skill.name, description: description, frontmatter: frontmatter.values,
            tags: tags, dates: FileDates(of: fileURL), layer: skill.layer.source, isEnabled: isEnabled, marketplaceID: nil,
            trashedAt: skill.trashedAt)
        row.body = document?.content
        return TrashedFile(metadata: row, isEnabled: isEnabled, tags: tags, fileURL: fileURL)
    }

    /// The sentence before the next-page sentence.
    private static let moreSkillsSentence = "More skills exist."

    /// The sentence after the lines of a page with a trashed copy.
    private static let restoreInstruction =
        "To put a skill back, call `\(RestoreSkill.opString)` with its id, and with its trash id when the Trash "
        + "has more than one copy of it. `\(EmptyTrash.opString)` deletes a skill in the Trash for good."

    /// The rest sentence of a cut page.
    private static let smallerPageInstruction =
        "Call \(ListSkill.opString) with the same filter and a smaller limit."
}
