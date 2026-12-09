import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// A write of a `SKILL.md` whose template has a wrong syntax: the tool and the
/// endpoint refuse it with the cause, and no file changes.
struct SkillWriteTemplateTests {
    /// The skill of the fixture.
    private static let skillID = "mine"

    /// The text of the `SKILL.md` of the fixture.
    private static let skillText = text()

    /// A template that is not closed.
    private static let openTemplate = "{% if a %} Not closed."

    /// A template with a filter that only a trusted layer permits.
    private static let trustedTemplate = "Says {{ a | uppercase }}."

    /// Makes the text of a `SKILL.md`.
    private static func text(
        id: String = skillID, description: String = "Says hello.", note: String = "Fine.", body: String = "Say hello."
    ) -> String {
        "---\nname: \(id)\ndescription: \"\(description)\"\nmetadata:\n  note: \"\(note)\"\n---\n\(body)\n"
    }

    /// The name of each text of a `SKILL.md` with a wrong template, and the
    /// full file.
    private static let wrongTexts: [(field: String, text: String)] = [
        ("description", text(description: openTemplate)), ("metadata.note", text(note: openTemplate)),
        ("body", text(body: openTemplate)), ("body", text(body: trustedTemplate)),
    ]

    // MARK: - The tool

    /// `edit skill` refuses each wrong template, and names the text and the
    /// cause.
    @Test(arguments: wrongTexts)
    func editSkillRefusesAWrongTemplate(field: String, text: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call(["op": "edit skill", "id": Self.skillID, "content": text])

        #expect(
            answer.toolAnswerCorrection?.hasPrefix(
                "The `SKILL.md` of `mine` was not written: `\(field)` does not render: ") == true)
        #expect(answer.contains("endif") || answer.contains("uppercase"), "the answer must have the cause: \(answer)")
        #expect(try fixture.storedText() == Self.skillText)
    }

    /// `add skill` refuses a wrong template in the separate field, and makes no
    /// folder.
    @Test func addSkillRefusesAWrongTemplate() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call(
            ["op": "add skill", "id": "fresh", "description": "Says it.", "body": Self.openTemplate])

        #expect(
            answer.toolAnswerCorrection?.hasPrefix(
                "The `SKILL.md` of `fresh` was not written: `body` does not render: ") == true)
        #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("fresh").path))
    }

    /// The check reads no command as a template, starts none, and opens no
    /// partial, as the check of a load.
    @Test(arguments: ["Now: !`touch ran; echo '{{ a | uppercase }}'`", #"{% include "later.md" %}"#])
    func editSkillAcceptsACommandAndAMissingPartial(body: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let text = Self.text(body: body)

        _ = try await fixture.call(["op": "edit skill", "id": Self.skillID, "content": text])

        #expect(try fixture.storedText() == text)
        let marker = fixture.root.appendingPathComponent(Self.skillID).appendingPathComponent("ran")
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    /// A write of another file of the skill has no template check.
    @Test func editSkillOfAnotherFileHasNoTemplateCheck() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.call(
            ["op": "edit skill", "id": Self.skillID, "path": "notes.md", "content": Self.openTemplate])

        let file = fixture.root.appendingPathComponent(Self.skillID).appendingPathComponent("notes.md")
        #expect(try String(contentsOf: file, encoding: .utf8) == Self.openTemplate)
    }

    // MARK: - The endpoint

    /// Each mutation refuses a wrong template with `INVALID_SKILL`, and writes
    /// nothing.
    @Test(arguments: [
        #"addSkill(input: { id: "fresh", description: "Says it.", body: "{% if a %}" }) { id }"#,
        #"updateSkill(input: { id: "mine", body: "{% if a %}" }) { id }"#,
        #"updateSkill(input: { id: "mine", description: "{% if a %}" }) { id }"#,
    ])
    func aMutationRefusesAWrongTemplate(mutation: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await GraphQLTestSupport.reply(
            to: "mutation { \(mutation) }", of: SkillsGraph(registry: fixture.registry), viewer: nil)

        #expect(reply.codes == ["INVALID_SKILL"])
        #expect(try fixture.storedText() == Self.skillText)
        #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("fresh").path))
    }

    // MARK: - Fixture

    /// A user layer with one skill.
    private struct Fixture {
        let root: URL
        let registry: SkillsRegistry

        init() throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            _ = try LayerFixtureSupport.writeTextFile(
                SkillWriteTemplateTests.skillText,
                at: "\(SkillWriteTemplateTests.skillID)/\(SkillDiscovery.skillFileName)", in: root)
            registry = SkillsRegistry(layers: [DotfolderStack.Layer(source: .user, root: root)], mode: .open)
        }

        func call(_ fields: [String: String]) async throws -> String {
            let tool = try await SkillsTool.make(registry: registry, sandboxProbe: .fixed(false))
            let properties: [(String, any ConvertibleToGeneratedContent)] = fields.map { ($0.key, $0.value) }
            return try await tool.call(
                arguments: GeneratedContent(properties: properties, uniquingKeysWith: { _, new in new }))
        }

        func storedText() throws -> String {
            let folder = root.appendingPathComponent(SkillWriteTemplateTests.skillID)
            return try String(contentsOf: SkillDiscovery.skillFileURL(in: folder), encoding: .utf8)
        }

        func remove() {
            LayerFixtureSupport.removeDirectories([root])
        }
    }
}
