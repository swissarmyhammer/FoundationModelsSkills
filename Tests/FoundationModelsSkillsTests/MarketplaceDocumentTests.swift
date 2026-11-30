import Foundation
import FoundationModelsExtras
import Marketplace
import Testing

@testable import FoundationModelsSkills

/// Tests for the `MARKETPLACE.md` of a marketplace: `SkillsRegistry` gives
/// the location of the document of each marketplace id from its current
/// plan, and `MarketplaceDocument` reads the `description` of the file at
/// that location.
struct MarketplaceDocumentTests {
    /// The id of the fixture marketplace.
    private static let marketplaceID = "acme"

    /// The commit of the fixture snapshot.
    private static let sha = "1a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b"

    /// The description of the fixture `MARKETPLACE.md`. The colon in it
    /// needs the quoting fallback of the `SKILL.md` decode.
    private static let description = "Skills to plan: write, test and review code."

    /// The name of the document.
    private static let documentName = MarketplaceLayer.marketplaceDocumentName

    /// The folder of the skills of a local marketplace with no `path`.
    private static let skillsFolderName = "skills"

    // MARK: - MarketplaceDocument

    /// The description of the front matter is the description. A colon in
    /// the value decodes, as it does in a `SKILL.md`.
    @Test func theDescriptionComesFromTheFrontMatter() throws {
        let root = try MarketplaceTestSupport.makeTempDirectory(withFiles: [
            Self.documentName: "---\nname: acme\ndescription: \(Self.description)\n---\n\n# Acme\n"
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(MarketplaceDocument.description(at: root.appendingPathComponent(Self.documentName)) == Self.description)
    }

    /// A location with no `MARKETPLACE.md` gives an empty text.
    @Test func noFileGivesAnEmptyText() throws {
        let root = try MarketplaceTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(MarketplaceDocument.description(at: root.appendingPathComponent(Self.documentName)).isEmpty)
    }

    /// A `MARKETPLACE.md` with no front matter gives an empty text.
    @Test func noFrontMatterGivesAnEmptyText() throws {
        let root = try MarketplaceTestSupport.makeTempDirectory(withFiles: [Self.documentName: "# Acme\n\nSome text.\n"])
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(MarketplaceDocument.description(at: root.appendingPathComponent(Self.documentName)).isEmpty)
    }

    // MARK: - SkillsRegistry.marketplaceDocument(id:)

    /// A marketplace-backed registry gives the document location of each
    /// marketplace id, and `nil` for an id that it has no layer for.
    @Test func theRegistryGivesTheDocumentOfEachMarketplace() throws {
        let projectRoot = try MarketplaceTestSupport.makeTempDirectory()
        let marketplaceRoot = try MarketplaceTestSupport.makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: projectRoot)
            try? FileManager.default.removeItem(at: marketplaceRoot)
        }
        let layer = MarketplaceTestSupport.makeMarketplaceLayer(
            root: marketplaceRoot, id: Self.marketplaceID, sha: Self.sha)
        let registry = FakeMarketplaceProvider(layers: [layer]).makeRegistry(projectRoot: projectRoot)

        #expect(registry.marketplaceDocument(id: Self.marketplaceID) == layer.marketplaceDocument)
        #expect(registry.marketplaceDocument(id: "other") == nil)
    }

    /// A local marketplace has its skills in `<folder>/skills` but its
    /// document in `<folder>`. The description comes from the document, not
    /// from the layer root.
    @Test func theDescriptionComesFromTheMarketplaceRootNotTheLayerRoot() throws {
        let projectRoot = try MarketplaceTestSupport.makeTempDirectory()
        let folder = try MarketplaceTestSupport.makeTempDirectory(withFiles: [
            "\(Self.documentName)": "---\ndescription: \(Self.description)\n---\n",
            "\(Self.skillsFolderName)/.keep": "",
        ])
        defer {
            try? FileManager.default.removeItem(at: projectRoot)
            try? FileManager.default.removeItem(at: folder)
        }
        let layer = MarketplaceLayer(
            layer: DotfolderStack.Layer(
                source: .marketplace, root: folder.appendingPathComponent(Self.skillsFolderName, isDirectory: true)),
            provenance: MarketplaceProvenance(id: Self.marketplaceID, url: folder.absoluteString),
            isWatchable: true, marketplaceRoot: folder)
        let registry = FakeMarketplaceProvider(layers: [layer]).makeRegistry(projectRoot: projectRoot)

        #expect(registry.marketplaceDescription(id: Self.marketplaceID) == Self.description)
    }

    /// A registry with no marketplace provider gives no document.
    @Test func aRegistryWithNoMarketplaceGivesNoDocument() throws {
        let root = try MarketplaceTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let registry = SkillsRegistry(layers: [DotfolderStack.Layer(source: .project, root: root)], mode: .open)

        #expect(registry.marketplaceDocument(id: Self.marketplaceID) == nil)
        #expect(registry.marketplaceDescription(id: Self.marketplaceID).isEmpty)
    }
}
