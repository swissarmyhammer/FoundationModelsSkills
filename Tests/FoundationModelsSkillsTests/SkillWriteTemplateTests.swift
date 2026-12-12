import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// A write of a `SKILL.md` whose template has a wrong syntax: the endpoint
/// refuses it with the cause, and no file changes. The writes are in the
/// GraphQL group `skills` only.
struct SkillWriteTemplateTests {
    /// The skill of the fixture.
    private static let skillID = "mine"

    /// The text of the `SKILL.md` of the fixture.
    private static let skillText = text()

    /// A template that is not closed.
    private static let openTemplate = "{% if a %} Not closed."

    /// A template with a filter that Stencil does not have.
    private static let unknownFilterTemplate = "Says {{ a | noSuchFilter }}."

    /// The word of the cause of ``openTemplate``: the tag that the template
    /// does not have.
    private static let openTemplateCause = "endif"

    /// The word of the cause of ``unknownFilterTemplate``: the filter that Stencil
    /// does not have.
    private static let unknownFilterCause = "noSuchFilter"

    /// Makes the text of a `SKILL.md`.
    private static func text(
        id: String = skillID, description: String = "Says hello.", note: String = "Fine.", body: String = "Say hello."
    ) -> String {
        "---\nname: \(id)\ndescription: \"\(description)\"\nmetadata:\n  note: \"\(note)\"\n---\n\(body)\n"
    }

    /// The name of each text of a `SKILL.md` with a wrong template, the full
    /// file, and the word of the cause that the correction names.
    private static let wrongTexts: [(field: String, text: String, cause: String)] = [
        ("description", text(description: openTemplate), openTemplateCause),
        ("metadata.note", text(note: openTemplate), openTemplateCause),
        ("body", text(body: openTemplate), openTemplateCause),
        ("body", text(body: unknownFilterTemplate), unknownFilterCause),
    ]

    // MARK: - The content of updateSkill

    /// `updateSkill` with `content` refuses each wrong template with
    /// `INVALID_SKILL`, names the text and the cause in its correction, and
    /// writes nothing.
    @Test(arguments: wrongTexts)
    func updateSkillRefusesAWrongTemplate(field: String, text: String, cause: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let response = try await fixture.update(content: text)

        #expect(try GraphQLTestSupport.codes(of: response) == ["INVALID_SKILL"])
        #expect(response.contains("The `SKILL.md` of `mine` was not written: `\(field)` does not render: "))
        #expect(response.contains(cause), "the response must have the cause `\(cause)`: \(response)")
        #expect(try fixture.storedText() == Self.skillText)
    }

    /// The check reads no command as a template, starts none, and opens no
    /// partial, as the check of a load.
    @Test(arguments: ["Now: !`touch ran; echo '{{ a | uppercase }}'`", #"{% include "later.md" %}"#])
    func updateSkillAcceptsACommandAndAMissingPartial(body: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let text = Self.text(body: body)

        let response = try await fixture.update(content: text)

        #expect(try GraphQLTestSupport.codes(of: response).isEmpty)
        #expect(try fixture.storedText() == text)
        let marker = fixture.root.appendingPathComponent(Self.skillID).appendingPathComponent("ran")
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    /// A write of another file of the skill has no template check.
    @Test func updateSkillOfAnotherFileHasNoTemplateCheck() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let response = try await fixture.update(content: Self.openTemplate, path: "notes.md")

        #expect(try GraphQLTestSupport.codes(of: response).isEmpty)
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
            to: "mutation { \(mutation) }", of: SkillsGraph(registry: fixture.registry),
            viewer: GraphQLTestSupport.person)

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
            registry = SkillsRegistry(layers: [DotfolderStack.Layer(source: .user, root: root)], mode: .open, watch: .none)
        }

        /// Runs `updateSkill` of the skill with `content`, and with `path`
        /// when it is not `nil`.
        ///
        /// - Parameters:
        ///   - content: The full new text of the file.
        ///   - path: The file of the skill, or `nil` for the `SKILL.md`.
        /// - Returns: The JSON text of the response.
        /// - Throws: An error of the endpoint, or of the encoder of the text.
        func update(content: String, path: String? = nil) async throws -> String {
            let pathField = path.map { ", path: \"\($0)\"" } ?? ""
            let document = GraphQLTestSupport.updateSkillDocument(
                id: SkillWriteTemplateTests.skillID,
                fields: "content: \(try GraphQLTestSupport.literal(content))\(pathField)")
            return try await GraphQLTestSupport.response(to: document, of: SkillsGraph(registry: registry), viewer: GraphQLTestSupport.person)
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
