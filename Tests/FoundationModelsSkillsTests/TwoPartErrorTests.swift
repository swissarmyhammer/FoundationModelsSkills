import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The two-part error (Extras `docs/SHARED-SURFACES.md`, "The two-part
/// error"): each coded error of the package has a message for a PERSON and a
/// correction for a MODEL. The endpoint gives the code, the message and
/// `extensions.correction`. The tool gives `CodedError.toolAnswer` of the same
/// value for a call of a tool operation. Thus the two give the same three
/// texts.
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

    /// One refused call, on the endpoint, and on the tool when the operation
    /// is in the tool.
    struct Row: CustomTestStringConvertible, Sendable {
        /// A short name of the row.
        let name: String

        /// Whether the registry has a user layer, thus a facts file.
        var hasUserLayer = true

        /// The documents of the endpoint that run before the refused call.
        var preparation: [String] = []

        /// The text fields of the refused call of the tool, or `nil` when the
        /// operation is in the GraphQL group only.
        var toolFields: [String: String]?

        /// The document of the refused call of the endpoint.
        let document: String

        /// The code that the call gives.
        let code: String

        /// Whether the correction of the call names a next step of an
        /// operation in the GraphQL group only.
        var namesGraphQLOnlyStep = false

        /// The name of the row in the test report.
        var testDescription: String { name }
    }

    /// Each row: the code of the catalog contract that the error has.
    static let rows: [Row] = [
        Row(
            name: "add of an existing skill",
            document: "mutation { addSkill(input: { id: \"\(userSkillID)\", description: \"New.\" }) { id } }",
            code: "SKILL_EXISTS", namesGraphQLOnlyStep: true),
        Row(
            name: "add with a bad name",
            document: "mutation { addSkill(input: { id: \"\(badSkillID)\", description: \"New.\" }) { id } }",
            code: "INVALID_SKILL"),
        Row(
            name: "edit of a missing skill",
            document: "mutation { updateSkill(input: { id: \"\(missingSkillID)\", body: \"New.\" }) { id } }",
            code: "NOT_FOUND", namesGraphQLOnlyStep: true),
        Row(
            name: "edit of a read-only skill",
            document: "mutation { updateSkill(input: { id: \"\(readOnlySkillID)\", body: \"New.\" }) { id } }",
            code: "SKILL_READ_ONLY", namesGraphQLOnlyStep: true),
        Row(
            name: "trash of a read-only skill",
            document: "mutation { trashSkill(input: { id: \"\(readOnlySkillID)\" }) { id } }",
            code: "SKILL_READ_ONLY"),
        Row(
            name: "restore of a skill that is not in the Trash",
            document: "mutation { restoreSkill(input: { id: \"\(userSkillID)\" }) { id } }",
            code: "NOT_FOUND"),
        Row(
            name: "restore into a layer that holds the skill",
            preparation: [
                "mutation { trashSkill(input: { id: \"\(userSkillID)\" }) { id } }",
                "mutation { addSkill(input: { id: \"\(userSkillID)\", description: \"Again.\" }) { id } }",
            ],
            document: "mutation { restoreSkill(input: { id: \"\(userSkillID)\" }) { id } }",
            code: "SKILL_EXISTS"),
        Row(
            name: "empty trash of ids that are not in the Trash",
            document: "mutation { emptyTrash(input: { ids: [\"\(missingSkillID)\"] }) { count } }",
            code: "NOT_FOUND"),
        Row(
            name: "empty trash of an empty list of ids",
            document: "mutation { emptyTrash(input: { ids: [] }) { count } }",
            code: "INVALID_SKILL"),
        Row(
            name: "disable of a read-only skill with no facts file",
            hasUserLayer: false,
            document: "mutation { updateSkill(input: { id: \"\(readOnlySkillID)\", enabled: false }) { id } }",
            code: "SKILLS_UNAVAILABLE", namesGraphQLOnlyStep: true),
        Row(
            name: "disable of a skill that a line edit cannot change",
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

    /// A correction that names a next step of an operation in the GraphQL
    /// group only names the path that a model can take: the group `skills`,
    /// through the `graphql` tool. A model cannot call such an operation
    /// through the tool. Each row states whether its correction names such a
    /// step, and one row or more names one, thus the check of the path runs.
    @Test(arguments: rows)
    func aCorrectionNamesTheGroupForAGraphQLOnlyStep(row: Row) async throws {
        let fixture = try Fixture(hasUserLayer: row.hasUserLayer)
        defer { fixture.remove() }
        let graphQLOnly = fixture.tool.operationDescriptors.filter { !$0.exposure.includesTool }
        let names = graphQLOnly.map { "`\($0.modelName(inTool: fixture.tool.name).op)`" } + graphQLOnly.map(\.opString)

        let correction = try #require(try await fixture.endpointError(of: row).correction)
        let namesGraphQLOnlyStep = names.contains(where: correction.contains)

        #expect(namesGraphQLOnlyStep == row.namesGraphQLOnlyStep, "\(correction)")
        #expect(!namesGraphQLOnlyStep || correction.contains(Self.groupPath), "\(correction)")
        #expect(Self.rows.contains { $0.namesGraphQLOnlyStep }, "no row names a GraphQL-only step")
    }

    /// The words of a correction that name the path of a GraphQL-only step.
    private static let groupPath = "in the group `skills`, through the `graphql` tool"

    // MARK: - The tool

    /// The tool answers the same call of a tool operation with `toolAnswer`:
    /// the same code, the same message and the same correction as the
    /// endpoint. The other operations are in the GraphQL group only.
    @Test(arguments: rows.filter { $0.toolFields != nil })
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
                layers: zip(sources, directories).map { DotfolderStack.Layer(source: $0, root: $1) }, mode: .open, watch: .none)
            tool = try SkillsTool.make(context: ResourceTestSupport.makeContext(registry: registry))
            graph = try #require(tool.graphQLEndpoints.first as? SkillsGraph)
        }

        /// Runs the preparation and the refused call of `row` on the
        /// endpoint, as a person, and reads its one error. A write of a
        /// skill is person only, and the row is about the error of the work,
        /// not about the refusal of a model (`PERSON_ONLY`).
        ///
        /// - Parameter row: The row.
        /// - Returns: The texts of the error.
        /// - Throws: A failure of `#require` when the response has no error.
        func endpointError(of row: Row) async throws -> ToolAnswer.Coded {
            try await prepare(row)
            let response = try await GraphQLTestSupport.response(
                to: row.document, of: graph, viewer: GraphQLTestSupport.person)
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
            let fields = try #require(row.toolFields, "the row has no tool call")
            let answer = try await tool.call(arguments: ToolArguments.generatedContent(fields))
            return try #require(ToolAnswer.coded(answer), "not a tool answer: \(answer)")
        }

        /// Runs the documents of the endpoint that come before the refused
        /// call.
        ///
        /// - Parameter row: The row.
        /// - Throws: Whatever a call of the endpoint throws.
        private func prepare(_ row: Row) async throws {
            for document in row.preparation {
                let response = try await GraphQLTestSupport.response(
                    to: document, of: graph, viewer: GraphQLTestSupport.person)
                #expect(try GraphQLTestSupport.codes(of: response).isEmpty)
            }
        }

        /// Removes the layer roots.
        func remove() {
            LayerFixtureSupport.removeDirectories(directories)
        }
    }
}
