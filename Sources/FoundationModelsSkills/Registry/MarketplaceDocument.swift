import Foundation
import FoundationModelsExtras
import Marketplace

/// The optional `MARKETPLACE.md` of a marketplace: the file that tells what
/// the marketplace is.
///
/// The file is at the root of the marketplace tree, or at the root of its
/// `path` subfolder. `MarketplaceLayer.marketplaceDocument` of the
/// `Marketplace` module gives its location: the snapshot root of a git marketplace, or the folder of a
/// local marketplace. That location is not always the layer root: a local
/// marketplace with no `path` has its skills in `<folder>/skills`, but its
/// document at `<folder>/MARKETPLACE.md`.
///
/// The YAML front matter of the file has the same shape as the front matter
/// of a `SKILL.md`:
///
/// ```markdown
/// ---
/// name: swissarmyhammer-skills
/// description: Skills, agents and model profiles to plan, write, test, review and commit code.
/// ---
/// ```
///
/// Extras reads the file and splits the front matter. This package decodes
/// the front matter as it decodes a `SKILL.md`, and keeps the
/// `description`.
enum MarketplaceDocument {
    /// Reads the description of one marketplace from its document.
    ///
    /// - Parameter document: The location of the `MARKETPLACE.md` of the
    ///   marketplace. The file can be absent.
    /// - Returns: The `description` of the front matter of the file. It is
    ///   an empty text when the file is not there, is not UTF-8 text, has no
    ///   front matter, has front matter that does not decode, or has no
    ///   `description`.
    static func description(at document: URL) -> String {
        let layer = DotfolderStack.Layer(source: .marketplace, root: document.deletingLastPathComponent())
        let stack = FrontmatterDocumentStack(
            base: DotfolderStack(layers: [layer]),
            decode: { FrontmatterDecoder.decode(frontmatter: $0) })
        guard case .decoded(let frontmatter, _)? = stack.item(at: document.lastPathComponent)?.value.metadata else {
            return ""
        }
        return frontmatter.description ?? ""
    }
}
