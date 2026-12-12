import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The mutations `useSkill` and `runScript` of the `skills` endpoint: the
/// same result as `use skill` and `run script` of the tool, with the same
/// gates.
struct SkillsGraphWorkTests {
    /// The skill with a granted script.
    private static let grantedID = "granted"

    /// The skill with a script and no grant.
    private static let ungrantedID = "ungranted"

    /// The script of the two skills.
    private static let scriptPath = "scripts/hello.sh"

    /// A client that is not a device of the user.

    /// Two skills with a script each, the context of the tool in a mode, and
    /// the endpoint of that tool.
    private struct Fixture {
        let root: URL
        let context: SkillsToolContext
        let tool: SkillsCatalogTool
        let graph: SkillsGraph

        init(mode: ToolMode = .open) throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            try ResourceTestSupport.writeMinimalSkillFile(
                id: SkillsGraphWorkTests.grantedID, in: root, allowedTools: ResourceTestSupport.everyScriptGrant)
            try ResourceTestSupport.writeMinimalSkillFile(id: SkillsGraphWorkTests.ungrantedID, in: root)
            for id in [SkillsGraphWorkTests.grantedID, SkillsGraphWorkTests.ungrantedID] {
                try ResourceTestSupport.writeExecutableShebangScript(named: "hello.sh", inSkillID: id, under: root)
            }
            context = try ResourceTestSupport.makeContext(roots: [root], mode: mode)
            tool = try SkillsTool.make(context: context)
            graph = try #require(tool.graphQLEndpoints.first as? SkillsGraph)
        }

        func reply(_ document: String, viewer: GraphQLViewer? = nil) async throws -> GraphQLTestSupport.Reply {
            try await GraphQLTestSupport.reply(to: document, of: graph, viewer: viewer)
        }

        func remove() {
            LayerFixtureSupport.removeDirectories([root])
        }
    }

    // MARK: - useSkill

    /// `useSkill` gives the text of `use skill`, in each mode.
    @Test(arguments: [ToolMode.open, .sandboxed])
    func useSkillGivesTheTextOfTheTool(mode: ToolMode) async throws {
        let fixture = try Fixture(mode: mode)
        defer { fixture.remove() }

        let tool = try #require(
            try await UseSkill(id: Self.grantedID).execute(in: fixture.context).successValue)
        let reply = try await fixture.reply(#"mutation { useSkill(input: { id: "\#(Self.grantedID)" }) }"#)

        #expect(reply.codes.isEmpty)
        #expect(reply.data?["useSkill"] as? String == tool)
    }

    /// An id that the tool cannot use gives `NOT_FOUND`.
    @Test func useSkillOfAnUnknownIDGivesNotFound() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(try await fixture.reply(#"mutation { useSkill(input: { id: "nope" }) }"#).codes == ["NOT_FOUND"])
    }

    // MARK: - runScript

    /// `runScript` gives the result of `run script`.
    @Test func runScriptGivesTheResultOfTheTool() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let tool = try #require(
            try await RunScript(id: Self.grantedID, path: Self.scriptPath).execute(in: fixture.context).successValue)
        let reply = try await fixture.reply(
            #"mutation { runScript(input: { id: "\#(Self.grantedID)", path: "\#(Self.scriptPath)" }) "#
                + "{ id path status exitCode lines output } }")
        let run = try #require(reply.data?["runScript"] as? [String: Any])

        #expect(reply.codes.isEmpty)
        #expect(run["id"] as? String == tool.id)
        #expect(run["path"] as? String == tool.path)
        #expect(run["status"] as? String == tool.status)
        #expect(run["exitCode"] as? Int == tool.exitCode)
        #expect(run["lines"] as? Int == tool.lines)
        #expect(run["output"] as? [String] == tool.output)
    }

    /// Each failure of `run script` gives its code: a refused grant, a path
    /// outside `scripts/`, a script that no layer holds, and an unknown id.
    @Test(arguments: [
        (id: ungrantedID, path: scriptPath, code: "SCRIPT_REFUSED"),
        (id: grantedID, path: "SKILL.md", code: "INVALID_SKILL"),
        (id: grantedID, path: "scripts/none.sh", code: "NOT_FOUND"),
        (id: "nope", path: scriptPath, code: "NOT_FOUND"),
    ])
    func aFailureOfRunScriptGivesItsCode(id: String, path: String, code: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.reply(#"mutation { runScript(input: { id: "\#(id)", path: "\#(path)" }) { status } }"#)

        #expect(reply.codes == [code])
    }

    /// The sandboxed mode has no `runScript`, as the tool has no
    /// `run script` in that mode.
    @Test func theSandboxedSchemaHasNoRunScript() throws {
        let open = try Fixture()
        defer { open.remove() }
        let sandboxed = try Fixture(mode: .sandboxed)
        defer { sandboxed.remove() }

        #expect(open.graph.schema.contains("runScript("))
        #expect(!sandboxed.graph.schema.contains("runScript("))
    }
}
