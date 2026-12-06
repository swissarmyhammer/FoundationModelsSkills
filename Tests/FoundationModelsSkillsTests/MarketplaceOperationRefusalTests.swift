import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The `skills` tool has no marketplace operation (D249): an `op` that names a
/// marketplace runs nothing, and its answer names the `marketplaces` tool.
struct MarketplaceOperationRefusalTests {
    /// The word that no op of the tool has.
    private static let marketplaceWord = "marketplace"

    /// The name of a skill that a test writes in the project layer.
    private static let skillID = "keep-me"

    /// Ops that name a marketplace: each older operation, and other
    /// spellings.
    private static let marketplaceOps = [
        "add marketplace", "edit marketplace", "remove marketplace", "list marketplace", "show marketplace",
        "reset marketplace", "update marketplaces", "list_marketplaces", "marketplace-show", "resetMarketplaces",
        "ADD MARKETPLACE",
    ]

    /// The answer for `op`.
    ///
    /// - Parameter op: The op of the call.
    /// - Returns: The sentence that names the `marketplaces` tool.
    private static func refusal(of op: String) -> String {
        "The `skills` tool has no operation `\(op)`. "
            + "Call the `marketplaces` tool to read or change a marketplace."
    }

    /// A call for a model gets the name of the `marketplaces` tool.
    @Test(arguments: marketplaceOps)
    func aMarketplaceOpNamesTheMarketplacesTool(op: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.tool.call(
            arguments: GeneratedContent(properties: ["op": op, "id": Self.skillID]))

        #expect(answer == Self.refusal(of: op))
    }

    /// A host that shows a thrown error gets the same sentence.
    @Test func performThrowsTheRefusal() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let op = "add marketplace"

        let error = await #expect(throws: MarketplaceOperationRefusal.self) {
            try await fixture.tool.perform(GeneratedContent(properties: ["op": op]))
        }

        #expect(error.map { "\($0)" } == Self.refusal(of: op))
    }

    /// A payload in one `arguments` key, as an object or as a JSON text, gets
    /// the same answer.
    @Test(arguments: [
        #"{"arguments": {"op": "list marketplace"}}"#,
        #"{"arguments": "{\"op\": \"list marketplace\"}"}"#,
        #"{"OP": "list marketplace"}"#,
    ])
    func aWrappedMarketplaceOpNamesTheMarketplacesTool(json: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.tool.call(arguments: GeneratedContent(json: json))

        #expect(answer == Self.refusal(of: "list marketplace"))
    }

    /// The word in another field is not an op: the skill operation runs.
    @Test func aMarketplaceInAnotherFieldIsNoRefusal() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.tool.call(
            arguments: GeneratedContent(properties: ["op": "search skill", "query": Self.marketplaceWord]))

        #expect(!answer.contains("has no operation"))
    }

    /// No operation of the tool names a marketplace, thus the refusal hides
    /// none.
    @Test func noOperationOfTheToolNamesAMarketplace() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let ops = fixture.tool.operations.map { $0.definitionType.opString }

        #expect(!ops.isEmpty)
        #expect(ops.filter { $0.contains(Self.marketplaceWord) }.isEmpty)
    }

    /// A call with no `op` and the keys `id` and `layer` fits `add skill`,
    /// `edit skill` and `remove skill`, thus it runs none of them.
    @Test func anIDAndALayerWithNoOpKeepTheSkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let skillFile = fixture.root.appending(path: "\(Self.skillID)/SKILL.md")
        try FileManager.default.createDirectory(
            at: skillFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("---\nname: \(Self.skillID)\ndescription: A skill.\n---\nThe body.\n".utf8).write(to: skillFile)

        _ = try await fixture.tool.call(
            arguments: GeneratedContent(properties: ["id": Self.skillID, "layer": "project"]))

        #expect(FileManager.default.fileExists(atPath: skillFile.path))
    }

    // MARK: - The names of the factories

    /// The full name of the retrieval factory stays. FoundationModelsAgents
    /// keeps a reference to it.
    @Test func theRetrievalFactoryKeepsItsName() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let factory = SkillsTool.make(
            registry:embedder:followReloads:catalogCharacterLimit:visibilityPredicate:sandboxProbe:)

        let tool = try await factory(
            Self.emptyRegistry(at: root), nil, true, SkillsTool.defaultCatalogCharacterLimit, { _ in true }, .live)

        #expect(tool.name == SkillsTool.toolName)
    }

    /// The full name of the model factory stays.
    @Test func theModelFactoryKeepsItsName() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let factory = SkillsTool.make(
            registry:model:embedder:followReloads:catalogCharacterLimit:visibilityPredicate:sandboxProbe:)

        let tool = try await factory(
            Self.emptyRegistry(at: root), ScriptedLanguageModel(""), nil, true,
            SkillsTool.defaultCatalogCharacterLimit, { _ in true }, .live)

        #expect(tool.name == SkillsTool.toolName)
    }

    // MARK: - Fixtures

    /// A skill registry over the folder `root`.
    ///
    /// - Parameter root: The folder of the one project layer.
    /// - Returns: The registry.
    private static func emptyRegistry(at root: URL) -> SkillsRegistry {
        SkillsRegistry(layers: [DotfolderStack.Layer(source: .project, root: root)], mode: .open)
    }

    /// An empty skill layer and the tool over it.
    private struct Fixture {
        /// The temporary root of the skill layer.
        let root: URL

        /// The tool under test.
        let tool: SkillsCatalogTool

        /// Builds the tool.
        ///
        /// - Throws: Whatever the folder or the tool assembly throws.
        init() throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            let registry = MarketplaceOperationRefusalTests.emptyRegistry(at: root)
            let searcher = MetadataSearcher(items: registry.metadata())
            tool = try SkillsTool.make(
                context: SkillsToolContext(
                    registry: registry, searchAgent: SkillSearchAgent(searcher: searcher), mode: .open))
        }

        /// Deletes the temporary root.
        func remove() {
            try? FileManager.default.removeItem(at: root)
        }
    }
}
