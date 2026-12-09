import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// Enable and disable of a skill (D251): `enable skill` and `disable skill`
/// of the `skills` tool, and `enabled` in the input of `updateSkill`.
///
/// Each test uses ``Fixture``: a registry with a defaults, a user and a
/// project layer, and the tool and the endpoint over it.
struct SkillEnablementWriteTests {
    // MARK: - Constants

    /// The skill that each test writes.
    private static let skillID = "mine"

    /// A frontmatter value of `enabled` that is not a bool.
    private static let invalidEnabledLine = "enabled: \"no\"\n"

    // MARK: - The tool

    /// `disable skill` turns the skill off.
    @Test func disableSkillTurnsTheSkillOff() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .user)

        _ = try await fixture.call(op: "disable skill")

        #expect(fixture.isEnabled == false)
    }

    /// `enable skill` turns a skill that is off on again.
    @Test func enableSkillTurnsTheSkillOn() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .user, extraFrontmatter: "enabled: false\n")

        _ = try await fixture.call(op: "enable skill")

        #expect(fixture.isEnabled == true)
    }

    /// The answer names the skill, the layer and the path.
    @Test(arguments: [("enable skill", "Enabled"), ("disable skill", "Disabled")])
    func theAnswerIsOneSentence(op: String, action: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .user)

        let answer = try await fixture.call(op: op)

        let path = fixture.skillFile(in: .user).path
        #expect(answer == "\(action) the skill `\(Self.skillID)` in the user layer: `\(path)`.")
    }

    /// `edit skill` with `enabled` writes the same file and gives the same
    /// sentence as `enable skill` and `disable skill`, with the action of an
    /// edit.
    @Test(arguments: [(true, "enable skill"), (false, "disable skill")])
    func editSkillWithEnabledDoesWhatEnableAndDisableDo(isEnabled: Bool, op: String) async throws {
        let edited = try Fixture()
        defer { edited.remove() }
        try edited.writeSkill(in: .user, extraFrontmatter: "enabled: \(!isEnabled)\n")
        let other = try Fixture()
        defer { other.remove() }
        try other.writeSkill(in: .user, extraFrontmatter: "enabled: \(!isEnabled)\n")

        let answer = try await edited.tool.call(
            arguments: GeneratedContent(
                properties: ["op": "edit skill", "id": Self.skillID, "enabled": isEnabled]))
        _ = try await other.call(op: op)

        #expect(edited.isEnabled == isEnabled)
        #expect(try edited.text(in: .user) == (try other.text(in: .user)))
        let path = edited.skillFile(in: .user).path
        #expect(answer == "Edited the skill `\(Self.skillID)` in the user layer: `\(path)`.")
    }

    /// The write goes to the writable layer of the highest precedence that
    /// holds the skill, and the other copy stays as it is.
    @Test func disableSkillWritesTheHighestWritableLayer() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .user)
        try fixture.writeSkill(in: .project)
        let userText = try fixture.text(in: .user)

        _ = try await fixture.call(op: "disable skill")

        #expect(try fixture.text(in: .project).contains("enabled: false"))
        #expect(try fixture.text(in: .user) == userText)
    }

    /// A value of `enabled` that is not a bool is replaced by each operation.
    @Test(arguments: [("enable skill", true), ("disable skill", false)])
    func eachOperationRepairsAnInvalidEnabledValue(op: String, isEnabled: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .user, extraFrontmatter: Self.invalidEnabledLine)

        _ = try await fixture.call(op: op)

        #expect(try fixture.text(in: .user).contains("enabled: \(isEnabled)\n"))
        #expect(fixture.isEnabled == isEnabled && fixture.registry.diagnostics.isEmpty)
    }

    /// A skill that loads with a warning, here a name that is not the folder
    /// name, can be turned off and on again.
    @Test func aSkillWithAWarningCanBeTurnedOffAndOn() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .user, name: "other")

        _ = try await fixture.call(op: "disable skill")
        let afterDisable = fixture.isEnabled
        _ = try await fixture.call(op: "enable skill")

        #expect(afterDisable == false && fixture.isEnabled == true)
    }

    /// A skill that only a read-only layer holds turns on and off through
    /// the facts file of the user layer.
    @Test(arguments: [("enable skill", true), ("disable skill", false)])
    func aReadOnlySkillTurnsOnAndOffThroughTheFactsFile(op: String, isEnabled: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .defaults, extraFrontmatter: "enabled: \(!isEnabled)\n")

        _ = try await fixture.call(op: op)

        #expect(fixture.isEnabled == isEnabled)
    }

    /// The `SKILL.md` of a read-only skill stays as it was.
    @Test(arguments: ["enable skill", "disable skill"])
    func aReadOnlySkillKeepsItsFile(op: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .defaults)
        let text = try fixture.text(in: .defaults)

        _ = try await fixture.call(op: op)

        #expect(try fixture.text(in: .defaults) == text)
    }

    /// The answer of `enable skill` and of `disable skill` of a read-only
    /// skill names the facts file of the user layer.
    @Test(arguments: [("enable skill", "Enabled"), ("disable skill", "Disabled")])
    func theAnswerOfAReadOnlySkillNamesTheFactsFile(op: String, action: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .defaults)

        let answer = try await fixture.call(op: op)

        let path = CatalogItemFacts.fileURL(layerRoot: fixture.root(of: .user), nouns: SkillsTool.toolName).path
        #expect(answer == "\(action) the skill `\(Self.skillID)` in the user layer: `\(path)`.")
    }

    /// An id that no layer holds gives a corrective.
    @Test func aMissingSkillGivesACorrective() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call(op: "enable skill")

        #expect(answer.toolAnswerCorrection?.hasPrefix("The skill `\(Self.skillID)` is not in the user layer.") == true)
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

    /// `disable skill` gives a change with the id in `changed`.
    @Test func disableSkillGivesAChangeEvent() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeSkill(in: .user)
        // The endpoint of the test starts after the write of the fixture,
        // thus the change of that write is not in its log.
        let graph = try SkillsGraph(registry: fixture.registry)
        let start = try await GraphQLTestSupport.cursor(of: graph)

        _ = try await fixture.call(op: "disable skill")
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

    /// Three layers, a registry over them, and the tool and the endpoint over
    /// the registry.
    private struct Fixture {
        /// The source of each layer, lowest precedence first.
        private let sources: [DotfolderStack.Source] = [.defaults, .user, .project]

        /// The root of each layer, in the order of ``sources``.
        private let directories: [URL]

        /// The registry over the layers.
        let registry: SkillsRegistry

        /// The tool under test.
        let tool: SkillsCatalogTool

        /// The endpoint under test.
        private let graph: SkillsGraph

        /// Makes the layers, the registry, the tool and the endpoint.
        ///
        /// - Throws: Whatever a folder or an assembly throws.
        init() throws {
            directories = try LayerFixtureSupport.makeLayerDirectories(count: sources.count)
            registry = SkillsRegistry(
                layers: zip(sources, directories).map { DotfolderStack.Layer(source: $0, root: $1) }, mode: .open)
            tool = try SkillsTool.make(context: ResourceTestSupport.makeContext(registry: registry))
            graph = try SkillsGraph(registry: registry)
        }

        /// Whether the skill is on, or `nil` when it does not load.
        var isEnabled: Bool? {
            registry.records().first { $0.id == SkillEnablementWriteTests.skillID }?.isEnabled
        }

        /// Calls one operation of the tool for the skill.
        ///
        /// - Parameter op: The op string.
        /// - Returns: The answer.
        /// - Throws: An error of the tool.
        func call(op: String) async throws -> String {
            try await tool.call(
                arguments: GeneratedContent(properties: ["op": op, "id": SkillEnablementWriteTests.skillID]))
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
