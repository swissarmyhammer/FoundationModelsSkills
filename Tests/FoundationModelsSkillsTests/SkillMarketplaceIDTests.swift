import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// `marketplaceId` of a skill (D249): the id of the marketplace that gives it,
/// in the endpoint and in `show skill`. A local skill has none.
struct SkillMarketplaceIDTests {
    /// The id of the fixture marketplace.
    private static let marketplaceID = "market"

    /// The commit of the fixture snapshot.
    private static let sha = "1a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b"

    /// The skill that only the marketplace layer holds.
    private static let marketplaceSkillID = "from-marketplace"

    /// The skill that only the project layer holds.
    private static let projectSkillID = "from-project"

    /// The skill that the two layers hold. The project layer wins it.
    private static let sharedSkillID = "shared"

    /// The endpoint gives the id for the marketplace skill only.
    @Test(arguments: [(marketplaceSkillID, Optional(marketplaceID)), (projectSkillID, nil), (sharedSkillID, nil)])
    func theEndpointGivesTheMarketplaceID(id: String, expected: String?) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await GraphQLTestSupport.reply(
            to: "{ skill(id: \"\(id)\") { marketplaceId } }", of: SkillsGraph(registry: fixture.registry), viewer: nil)
        let skill = try #require(reply.data?["skill"] as? [String: Any])

        #expect(skill["marketplaceId"] as? String == expected)
    }

    /// `show skill` gives the line for the marketplace skill only.
    @Test(arguments: [(marketplaceSkillID, true), (projectSkillID, false), (sharedSkillID, false)])
    func showSkillGivesTheMarketplaceID(id: String, hasLine: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let tool = try SkillsTool.make(context: ResourceTestSupport.makeContext(registry: fixture.registry))

        let answer = try await tool.call(arguments: GeneratedContent(properties: ["op": "show skill", "id": id]))

        #expect(answer.contains("\nmarketplaceId: \(Self.marketplaceID)\n") == hasLine)
    }

    /// The filter of a list finds a skill by its marketplace, in the shared
    /// reference form of the registry: `marketplace:<id>` and
    /// `marketplace.id:<id>` give the marketplace skill only. The shared
    /// skill is also in the project layer, which wins, thus it has no
    /// marketplace.
    @Test(arguments: ["marketplace:\(marketplaceID)", "marketplace.id:\(marketplaceID)"])
    func theFilterFindsTheSkillsOfAMarketplace(filter: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let context = try FixtureLibrary.makeSkillsToolContext(registry: fixture.registry)

        let answer = try await ListSkill(filter: filter, limit: nil, cursor: nil).execute(in: context)

        #expect(SkillLineReader.ids(in: answer) == [Self.marketplaceSkillID])
    }

    /// A registry over one marketplace layer and one project layer.
    private struct Fixture {
        /// The root of the marketplace layer.
        let marketplaceRoot: URL

        /// The root of the project layer.
        let projectRoot: URL

        /// The registry under test.
        let registry: SkillsRegistry

        /// Writes the skills of the two layers, and builds the registry.
        ///
        /// - Throws: Whatever a directory or a file write throws.
        init() throws {
            marketplaceRoot = try HotReloadTestSupport.makeTempDirectory()
            projectRoot = try HotReloadTestSupport.makeTempDirectory()
            for id in [SkillMarketplaceIDTests.marketplaceSkillID, SkillMarketplaceIDTests.sharedSkillID] {
                try ReloadTestSupport.writeSkillFile(id: id, in: marketplaceRoot)
            }
            for id in [SkillMarketplaceIDTests.projectSkillID, SkillMarketplaceIDTests.sharedSkillID] {
                try ReloadTestSupport.writeSkillFile(id: id, in: projectRoot)
            }
            let layer = MarketplaceTestSupport.makeMarketplaceLayer(
                root: marketplaceRoot, id: SkillMarketplaceIDTests.marketplaceID, sha: SkillMarketplaceIDTests.sha)
            registry = FakeMarketplaceProvider(layers: [layer]).makeRegistry(projectRoot: projectRoot)
        }

        /// Deletes the two roots.
        func remove() {
            try? FileManager.default.removeItem(at: marketplaceRoot)
            try? FileManager.default.removeItem(at: projectRoot)
        }
    }
}
