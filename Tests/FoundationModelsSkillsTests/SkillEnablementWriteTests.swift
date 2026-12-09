import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// Enable and disable of a skill (D251): `enabled` in the input of
/// `updateSkill`. `enable skill` and `disable skill` are in the GraphQL group
/// `skills` only, thus each test writes through the endpoint.
///
/// Each test uses ``Fixture``: a registry with a defaults, a user and a
/// project layer, and the endpoint over it.
struct SkillEnablementWriteTests {
    // MARK: - Constants

    /// The skill that each test writes.
    private static let skillID = "mine"

    /// A frontmatter value of `enabled` that is not a bool.
    private static let invalidEnabledLine = "enabled: \"no\"\n"

    // MARK: - The layers

    /// The write goes to the writable layer of the highest precedence that
    /// holds the skill, and the other copy stays as it is.
    @Test func turningASkillOffWritesTheHighestWritableLayer() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .user)
        try fixture.writeSkill(in: .project)
        let userText = try fixture.text(in: .user)

        _ = try await fixture.update("enabled: false")

        #expect(try fixture.text(in: .project).contains("enabled: false"))
        #expect(try fixture.text(in: .user) == userText)
    }

    /// A value of `enabled` that is not a bool is replaced by each write of
    /// `enabled`.
    @Test(arguments: [true, false])
    func eachWriteOfEnabledRepairsAnInvalidValue(isEnabled: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .user, extraFrontmatter: Self.invalidEnabledLine)

        _ = try await fixture.update("enabled: \(isEnabled)")

        #expect(try fixture.text(in: .user).contains("enabled: \(isEnabled)\n"))
        #expect(fixture.isEnabled == isEnabled && fixture.registry.diagnostics.isEmpty)
    }

    /// A skill that loads with a warning, here a name that is not the folder
    /// name, can be turned off and on again.
    @Test func aSkillWithAWarningCanBeTurnedOffAndOn() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .user, name: "other")

        _ = try await fixture.update("enabled: false")
        let afterDisable = fixture.isEnabled
        _ = try await fixture.update("enabled: true")

        #expect(afterDisable == false && fixture.isEnabled == true)
    }

    /// The `SKILL.md` of a read-only skill stays as it was.
    @Test(arguments: [true, false])
    func aReadOnlySkillKeepsItsFile(isEnabled: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .defaults)
        let text = try fixture.text(in: .defaults)

        _ = try await fixture.update("enabled: \(isEnabled)")

        #expect(try fixture.text(in: .defaults) == text)
    }

    /// Each operation decodes its own payload.
    @Test func theOperationsRoundTripThroughGeneratedContent() throws {
        #expect(try EnableSkill(EnableSkill(id: Self.skillID).generatedContent).id == Self.skillID)
        #expect(try DisableSkill(DisableSkill(id: Self.skillID).generatedContent).id == Self.skillID)
    }

    // MARK: - The endpoint

    /// `updateSkill` with `enabled` turns the skill off and on.
    @Test(arguments: [true, false])
    func updateSkillWritesEnabled(isEnabled: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .user, extraFrontmatter: "enabled: \(!isEnabled)\n")

        let reply = try await fixture.update("enabled: \(isEnabled)")
        let skill = try #require(reply.data?["updateSkill"] as? [String: Any])

        #expect(skill["enabled"] as? Bool == isEnabled)
    }

    /// A description and `enabled` in one `updateSkill` are one reload.
    @Test func updateSkillWithADescriptionAndEnabledIsOneReload() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .user)
        let baseline = fixture.registry.reloadPublicationCount

        _ = try await fixture.update("description: \"Says goodbye.\", enabled: false")

        let text = try fixture.text(in: .user)
        #expect(text.contains("Says goodbye.") && text.contains("enabled: false"))
        ReloadTestSupport.expectPublications(baseline + 1, of: fixture.registry)
    }

    /// `updateSkill` with `enabled` false gives a change with the id in
    /// `changed`.
    @Test func turningASkillOffGivesAChangeEvent() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .user)
        // The endpoint of the test starts after the write of the fixture,
        // thus the change of that write is not in its log.
        let graph = try SkillsGraph(registry: fixture.registry)
        let start = try await GraphQLTestSupport.cursor(of: graph)

        _ = try await fixture.update("enabled: false")
        let stream = try await graph.subscribe(
            query: "subscription { changes(after: \"\(start)\") { changed } }", variables: [:], operationName: nil,
            viewer: nil)
        var iterator = stream.makeAsyncIterator()
        let event = try GraphQLTestSupport.changeEvent(in: try #require(try await iterator.next()))

        #expect(event["changed"] as? [String] == [Self.skillID])
    }

    /// `enabled` of a skill that only a read-only layer holds turns the
    /// skill on and off.
    @Test(arguments: [true, false])
    func updateSkillWritesEnabledOfAReadOnlySkill(isEnabled: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .defaults, extraFrontmatter: "enabled: \(!isEnabled)\n")

        let reply = try await fixture.update("enabled: \(isEnabled)")
        let skill = try #require(reply.data?["updateSkill"] as? [String: Any])

        #expect(skill["enabled"] as? Bool == isEnabled)
    }

    /// `enabled` of a skill that only a read-only layer holds goes to the
    /// entry of the skill in the facts file of the user layer.
    @Test(arguments: [true, false])
    func updateSkillWritesTheFactsEntryOfAReadOnlySkill(isEnabled: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .defaults, extraFrontmatter: "enabled: \(!isEnabled)\n")

        _ = try await fixture.update("enabled: \(isEnabled)")

        let facts = CatalogItemFacts(layerRoot: fixture.root(of: .user), nouns: SkillsTool.toolName)
        #expect(facts.facts(of: Self.skillID)?.enabled == isEnabled)
    }

    /// `enabled` with a description of a skill that only a read-only layer
    /// holds gives `SKILL_READ_ONLY`: the facts file keeps no description.
    @Test func updateSkillWithADescriptionOfAReadOnlySkillGivesSkillReadOnly() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .defaults)

        let reply = try await fixture.update("description: \"Says goodbye.\", enabled: false")

        #expect(reply.codes == ["SKILL_READ_ONLY"])
    }

    // MARK: - Fixture

    /// Three layers, a registry over them, and the endpoint over the
    /// registry.
    private struct Fixture {
        /// The source of each layer, lowest precedence first.
        private let sources: [DotfolderStack.Source] = [.defaults, .user, .project]

        /// The root of each layer, in the order of ``sources``.
        private let directories: [URL]

        /// The registry over the layers.
        let registry: SkillsRegistry

        /// The endpoint under test.
        private let graph: SkillsGraph

        /// Makes the layers, the registry and the endpoint.
        ///
        /// - Throws: Whatever a folder or an assembly throws.
        init() throws {
            directories = try LayerFixtureSupport.makeLayerDirectories(count: sources.count)
            registry = SkillsRegistry(
                layers: zip(sources, directories).map { DotfolderStack.Layer(source: $0, root: $1) }, mode: .open)
            graph = try SkillsGraph(registry: registry)
        }

        /// Whether the skill is on, or `nil` when it does not load.
        var isEnabled: Bool? {
            registry.records().first { $0.id == SkillEnablementWriteTests.skillID }?.isEnabled
        }

        /// Runs `updateSkill` of the skill.
        ///
        /// - Parameter fields: The other fields of the input.
        /// - Returns: The parsed response.
        /// - Throws: An error of the endpoint.
        func update(_ fields: String) async throws -> GraphQLTestSupport.Reply {
            try await GraphQLTestSupport.reply(
                to: "mutation { updateSkill(input: { id: \"\(SkillEnablementWriteTests.skillID)\", \(fields) }) "
                    + "{ id enabled } }",
                of: graph, viewer: nil)
        }

        /// Writes the skill into the layer of `source`, and reloads the
        /// registry.
        ///
        /// - Parameters:
        ///   - source: The source of the layer.
        ///   - name: The `name` value of the frontmatter.
        ///   - extraFrontmatter: More frontmatter lines, each ending in a
        ///     newline.
        /// - Throws: Whatever the file write throws.
        func writeSkill(
            in source: DotfolderStack.Source, name: String = SkillEnablementWriteTests.skillID,
            extraFrontmatter: String = ""
        ) throws {
            _ = try LayerFixtureSupport.writeTextFile(
                "---\nname: \(name)\ndescription: Greets a person.\n\(extraFrontmatter)---\nSay hello.\n",
                at: "\(SkillEnablementWriteTests.skillID)/\(SkillDiscovery.skillFileName)", in: root(of: source))
            registry.reload()
        }

        /// The skill file in the layer of `source`.
        ///
        /// - Parameter source: The source of the layer.
        /// - Returns: The URL of the file.
        func skillFile(in source: DotfolderStack.Source) -> URL {
            root(of: source).appendingPathComponent(SkillEnablementWriteTests.skillID, isDirectory: true)
                .appendingPathComponent(SkillDiscovery.skillFileName)
        }

        /// The text of the skill file in the layer of `source`.
        ///
        /// - Parameter source: The source of the layer.
        /// - Returns: The text.
        /// - Throws: Whatever the read throws.
        func text(in source: DotfolderStack.Source) throws -> String {
            try String(contentsOf: skillFile(in: source), encoding: .utf8)
        }

        /// Deletes the layer roots.
        func remove() {
            LayerFixtureSupport.removeDirectories(directories)
        }

        /// The root of the layer of `source`.
        ///
        /// - Parameter source: The source of the layer.
        /// - Returns: The root.
        func root(of source: DotfolderStack.Source) -> URL {
            directories[sources.firstIndex(of: source) ?? sources.startIndex]
        }
    }
}
