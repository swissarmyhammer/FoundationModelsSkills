import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The two-part error (Extras `docs/SHARED-SURFACES.md`, "The two-part
/// error"): each coded error of the package has a message for a PERSON and a
/// correction for a MODEL. The endpoint gives the code, the message and
/// `extensions.correction`. The tool gives `CodedError.toolAnswer` of the same
/// value. Thus the two give the same three texts.
///
/// Each row is one refused call. The fixture has a read-only defaults layer
/// with ``readOnlySkillID``, a user layer with ``userSkillID`` and
/// ``flowSkillID``, and an empty project layer. The rows of a missing facts
/// file use a registry with no user layer.
struct TwoPartErrorTests {
    // MARK: - Constants

    /// The skill that only the read-only defaults layer holds.
    fileprivate static let readOnlySkillID = "base"

    /// The skill of the user layer.
    fileprivate static let userSkillID = "mine"

    /// The skill of the user layer whose frontmatter is one flow mapping: a
    /// line edit cannot change it.
    fileprivate static let flowSkillID = "flow"

    /// An id that no layer holds.
    fileprivate static let missingSkillID = "nosuchskill"

    /// An id that is not one folder name.
    fileprivate static let badSkillID = "a/b"

    /// The text of a skill file whose frontmatter is one flow mapping.
    fileprivate static let flowSkillText = "---\n{name: flow, description: In one line.}\n---\nDo the work.\n"

    /// The names that a message for a person must not hold: the fields of the
    /// endpoint. The ops of the tool are read from the tool itself.
    private static let endpointFieldNames = [
        "addSkill", "updateSkill", "trashSkill", "restoreSkill", "emptyTrash", "useSkill", "runScript",
    ]

    // MARK: - The rows

    /// One refused call, on the tool and on the endpoint.
    struct Row: CustomTestStringConvertible, Sendable {
        /// A short name of the row.
        let name: String

        /// Whether the registry has a user layer, thus a facts file.
        var hasUserLayer = true

        /// The calls of the tool that run before the refused call.
        var toolPreparation: [[String: String]] = []

        /// The text fields of the refused call of the tool.
        let toolFields: [String: String]

        /// The `ids` of the refused call of the tool, or `nil` for none.
        var toolIDs: [String]?

        /// The document of the refused call of the endpoint.
        let document: String

        /// The code that the two give.
        let code: String

        /// The name of the row in the test report.
        var testDescription: String { name }

        /// The arguments of the refused call of the tool.
        var toolArguments: GeneratedContent {
            let fields = toolFields.map { ($0.key, $0.value as any ConvertibleToGeneratedContent) }
            let ids = toolIDs.map { [("ids", $0 as any ConvertibleToGeneratedContent)] } ?? []
            return GeneratedContent(properties: fields + ids, uniquingKeysWith: { _, new in new })
        }
    }

    /// Each row: the code of the catalog contract that the error has.
    static let rows: [Row] = [
        Row(
            name: "add of an existing skill",
            toolFields: ["op": "add skill", "id": userSkillID, "description": "New."],
            document: "mutation { addSkill(input: { id: \"\(userSkillID)\", description: \"New.\" }) { id } }",
            code: "SKILL_EXISTS"),
        Row(
            name: "add with a bad name",
            toolFields: ["op": "add skill", "id": badSkillID, "description": "New."],
            document: "mutation { addSkill(input: { id: \"\(badSkillID)\", description: \"New.\" }) { id } }",
            code: "INVALID_SKILL"),
        Row(
            name: "edit of a missing skill",
            toolFields: ["op": "edit skill", "id": missingSkillID, "body": "New."],
            document: "mutation { updateSkill(input: { id: \"\(missingSkillID)\", body: \"New.\" }) { id } }",
            code: "NOT_FOUND"),
        Row(
            name: "edit of a read-only skill",
            toolFields: ["op": "edit skill", "id": readOnlySkillID, "body": "New."],
            document: "mutation { updateSkill(input: { id: \"\(readOnlySkillID)\", body: \"New.\" }) { id } }",
            code: "SKILL_READ_ONLY"),
        Row(
            name: "trash of a read-only skill",
            toolFields: ["op": "trash skill", "id": readOnlySkillID],
            document: "mutation { trashSkill(input: { id: \"\(readOnlySkillID)\" }) { id } }",
            code: "SKILL_READ_ONLY"),
        Row(
            name: "restore of a skill that is not in the Trash",
            toolFields: ["op": "restore skill", "id": userSkillID],
            document: "mutation { restoreSkill(input: { id: \"\(userSkillID)\" }) { id } }",
            code: "NOT_FOUND"),
        Row(
            name: "restore into a layer that holds the skill",
            toolPreparation: [
                ["op": "trash skill", "id": userSkillID],
                ["op": "add skill", "id": userSkillID, "description": "Again."],
            ],
            toolFields: ["op": "restore skill", "id": userSkillID],
            document: "mutation { restoreSkill(input: { id: \"\(userSkillID)\" }) { id } }",
            code: "SKILL_EXISTS"),
        Row(
            name: "empty trash of ids that are not in the Trash",
            toolFields: ["op": "empty trash"], toolIDs: [missingSkillID],
            document: "mutation { emptyTrash(input: { ids: [\"\(missingSkillID)\"] }) { count } }",
            code: "NOT_FOUND"),
        Row(
            name: "empty trash of an empty list of ids",
            toolFields: ["op": "empty trash"], toolIDs: [],
            document: "mutation { emptyTrash(input: { ids: [] }) { count } }",
            code: "INVALID_SKILL"),
        Row(
            name: "disable of a read-only skill with no facts file",
            hasUserLayer: false,
            toolFields: ["op": "disable skill", "id": readOnlySkillID],
            document: "mutation { updateSkill(input: { id: \"\(readOnlySkillID)\", enabled: false }) { id } }",
            code: "SKILLS_UNAVAILABLE"),
        Row(
            name: "disable of a skill that a line edit cannot change",
            toolFields: ["op": "disable skill", "id": flowSkillID],
            document: "mutation { updateSkill(input: { id: \"\(flowSkillID)\", enabled: false }) { id } }",
            code: "UNEDITABLE_FILE"),
        Row(
            name: "use of an unusable id",
            toolFields: ["op": "use skill", "id": missingSkillID],
            document: "mutation { useSkill(input: { id: \"\(missingSkillID)\" }) }",
            code: "NOT_FOUND"),
    ]

    // MARK: - The endpoint

    /// The endpoint gives the code of the row, a message for a person with
    /// no code mark and no name of an operation or a field, and a correction
    /// for a model in `extensions.correction`.
    @Test(arguments: rows)
    func theEndpointGivesTheCodeTheMessageAndTheCorrection(row: Row) async throws {
        let fixture = try Fixture(hasUserLayer: row.hasUserLayer)
        defer { fixture.remove() }

        let error = try await fixture.endpointError(of: row)
        let forbidden = fixture.tool.operations.map(\.opString) + Self.endpointFieldNames + ["`"]

        #expect(error.code == row.code)
        #expect(!error.message.isEmpty && !forbidden.contains { error.message.contains($0) }, "\(error.message)")
        #expect(error.correction?.isEmpty == false)
    }

    // MARK: - The tool

    /// The tool answers the same call with `toolAnswer`: the same code, the
    /// same message and the same correction as the endpoint.
    @Test(arguments: rows)
    func theToolGivesTheSameCodeMessageAndCorrectionAsTheEndpoint(row: Row) async throws {
        let endpointFixture = try Fixture(hasUserLayer: row.hasUserLayer)
        defer { endpointFixture.remove() }
        let toolFixture = try Fixture(hasUserLayer: row.hasUserLayer)
        defer { toolFixture.remove() }

        let endpointError = try await endpointFixture.endpointError(of: row)
        let toolError = try await toolFixture.toolError(of: row)

        #expect(toolError == endpointError)
    }

    // MARK: - Fixture

    /// The layers, the registry, the tool and its endpoint of one row.
    private struct Fixture {
        /// The root of each layer.
        let directories: [URL]

        /// The tool over the registry.
        let tool: SkillsCatalogTool

        /// The endpoint of the tool.
        let graph: SkillsGraph

        /// Writes the fixture skills and builds the tool and the endpoint.
        ///
        /// - Parameter hasUserLayer: Whether the registry has a user layer.
        /// - Throws: Whatever a folder, a file write, the tool or the
        ///   endpoint throws.
        init(hasUserLayer: Bool) throws {
            let sources: [DotfolderStack.Source] = hasUserLayer ? [.defaults, .user, .project] : [.defaults, .project]
            directories = try LayerFixtureSupport.makeLayerDirectories(count: sources.count)
            try ResourceTestSupport.writeMinimalSkillFile(id: TwoPartErrorTests.readOnlySkillID, in: directories[0])
            if hasUserLayer {
                try ResourceTestSupport.writeMinimalSkillFile(id: TwoPartErrorTests.userSkillID, in: directories[1])
                try LayerFixtureSupport.writeTextFile(
                    TwoPartErrorTests.flowSkillText, at: "\(TwoPartErrorTests.flowSkillID)/SKILL.md",
                    in: directories[1])
            }
            let registry = SkillsRegistry(
                layers: zip(sources, directories).map { DotfolderStack.Layer(source: $0, root: $1) }, mode: .open)
            tool = try SkillsTool.make(context: ResourceTestSupport.makeContext(registry: registry))
            graph = try #require(tool.graphQLEndpoints.first as? SkillsGraph)
        }

        /// Runs the preparation and the refused call of `row` on the
        /// endpoint, and reads its one error.
        ///
        /// The preparation runs through the tool: the tool and the endpoint
        /// share the registry.
        ///
        /// - Parameter row: The row.
        /// - Returns: The texts of the error.
        /// - Throws: A failure of `#require` when the response has no error.
        func endpointError(of row: Row) async throws -> ToolAnswer.Coded {
            try await prepare(row)
            let response = try await graph.execute(query: row.document, variables: [:], operationName: nil, viewer: nil)
            let errors = try #require(try GraphQLTestSupport.object(response)["errors"] as? [[String: Any]])
            let error = try #require(errors.first, "no error: \(response)")
            return ToolAnswer.Coded(message: error, fields: error["extensions"] as? [String: Any] ?? [:])
        }

        /// Runs the preparation and the refused call of `row` on the tool,
        /// and reads its answer as a tool answer of a coded error.
        ///
        /// - Parameter row: The row.
        /// - Returns: The texts of the answer.
        /// - Throws: A failure of `#require` when the answer is not the tool
        ///   answer of a coded error.
        func toolError(of row: Row) async throws -> ToolAnswer.Coded {
            try await prepare(row)
            let answer = try await tool.call(arguments: row.toolArguments)
            return try #require(ToolAnswer.coded(answer), "not a tool answer: \(answer)")
        }

        /// Runs the calls of the tool that come before the refused call.
        ///
        /// - Parameter row: The row.
        /// - Throws: Whatever a call of the tool throws.
        private func prepare(_ row: Row) async throws {
            for fields in row.toolPreparation {
                _ = try await tool.call(arguments: ToolArguments.generatedContent(fields))
            }
        }

        /// Removes the layer roots.
        func remove() {
            LayerFixtureSupport.removeDirectories(directories)
        }
    }
}
