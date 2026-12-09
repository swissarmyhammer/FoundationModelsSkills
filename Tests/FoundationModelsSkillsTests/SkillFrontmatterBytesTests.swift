import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// An edit of one key of a `SKILL.md` frontmatter changes only the lines of
/// that key. Each comment, quote, blank line, unknown key, the key order, the
/// line breaks and the body stay byte for byte. A frontmatter that a line
/// edit cannot change gives `UNEDITABLE_FILE`, and the file does not change.
struct SkillFrontmatterBytesTests {
    /// The id of the skill of the fixture.
    private static let skillID = "kept"

    /// The `SKILL.md` before each edit: comments, quotes, a blank line, an
    /// unknown key and CRLF line breaks.
    private static let original =
        "---\r\n"
        + "# A comment before the keys.\r\n"
        + "name: kept # the id\r\n"
        + "description: 'Keeps each byte.'\r\n"
        + "\r\n"
        + "license: \"MIT\"\r\n"
        + "x-owner: team # an unknown key\r\n"
        + "---\r\n"
        + "Do the work.\r\n"

    /// A user layer with the skill, and the tool over it.
    private struct Fixture {
        let root: URL
        let tool: SkillsCatalogTool

        init(text: String) throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            _ = try LayerFixtureSupport.writeTextFile(
                text, at: "\(SkillFrontmatterBytesTests.skillID)/SKILL.md", in: root)
            let registry = SkillsRegistry(layers: [DotfolderStack.Layer(source: .user, root: root)], mode: .open)
            tool = try SkillsTool.make(context: ResourceTestSupport.makeContext(registry: registry))
        }

        /// Runs one call of the tool.
        func call(_ fields: [String: String]) async throws -> String {
            try await tool.call(arguments: ToolArguments.generatedContent(fields))
        }

        /// The text of the `SKILL.md` now.
        func fileText() throws -> String {
            try LayerFixtureSupport.readText(at: "\(SkillFrontmatterBytesTests.skillID)/SKILL.md", in: root)
        }

        func remove() {
            LayerFixtureSupport.removeDirectories([root])
        }
    }

    /// `edit skill` with a description, `disable skill` and `enable skill`
    /// each change only the line of their key.
    @Test(arguments: [
        (
            fields: ["op": "edit skill", "description": "A new description."],
            expected: original.replacingOccurrences(
                of: "description: 'Keeps each byte.'", with: "description: A new description.")
        ),
        (
            fields: ["op": "disable skill"],
            expected: original.replacingOccurrences(
                of: "x-owner: team # an unknown key\r\n", with: "x-owner: team # an unknown key\r\nenabled: false\r\n")
        ),
    ])
    func anEditOfOneKeyLeavesEachOtherByteAsItWas(fields: [String: String], expected: String) async throws {
        let fixture = try Fixture(text: Self.original)
        defer { fixture.remove() }

        _ = try await fixture.call(fields.merging(["id": Self.skillID]) { old, _ in old })

        #expect(try fixture.fileText() == expected)
    }

    /// `enable skill` of a skill that is off changes only the value of
    /// `enabled`.
    @Test func enableSkillChangesOnlyTheValueOfEnabled() async throws {
        let off = Self.original.replacingOccurrences(of: "license:", with: "enabled: false # was off\r\nlicense:")
        let fixture = try Fixture(text: off)
        defer { fixture.remove() }

        _ = try await fixture.call(["op": "enable skill", "id": Self.skillID])

        #expect(
            try fixture.fileText()
                == off.replacingOccurrences(of: "enabled: false # was off", with: "enabled: true # was off"))
    }

    /// A frontmatter that is one flow mapping cannot be edited by lines:
    /// `edit skill` refuses with a corrective that starts with the code
    /// `UNEDITABLE_FILE` and says what to do, and the file does not change.
    @Test func aFlowMappingGivesACorrectiveAndTheFileDoesNotChange() async throws {
        let flow = "---\n{name: kept, description: In one line.}\n---\nDo the work.\n"
        let fixture = try Fixture(text: flow)
        defer { fixture.remove() }

        let answer = try await fixture.call(["op": "edit skill", "id": Self.skillID, "description": "New."])

        #expect(answer.isToolAnswer(code: "UNEDITABLE_FILE"))
        #expect(answer.contains("Give the full text of the file with `content`, or change the file by hand."))
        #expect(try fixture.fileText() == flow)
    }

    /// The endpoint gives the code of the refused line edit,
    /// `UNEDITABLE_FILE`, and the file does not change.
    @Test func aFlowMappingGivesUneditableFileInTheEndpoint() async throws {
        let flow = "---\n{name: kept, description: In one line.}\n---\nDo the work.\n"
        let fixture = try Fixture(text: flow)
        defer { fixture.remove() }
        let graph = try #require(fixture.tool.graphQLEndpoints.first as? SkillsGraph)

        let reply = try await GraphQLTestSupport.reply(
            to: "mutation { updateSkill(input: { id: \"\(Self.skillID)\", enabled: false }) { id } }", of: graph,
            viewer: nil)

        #expect(reply.codes == ["UNEDITABLE_FILE"])
        #expect(try fixture.fileText() == flow)
    }

    /// `disable skill` and `enable skill` of a flow mapping refuse too, with
    /// advice that names `edit skill`, because they take no `content`.
    @Test(arguments: ["disable skill", "enable skill"])
    func aFlowMappingRefusesAChangeOfEnabledWithAdviceForThatOperation(op: String) async throws {
        let flow = "---\n{name: kept, description: In one line.}\n---\nDo the work.\n"
        let fixture = try Fixture(text: flow)
        defer { fixture.remove() }

        let answer = try await fixture.call(["op": op, "id": Self.skillID])

        #expect(answer.isToolAnswer(code: "UNEDITABLE_FILE"))
        #expect(answer.contains("Change the file by hand, or give its full text with `edit` and `content`."))
        #expect(try fixture.fileText() == flow)
    }

    // MARK: - A key that the operation does not have

    /// `edit skill` with a wrong key, `tittle`, runs with the keys that it
    /// knows, and its answer names the key that it ignored (Extras 1768128).
    @Test func editSkillWithAWrongKeyRunsAndNamesIt() async throws {
        let fixture = try Fixture(text: Self.original)
        defer { fixture.remove() }

        let answer = try await fixture.call([
            "op": "edit skill", "id": Self.skillID, "description": "A new description.", "tittle": "Wrong.",
        ])

        #expect(answer.contains("ignored: tittle"))
        #expect(
            try fixture.fileText()
                == Self.original.replacingOccurrences(
                    of: "description: 'Keeps each byte.'", with: "description: A new description."))
    }
}
