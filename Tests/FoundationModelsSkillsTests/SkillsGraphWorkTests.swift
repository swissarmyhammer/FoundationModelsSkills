import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The mutations `useSkill` and `runScript` of the `skills` endpoint: the
/// same result as `use skill` and `run script` of the tool, with the same
/// gates, and the field marks that name their operations and facts.
struct SkillsGraphWorkTests {
    /// The skill with a granted script.
    private static let grantedID = "granted"

    /// The skill with a script and no grant.
    private static let ungrantedID = "ungranted"

    /// The script of the two skills.
    private static let scriptPath = "scripts/hello.sh"

    /// A client that is not a device of the user.
    private static let externalClient = GraphQLViewer(clientId: "external-client", trust: .external)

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
        #expect(sandboxed.graph.fieldMarks["Mutation.runScript"] == nil)
    }

    // MARK: - The external viewer and the gate

    /// The endpoint and the gate refuse the two mutations for an external
    /// viewer, and the gate gives no denial for the agent.
    @Test(arguments: [
        #"mutation { useSkill(input: { id: "granted" }) }"#,
        #"mutation { runScript(input: { id: "granted", path: "scripts/hello.sh" }) { status } }"#,
    ])
    func anExternalViewerCannotRunWork(document: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.reply(document, viewer: Self.externalClient)
        let denial = await GraphQLGate.check(
            query: document, variables: [:], operationName: nil, endpoint: fixture.graph,
            viewer: Self.externalClient, checks: [])
        let agent = await GraphQLGate.check(
            query: document, variables: [:], operationName: nil, endpoint: fixture.graph, viewer: nil, checks: [])

        #expect(reply.codes == ["EXTERNAL_CLIENT_READ_ONLY"])
        #expect(denial?.code == "EXTERNAL_CLIENT_READ_ONLY")
        #expect(agent == nil)
    }

    // MARK: - The marks

    /// The marks name the facts of each operation: each fact for the work of
    /// `run script` and `use skill` in the open mode, `change` for `trash
    /// skill` and `restore skill`, `delete` for `empty trash`, and `read` for
    /// `use skill` in the sandboxed mode.
    @Test func theMarksNameTheFactsOfEachOperation() throws {
        let open = try Fixture()
        defer { open.remove() }
        let sandboxed = try Fixture(mode: .sandboxed)
        defer { sandboxed.remove() }

        let marks = open.graph.fieldMarks
        #expect(marks["Mutation.runScript"]?.operation?.facts == OperationFact.allCases)
        #expect(marks["Mutation.useSkill"]?.operation?.facts == OperationFact.allCases)
        #expect(marks["Mutation.trashSkill"]?.operation?.facts == [.change])
        #expect(marks["Mutation.restoreSkill"]?.operation?.facts == [.change])
        #expect(marks["Mutation.emptyTrash"]?.operation?.facts == [.delete])
        #expect(marks["Mutation.addSkill"]?.operation?.facts == [.change])
        #expect(marks["Query.skills"]?.externalViewer == true)
        #expect(marks["Mutation.useSkill"]?.externalViewer == false)
        #expect(sandboxed.graph.fieldMarks["Mutation.useSkill"]?.operation?.facts == [.read])
    }

    /// The operations of the tool that have no root field of their own:
    /// the catalog contract puts `enable <noun>` and `disable <noun>` in the
    /// field `enabled` of the input of `update<Noun>`, and `tag <noun>` and
    /// `untag <noun>` in the fields `addTags` and `removeTags`.
    private static let operationsWithNoField: [GraphQLOperationException] = [
        .operation("enable skill", reason: "the field enabled of the input of updateSkill does it (catalog contract)"),
        .operation("disable skill", reason: "the field enabled of the input of updateSkill does it (catalog contract)"),
        .operation("tag skill", reason: "the field addTags of the input of updateSkill does it (catalog contract)"),
        .operation("untag skill", reason: "the field removeTags of the input of updateSkill does it (catalog contract)"),
    ]

    /// The statement of the one read-only operation on a mutation: in the
    /// sandboxed mode `use skill` starts no process and only reads, and
    /// `useSkill` is one mutation in both modes (decision of the
    /// coordinator, 2026-12-07, option A).
    private static let readOnlyUseSkill = GraphQLOperationException.readOnlyMutation(
        "use skill",
        reason: "useSkill is one mutation in both modes; in the open mode the render runs the shell commands of "
            + "the body, and in the sandboxed mode it starts no process and only reads")

    /// The check of Extras finds each operation of the tool on its root
    /// field, with its facts and its names, in each mode. Only the sandboxed
    /// mode states the read-only `use skill` on the mutation `useSkill`: in
    /// the open mode the operation is not read-only, and the statement would
    /// be a problem.
    @Test(arguments: [ToolMode.open, .sandboxed])
    func eachOperationHasItsField(mode: ToolMode) throws {
        let fixture = try Fixture(mode: mode)
        defer { fixture.remove() }
        let exceptions = Self.operationsWithNoField + (mode == .sandboxed ? [Self.readOnlyUseSkill] : [])

        let problems = GraphQLCatalogConformance.operationFieldProblems(
            tool: fixture.tool, endpoint: fixture.graph, exceptions: exceptions)

        #expect(problems == [])
    }
}
