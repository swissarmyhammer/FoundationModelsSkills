import Foundation
import FoundationModelsExtras

/// The facts file of the skills: `<user layer root>/skills.facts.yaml`.
///
/// The file keeps the facts of a skill that the person cannot write in the
/// `SKILL.md` of the skill: the tags and the `enabled` value of a READ-ONLY
/// skill, which only a `defaults` or a `marketplace` layer holds. Each
/// top-level key of the file is the id of a skill, as `list skills` gives it,
/// with `tags` and `enabled` under it. `CatalogItemFacts` of
/// FoundationModelsExtras reads and edits the file, and this type only finds
/// it.
///
/// The file is in the user layer of the highest precedence. A registry with
/// no user layer has no facts file: then no skill has facts, and a write of
/// the facts gives a corrective.
enum SkillFactsFile {
    /// The end of the name of a facts file, after the plural noun.
    private static let nameSuffix = ".facts.yaml"

    /// The name of the facts file of the skills: the plural noun of the
    /// `skills` tool, and then ``nameSuffix``.
    static let fileName = SkillsTool.toolName + nameSuffix

    /// The facts file in `layers`.
    ///
    /// - Parameter layers: The layers of a registry, lowest precedence first.
    /// - Returns: The file in the root of the user layer of the highest
    ///   precedence, or `nil` when no layer is a user layer. The file can be
    ///   absent.
    static func url(in layers: [DotfolderStack.Layer]) -> URL? {
        layers.last { $0.source == .user }.map { $0.root.appendingPathComponent(fileName, isDirectory: false) }
    }

    /// The facts of the skills in `layers`.
    ///
    /// - Parameter layers: The layers of a registry, lowest precedence first.
    /// - Returns: The facts of the file of ``url(in:)``, or `nil` when the
    ///   registry has no user layer.
    static func facts(in layers: [DotfolderStack.Layer]) -> CatalogItemFacts? {
        url(in: layers).map { CatalogItemFacts(fileURL: $0) }
    }
}
