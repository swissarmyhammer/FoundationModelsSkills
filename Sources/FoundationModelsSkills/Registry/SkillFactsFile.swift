import Foundation
import FoundationModelsExtras

/// The facts file of the skills: `<root of the highest user layer>/skills.facts.yaml`.
///
/// The file keeps the facts of a skill that the person cannot write in the
/// `SKILL.md` of the skill: the tags and the `enabled` value of a READ-ONLY
/// skill, which only a `defaults` or a `marketplace` layer holds, and more
/// tags of any skill. Each top-level key of the file is the id of a skill, as
/// `list skills` gives it, with `tags` and `enabled` under it.
/// `CatalogItemFacts` of FoundationModelsExtras names, reads and edits the
/// file; this type only finds the layer root.
///
/// A registry with no user layer has no facts file: then no skill has facts,
/// and a write of the facts gives a corrective.
enum SkillFactsFile {
    /// The plural noun of the file name: the name of the `skills` tool.
    private static let nouns = SkillsTool.toolName

    /// The root of the user layer of the highest precedence in `layers`.
    ///
    /// - Parameter layers: The layers of a registry, lowest precedence first.
    /// - Returns: The root, or `nil` when no layer is a user layer.
    private static func userRoot(in layers: [DotfolderStack.Layer]) -> URL? {
        layers.last { $0.source == .user }?.root
    }

    /// The facts file in `layers` (`CatalogItemFacts.fileURL(layerRoot:nouns:)`).
    ///
    /// - Parameter layers: The layers of a registry, lowest precedence first.
    /// - Returns: The file, or `nil` when no layer is a user layer. The file
    ///   can be absent.
    static func url(in layers: [DotfolderStack.Layer]) -> URL? {
        userRoot(in: layers).map { CatalogItemFacts.fileURL(layerRoot: $0, nouns: nouns) }
    }

    /// The facts of the skills in `layers` (`CatalogItemFacts.init(layerRoot:nouns:)`).
    ///
    /// - Parameter layers: The layers of a registry, lowest precedence first.
    /// - Returns: The facts, or `nil` when the registry has no user layer.
    static func facts(in layers: [DotfolderStack.Layer]) -> CatalogItemFacts? {
        userRoot(in: layers).map { CatalogItemFacts(layerRoot: $0, nouns: nouns) }
    }
}
