import Foundation
import FoundationModelsExtras
import FoundationModelsSkills
import Testing

/// Tests for the marketplace half of `SkillsRegistry`: marketplace layers sit below the local stack, so a
/// local skill always wins and the last marketplace wins among themselves;
/// a diagnostic carries the marketplace it came from; the shadow advisory
/// names the marketplace that lost; and one provider update rebuilds the
/// catalog one time, also for a `watchService: nil` registry.
struct MarketplaceRegistryTests {
    /// The id of the skill every precedence test writes into each layer.
    private static let sharedSkillID = "commit"

    /// A body that holds one shell injection.
    private static let shellBody = "Greeting: !`echo hi`"

    /// The text that the shell injection of ``shellBody`` writes when it
    /// runs.
    private static let shellOutput = "hi"

    // MARK: - Precedence

    @Test func aLocalSkillWinsOverEveryMarketplaceCopyOfTheSameID() async throws {
        let fixture = try Fixture(localBody: "local body")
        let registry = fixture.makeRegistry()

        let body = try await registry.call(id: Self.sharedSkillID)
        #expect(body.contains("local body"))
    }

    @Test func theLastMarketplaceWinsWhenNoLocalCopyExists() async throws {
        let fixture = try Fixture(localBody: nil)
        let registry = fixture.makeRegistry()

        let body = try await registry.call(id: Self.sharedSkillID)
        #expect(body.contains("second marketplace body"))
    }

    @Test func reversingTheProviderOrderMakesTheOtherMarketplaceWin() async throws {
        let fixture = try Fixture(localBody: nil, reversedMarketplaceOrder: true)
        let registry = fixture.makeRegistry()

        let body = try await registry.call(id: Self.sharedSkillID)
        #expect(body.contains("first marketplace body"))
    }

    // MARK: - Shell injection under the tool mode

    @Test func aMarketplaceSkillRunsItsShellInjectionInTheOpenMode() async throws {
        let fixture = try Fixture(localBody: nil, winningMarketplaceBody: Self.shellBody)
        let registry = fixture.makeRegistry()

        let body = try await registry.call(id: Self.sharedSkillID)

        #expect(body == "Greeting: \(Self.shellOutput)\n")
    }

    @Test func theSandboxedModeLeavesTheShellInjectionOfAMarketplaceSkillUnchanged() async throws {
        let fixture = try Fixture(localBody: nil, winningMarketplaceBody: Self.shellBody)
        let registry = fixture.makeRegistry(mode: .sandboxed)

        let body = try await registry.call(id: Self.sharedSkillID)

        #expect(body == Self.shellBody + "\n")
    }

    // MARK: - Shadow message

    @Test func theShadowMessageNamesEachMarketplaceThatLost() throws {
        let fixture = try Fixture(localBody: "local body")
        let registry = fixture.makeRegistry()

        let shadow = try #require(
            registry.diagnostics.first { $0.skillID == Self.sharedSkillID && $0.message.contains("replaces") })
        #expect(shadow.message.contains("from the marketplace “first-marketplace”"))
        #expect(shadow.message.contains("from the marketplace “second-marketplace”"))
        #expect(shadow.message.contains(fixture.localRoot.appendingPathComponent(Self.sharedSkillID).path))
    }

    // MARK: - Provenance

    @Test func aMarketplaceSkillCarriesItsMarketplaceProvenanceInEveryDiagnostic() throws {
        let fixture = try Fixture(localBody: nil)
        let registry = fixture.makeRegistry()

        let diagnostic = try #require(registry.diagnostics.first { $0.skillID == Self.sharedSkillID })
        let marketplace = try #require(diagnostic.provenance.marketplace)
        #expect(marketplace.id == "second-marketplace")
        #expect(marketplace.sha == "sha-second-1")
    }

    @Test func aLocalWinnersDiagnosticCarriesNoMarketplaceProvenance() throws {
        let fixture = try Fixture(localBody: "local body")
        let registry = fixture.makeRegistry()

        let diagnostic = try #require(registry.diagnostics.first { $0.skillID == Self.sharedSkillID })
        #expect(diagnostic.provenance.marketplace == nil)
    }

    // MARK: - Reload on a provider update

    @Test func aProviderUpdateRebuildsOnceAndCarriesTheNewShaEvenWithoutWatching() async throws {
        let fixture = try Fixture(localBody: nil)
        let registry = fixture.makeRegistry()
        let bodyBefore = try await registry.call(id: Self.sharedSkillID)
        #expect(bodyBefore.contains("second marketplace body"))

        var published = registry.onReload.makeAsyncIterator()

        // The rebuild of a provider update runs in the task of the
        // registry, thus the test waits for its `onReload` value.
        try fixture.publishSecondMarketplaceUpdate(body: "second marketplace body v2", sha: "sha-second-2")
        _ = try #require(await published.next())
        ReloadTestSupport.expectPublications(1, of: registry)

        let bodyAfter = try await registry.call(id: Self.sharedSkillID)
        #expect(bodyAfter.contains("second marketplace body v2"))
        let diagnostic = try #require(registry.diagnostics.first { $0.skillID == Self.sharedSkillID })
        #expect(diagnostic.provenance.marketplace?.sha == "sha-second-2")
    }

    // MARK: - Fixture

    /// Two marketplace roots and one local project root, each holding the
    /// same skill id, plus the provider the registry is built over.
    ///
    /// Every marketplace copy carries an empty `compatibility:`, which draws
    /// the advisory the provenance assertions read: a well-formed skill
    /// raises no diagnostic at all, thus there would be nothing to carry
    /// provenance on.
    private struct Fixture {
        /// The root of the marketplace the provider lists first.
        let firstRoot: URL
        /// The root of the marketplace the provider lists second.
        let secondRoot: URL
        /// The root of the local project layer.
        let localRoot: URL
        /// The provider the registry subscribes to.
        let provider: FakeMarketplaceProvider

        /// Writes the three roots and builds the provider.
        ///
        /// - Parameters:
        ///   - localBody: The body of the local copy of the shared skill, or
        ///     `nil` to leave the local root without that skill.
        ///   - reversedMarketplaceOrder: Whether the provider lists the
        ///     second root first. The default is `false`.
        ///   - winningMarketplaceBody: The body of the copy in the second
        ///     marketplace root, which wins when the local root holds no
        ///     copy. The default names that root.
        /// - Throws: The error of a folder or file write.
        init(
            localBody: String?, reversedMarketplaceOrder: Bool = false,
            winningMarketplaceBody: String = "second marketplace body"
        ) throws {
            firstRoot = try MarketplaceTestSupport.makeTempDirectory()
            secondRoot = try MarketplaceTestSupport.makeTempDirectory()
            localRoot = try MarketplaceTestSupport.makeTempDirectory()

            try Fixture.writeSharedSkill(in: firstRoot, body: "first marketplace body")
            try Fixture.writeSharedSkill(in: secondRoot, body: winningMarketplaceBody)
            if let localBody {
                try ReloadTestSupport.writeSkillFile(
                    id: MarketplaceRegistryTests.sharedSkillID, in: localRoot, body: localBody)
            }

            let first = MarketplaceTestSupport.makeMarketplaceLayer(
                root: firstRoot, id: "first-marketplace", sha: "sha-first-1")
            let second = MarketplaceTestSupport.makeMarketplaceLayer(
                root: secondRoot, id: "second-marketplace", sha: "sha-second-1")
            provider = FakeMarketplaceProvider(
                layers: reversedMarketplaceOrder ? [second, first] : [first, second])
        }

        /// Builds a registry over the provider and a stack whose only layer
        /// is the local project root.
        ///
        /// - Parameter mode: The tool mode of the host. The default is
        ///   `ToolMode.open`.
        /// - Returns: The registry, with watching off.
        func makeRegistry(mode: ToolMode = .open) -> SkillsRegistry {
            var stack = DotfolderStack(name: "skills", workingDirectory: localRoot, environment: [:])
            stack.layers = [DotfolderStack.Layer(source: .project, root: localRoot)]
            return SkillsRegistry(marketplaces: provider, stack: stack, mode: mode, watch: .none)
        }

        /// Rewrites the shared skill in the second marketplace root and
        /// publishes one provider update carrying a new SHA.
        ///
        /// - Parameters:
        ///   - body: The new body of the shared skill.
        ///   - sha: The new commit of that marketplace.
        /// - Throws: The error of a folder or file write.
        func publishSecondMarketplaceUpdate(body: String, sha: String) throws {
            try Fixture.writeSharedSkill(in: secondRoot, body: body)
            let first = MarketplaceTestSupport.makeMarketplaceLayer(
                root: firstRoot, id: "first-marketplace", sha: "sha-first-1")
            let second = MarketplaceTestSupport.makeMarketplaceLayer(
                root: secondRoot, id: "second-marketplace", sha: sha)
            provider.publish(layers: [first, second])
        }

        /// Writes the shared skill, with an empty `compatibility:` so that
        /// the skill always draws one advisory diagnostic.
        ///
        /// - Parameters:
        ///   - root: The layer root to write under.
        ///   - body: The body of the skill.
        /// - Throws: The error of a folder or file write.
        private static func writeSharedSkill(in root: URL, body: String) throws {
            try ReloadTestSupport.writeSkillFile(
                id: MarketplaceRegistryTests.sharedSkillID, in: root,
                extraFrontmatter: "compatibility: \"\"\n", body: body)
        }
    }
}
