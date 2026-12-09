import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// An edit of one key of a `SKILL.md` frontmatter changes only the lines of
/// that key. Each comment, quote, blank line, unknown key, the key order, the
/// line breaks and the body stay byte for byte. A frontmatter that a line
/// edit cannot change gives `UNEDITABLE_FILE`, and the file does not change.
/// The edits are in the GraphQL group `skills` only, thus each test writes
/// through the endpoint.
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

    /// A user layer with the skill, and the tool and its endpoint over it.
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

        /// Runs `updateSkill` of the skill on the endpoint of the tool.
        ///
        /// - Parameter fields: The other fields of the input, in GraphQL.
        /// - Returns: The parsed response.
        /// - Throws: An error of the endpoint.
        func update(_ fields: String) async throws -> GraphQLTestSupport.Reply {
            try await GraphQLTestSupport.reply(
                to: "mutation { updateSkill(input: { id: \"\(SkillFrontmatterBytesTests.skillID)\", \(fields) }) { id } }",
                of: tool)
        }

        /// The text of the `SKILL.md` now.
        func fileText() throws -> String {
            try LayerFixtureSupport.readText(at: "\(SkillFrontmatterBytesTests.skillID)/SKILL.md", in: root)
        }

        func remove() {
            LayerFixtureSupport.removeDirectories([root])
        }
    }

    /// `updateSkill` with a description, and with `enabled` false, each
    /// change only the line of their key.
    @Test(arguments: [
        (
            fields: #"description: "A new description.""#,
            expected: original.replacingOccurrences(
                of: "description: 'Keeps each byte.'", with: "description: A new description.")
        ),
        (
            fields: "enabled: false",
            expected: original.replacingOccurrences(
                of: "x-owner: team # an unknown key\r\n", with: "x-owner: team # an unknown key\r\nenabled: false\r\n")
        ),
    ])
    func anEditOfOneKeyLeavesEachOtherByteAsItWas(fields: String, expected: String) async throws {
        let fixture = try Fixture(text: Self.original)
        defer { fixture.remove() }

        _ = try await fixture.update(fields)

        #expect(try fixture.fileText() == expected)
    }

    /// `updateSkill` with `enabled` true of a skill that is off changes only
    /// the value of `enabled`.
    @Test func turningASkillOnChangesOnlyTheValueOfEnabled() async throws {
        let off = Self.original.replacingOccurrences(of: "license:", with: "enabled: false # was off\r\nlicense:")
        let fixture = try Fixture(text: off)
        defer { fixture.remove() }

        _ = try await fixture.update("enabled: true")

        #expect(
            try fixture.fileText()
                == off.replacingOccurrences(of: "enabled: false # was off", with: "enabled: true # was off"))
    }

    /// A frontmatter that is one flow mapping cannot be edited by lines: the
    /// endpoint gives the code of the refused line edit, `UNEDITABLE_FILE`,
    /// for a new description and for each value of `enabled`, and the file
    /// does not change.
    @Test(arguments: [#"description: "New.""#, "enabled: false", "enabled: true"])
    func aFlowMappingGivesUneditableFile(fields: String) async throws {
        let flow = "---\n{name: kept, description: In one line.}\n---\nDo the work.\n"
        let fixture = try Fixture(text: flow)
        defer { fixture.remove() }

        let reply = try await fixture.update(fields)

        #expect(reply.codes == ["UNEDITABLE_FILE"])
        #expect(try fixture.fileText() == flow)
    }
}
