import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsSkills
import Operations
import Testing

/// Tests for the marketplace source text of a display row.
///
/// A `commandListing()` row names the marketplace that a skill came from. A
/// local skill names no marketplace. The source text of a marketplace row is
/// `<id>@<short commit>`: the display id and the first characters of the
/// commit of the snapshot.
///
/// The list of the `skills` endpoint gives each skill with its fields. No
/// field shows the URL of a marketplace.
struct MarketplaceProvenanceDisplayTests {
    /// The display id of the marketplace every case here builds.
    private static let marketplaceID = "swissarmyhammer-skills"

    /// The commit of the snapshot of the marketplace.
    private static let commit = "abc1234def5678"

    /// The first seven characters of ``commit``: the short commit that a
    /// marketplace row shows after the display id.
    private static let shortCommit = "abc1234"

    /// The id of the skill that only the marketplace root holds.
    private static let marketplaceSkillID = "review"

    /// The id of the skill that only the local root holds.
    private static let localSkillID = "commit"

    /// The text that starts the path of a URL. No field of the list may
    /// hold it.
    private static let urlSchemeSeparator = "://"

    // MARK: - The list of the endpoint

    @Test func noSkillOfTheListShowsTheURLOfTheMarketplace() async throws {
        let fixture = try Fixture()

        let response = try await fixture.listResponse()

        #expect(
            response.contains("\"\(Self.marketplaceSkillID)\""),
            "the response must list the marketplace skill, or the check below proves nothing")
        #expect(!response.contains(Self.urlSchemeSeparator))
    }

    // MARK: - commandListing()

    @Test func theCommandListingRowOfAMarketplaceSkillNamesTheMarketplaceAndTheShortCommit() throws {
        let fixture = try Fixture()

        let listing = fixture.makeRegistry().commandListing()

        let row = try #require(listing.first { $0.id == Self.marketplaceSkillID })
        #expect(row.source == "\(Self.marketplaceID)@\(Self.shortCommit)")
    }

    @Test func theCommandListingRowOfALocalSkillNamesNoSource() throws {
        let fixture = try Fixture()

        let listing = fixture.makeRegistry().commandListing()

        let row = try #require(listing.first { $0.id == Self.localSkillID })
        #expect(row.source == nil)
    }

    // MARK: - Fixture

    /// One marketplace root and one local project root, each holding a skill
    /// id the other does not, plus the provider the registry is built over.
    private struct Fixture {
        /// The root of the marketplace layer.
        let marketplaceRoot: URL

        /// The root of the local project layer.
        let localRoot: URL

        /// The provider the registry subscribes to.
        let provider: FakeMarketplaceProvider

        /// Writes the two roots and builds the provider.
        ///
        /// - Throws: The error of a folder or file write.
        init() throws {
            marketplaceRoot = try MarketplaceTestSupport.makeTempDirectory()
            localRoot = try MarketplaceTestSupport.makeTempDirectory()

            try ReloadTestSupport.writeSkillFile(
                id: MarketplaceProvenanceDisplayTests.marketplaceSkillID, in: marketplaceRoot)
            try ReloadTestSupport.writeSkillFile(
                id: MarketplaceProvenanceDisplayTests.localSkillID, in: localRoot)

            provider = FakeMarketplaceProvider(layers: [
                MarketplaceTestSupport.makeMarketplaceLayer(
                    root: marketplaceRoot, id: MarketplaceProvenanceDisplayTests.marketplaceID,
                    sha: MarketplaceProvenanceDisplayTests.commit)
            ])
        }

        /// Builds a registry over the provider and a stack whose only layer
        /// is the local project root.
        ///
        /// - Returns: The registry, with watching off.
        func makeRegistry() -> SkillsRegistry {
            var stack = DotfolderStack(name: "skills", workingDirectory: localRoot, environment: [:])
            stack.layers = [DotfolderStack.Layer(source: .project, root: localRoot)]
            return SkillsRegistry(marketplaces: provider, stack: stack, mode: .open, watch: .none)
        }

        /// Dispatches one `list skill` operation through the fused tool and
        /// gives the plain answer.
        ///
        /// The case goes through the endpoint of the real tool, thus it
        /// reads the response that a client sees.
        ///
        /// - Returns: The JSON text of the response.
        /// - Throws: Whatever the factory or the endpoint throws.
        func listResponse() async throws -> String {
            let tool = try await SkillsTool.make(registry: makeRegistry())
            return try await GraphQLTestSupport.endpoint(of: tool).execute(
                query: "{ skills { items { id name description path marketplaceId } } }", variables: [:],
                operationName: nil, viewer: nil)
        }
    }
}
