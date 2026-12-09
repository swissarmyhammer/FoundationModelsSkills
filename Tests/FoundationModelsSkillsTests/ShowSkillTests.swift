import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// Tests for `show skill` of the `skills` tool: the fields of one skill as
/// plain text, also for a skill that is off (D251).
///
/// Each test calls `SkillsCatalogTool.call(arguments:)`, as a model does, over
/// ``Fixture``: a user layer with one skill that is on and one that is off.
struct ShowSkillTests {
    /// The skill that is on.
    private static let onSkillID = "alpha"

    /// The skill that its `enabled` key turns off.
    private static let offSkillID = "bravo"

    /// An id that no skill has.
    private static let missingSkillID = "nosuchskill"

    /// The description of each skill.
    private static let skillDescription = "Greets a person."

    /// The body of each skill. `use skill` replaces the argument, and `show
    /// skill` does not.
    private static let body = "Say hello to $ARGUMENTS."

    /// `show skill` gives each field and then the body, not rendered. `get
    /// skill`, and the noun in the plural, give the same answer.
    @Test(arguments: ["show skill", "get skill", "show skills", "get skills", "skill_get"])
    func showSkillGivesEachFieldAndTheBody(op: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call(op: op, id: Self.onSkillID)

        #expect(answer.trimmingCharacters(in: .newlines) == fixture.expectedAnswer(id: Self.onSkillID, isEnabled: true))
    }

    /// `show skill` works for a skill that is off.
    @Test func showSkillShowsASkillThatIsOff() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call(op: "show skill", id: Self.offSkillID)

        #expect(
            answer.trimmingCharacters(in: .newlines) == fixture.expectedAnswer(id: Self.offSkillID, isEnabled: false))
    }

    /// `show skill` of an id that no skill has gives the same tool answer as
    /// `use skill`: the `NOT_FOUND` of an unusable id.
    @Test func showSkillOfAMissingIDGivesTheAnswerOfUseSkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call(op: "show skill", id: Self.missingSkillID)
        let useAnswer = try await fixture.call(op: "use skill", id: Self.missingSkillID)

        #expect(answer.isToolAnswer(code: "NOT_FOUND") && answer == useAnswer)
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
            registry = SkillsRegistry(layers: [DotfolderStack.Layer(source: .user, root: root)], mode: .open)
            tool = try SkillsTool.make(context: ResourceTestSupport.makeContext(registry: registry))
        }

        /// Calls one operation with an `id`.
        ///
        /// - Parameters:
        ///   - op: The op string.
        ///   - id: The id of the skill.
        /// - Returns: The answer that the model reads.
        /// - Throws: An error of the tool.
        func call(op: String, id: String) async throws -> String {
            try await tool.call(arguments: GeneratedContent(properties: ["op": op, "id": id]))
        }

        /// The answer of `show skill`, with no newline at its end.
        ///
        /// The path comes from the registry, because a temporary folder can
        /// have a symbolic link in its path.
        ///
        /// - Parameters:
        ///   - id: The id of the skill.
        ///   - isEnabled: Whether the skill is on.
        /// - Returns: The text.
        func expectedAnswer(id: String, isEnabled: Bool) -> String {
            """
            id: \(id)
            name: \(id)
            description: \(ShowSkillTests.skillDescription)
            path: \(registry.skillContents()[id]?.path ?? "")
            layer: user (\(registry.skillContents()[id]?.layerRoot ?? ""))
            enabled: \(isEnabled)
            diagnostics: none

            \(ShowSkillTests.body)
            """
        }

        /// Deletes the layer root.
        func remove() {
            try? FileManager.default.removeItem(at: root)
        }
    }
}
