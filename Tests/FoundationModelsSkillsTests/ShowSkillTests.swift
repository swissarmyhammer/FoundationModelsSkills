import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// Tests for the fields of one skill, also of a skill that is off (D251).
/// `show skill` is in the GraphQL group `skills` only, thus the tests read the
/// query `skill` of the endpoint of the tool. A payload with only an `id`
/// still loads the skill through the tool.
///
/// Each test runs over ``Fixture``: a user layer with one skill that is on and
/// one that is off.
struct ShowSkillTests {
    /// The skill that is on.
    private static let onSkillID = "alpha"

    /// The skill that its `enabled` key turns off.
    private static let offSkillID = "bravo"

    /// The description of each skill.
    private static let skillDescription = "Greets a person."

    /// The body of each skill. `use skill` replaces the argument, and the
    /// query `skill` does not.
    private static let body = "Say hello to $ARGUMENTS."

    /// The query `skill` gives each field and the body, not rendered: the
    /// argument of the body stays as it is.
    @Test func theQueryGivesEachFieldAndTheBodyNotRendered() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let skill = try await fixture.skill(id: Self.onSkillID)

        #expect(skill["id"] as? String == Self.onSkillID && skill["name"] as? String == Self.onSkillID)
        #expect(skill["description"] as? String == Self.skillDescription)
        #expect(skill["enabled"] as? Bool == true)
        #expect((skill["body"] as? String)?.trimmingCharacters(in: .newlines) == Self.body)
    }

    /// The query `skill` gives a skill that is off.
    @Test func theQueryGivesASkillThatIsOff() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let skill = try await fixture.skill(id: Self.offSkillID)

        #expect(skill["id"] as? String == Self.offSkillID && skill["enabled"] as? Bool == false)
    }

    /// A payload with only an `id` still loads the skill: `defaultOp` settles
    /// the tie on `use skill`, not on `show skill`.
    @Test func anIDWithNoOpStillUsesTheSkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.tool.call(arguments: GeneratedContent(properties: ["id": Self.onSkillID]))

        #expect(answer == (try await fixture.registry.call(id: Self.onSkillID, arguments: [])))
    }

    /// The operation keeps its `id` through `generatedContent`.
    @Test func showSkillRoundTripsThroughGeneratedContent() throws {
        let original = ShowSkill(id: Self.onSkillID)

        #expect(try ShowSkill(original.generatedContent).id == original.id)
    }

    /// A user layer with the two skills, a registry over it, and the tool.
    private struct Fixture {
        /// The root of the user layer.
        private let root: URL

        /// The registry over the layer.
        let registry: SkillsRegistry

        /// The tool under test.
        let tool: SkillsCatalogTool

        /// Writes the skills, and builds the tool.
        ///
        /// - Throws: Whatever a file write or the assembly throws.
        init() throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            for (id, enabledLine) in [(ShowSkillTests.onSkillID, ""), (ShowSkillTests.offSkillID, "enabled: false\n")] {
                _ = try LayerFixtureSupport.writeTextFile(
                    "---\nname: \(id)\ndescription: \(ShowSkillTests.skillDescription)\n\(enabledLine)---\n\(ShowSkillTests.body)\n",
                    at: "\(id)/\(SkillDiscovery.skillFileName)", in: root)
            }
            registry = SkillsRegistry(layers: [DotfolderStack.Layer(source: .user, root: root)], mode: .open, watch: .none)
            tool = try SkillsTool.make(context: ResourceTestSupport.makeContext(registry: registry))
        }

        /// Runs the query `skill` of the endpoint of the tool.
        ///
        /// - Parameter id: The id of the skill.
        /// - Returns: The skill object.
        /// - Throws: An error of the endpoint, or a failure of `#require`
        ///   when the query gives no skill.
        func skill(id: String) async throws -> [String: Any] {
            let reply = try await GraphQLTestSupport.reply(
                to: "{ skill(id: \"\(id)\") { id name description enabled body } }", of: tool)
            return try #require(reply.data?["skill"] as? [String: Any])
        }

        /// Deletes the layer root.
        func remove() {
            try? FileManager.default.removeItem(at: root)
        }
    }
}
