import Foundation
import FoundationModelsExtras
import FoundationModelsSkills
import Testing
import ULID

/// Tests of the gate of a direct call of the `skills` endpoint: a host that
/// calls `execute` outside the composed endpoint.
///
/// A resolver does not see the viewer, thus the gate of Extras
/// (`GraphQLGate.check(..., refusesUnknownCaller: true)`) makes the refusal.
/// `SkillsGraph.execute` runs that gate, so a mutation of a call with no
/// viewer and no `ToolContext` gets `UNKNOWN_CALLER`, and its resolver does
/// no work.
@Suite("The gate of a direct call of the skills endpoint")
struct DirectEndpointGateTests {
    /// The origin of a direct call.
    enum Origin: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// A person: the call has a viewer.
        case person

        /// The model of a root session: the call runs in a `ToolContext`.
        case rootModel

        /// A child agent run: the call runs in the `ToolContext` of the
        /// session of the run.
        case childRun

        /// No viewer and no `ToolContext`.
        case unknown

        var testDescription: String {
            rawValue
        }
    }

    /// The id of the skill of the fixture.
    private static let skillID = "greeter"

    /// The path of the skill document, relative to the layer root.
    private static let documentPath = "\(skillID)/SKILL.md"

    /// Runs `document` from `origin` on the direct door of `graph`.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - origin: The origin of the call.
    ///   - graph: The endpoint.
    /// - Returns: The parsed response.
    /// - Throws: The fault of the endpoint.
    private static func run(
        _ document: String, from origin: Origin, on graph: SkillsGraph
    ) async throws -> GraphQLTestSupport.Reply {
        let text: String =
            switch origin {
            case .person:
                try await graph.execute(
                    query: document, variables: [:], operationName: nil, viewer: GraphQLViewer(clientId: "phone"))
            case .rootModel, .childRun:
                try await GraphQLTestSupport.asModel {
                    try await graph.execute(query: document, variables: [:], operationName: nil, viewer: nil)
                }
            case .unknown:
                try await graph.execute(query: document, variables: [:], operationName: nil, viewer: nil)
            }
        return try GraphQLTestSupport.Reply(json: text)
    }

    @Test(
        "a direct mutation of an unknown caller gets UNKNOWN_CALLER and trashes nothing; each other origin trashes",
        arguments: Origin.allCases)
    func unknownCallerIsRefusedOnTheDirectPath(origin: Origin) async throws {
        let directories = try LayerFixtureSupport.makeLayerDirectories(count: 1)
        defer { LayerFixtureSupport.removeDirectories(directories) }
        let root = directories[0]
        _ = try LayerFixtureSupport.writeTextFile(
            "---\nname: \(Self.skillID)\ndescription: Greets a person.\n---\nSay hello.\n",
            at: Self.documentPath, in: root)
        let registry = SkillsRegistry(
            layers: [DotfolderStack.Layer(source: .user, root: root)], mode: .open, watch: .none)
        let graph = try SkillsGraph(registry: registry)

        let reply = try await Self.run(
            #"mutation { trashSkill(input: { id: "\#(Self.skillID)" }) { id } }"#, from: origin, on: graph)
        let isTrashed = !FileManager.default.fileExists(atPath: root.appendingPathComponent(Self.documentPath).path)

        let isRefused = reply.codes == [GraphQLFieldDenial.unknownCallerCode]
        #expect(isRefused == (origin == .unknown), "\(reply.codes)")
        #expect(isTrashed == (origin != .unknown), "\(reply.codes)")
    }

    /// One document that the gate denies, and the code of the denial.
    struct DeniedDocument: Sendable, CustomTestStringConvertible {
        /// The document.
        let document: String

        /// The origin of the call.
        let origin: Origin

        /// The code that the response must give.
        let code: String

        var testDescription: String {
            "\(code) from \(origin.rawValue)"
        }
    }

    /// The documents that the gate denies at the direct door. Each one names
    /// the trash of the skill of the fixture, the one change that a resolver
    /// of the document could make.
    static let deniedDocuments: [DeniedDocument] = [
        DeniedDocument(
            document: #"mutation { trashSkill(input: { id: "\#(skillID)" }) { id } }"#, origin: .unknown,
            code: GraphQLFieldDenial.unknownCallerCode),
        DeniedDocument(
            document: #"mutation { trashSkill(input: { name: "\#(skillID)" }) { id } }"#, origin: .rootModel,
            code: GraphQLTestSupport.validationFailedCode),
        DeniedDocument(
            document: #"mutation { trashSkill(input: { id: "\#(skillID)" }) { id }"#, origin: .rootModel,
            code: "GRAPHQL_PARSE_FAILED"),
    ]

    /// A denial of the gate is final at the direct door: the response is the
    /// denial, and no resolver runs, thus the skill is not trashed.
    @Test(arguments: deniedDocuments)
    func aDeniedDocumentReachesNoResolver(denied: DeniedDocument) async throws {
        let directories = try LayerFixtureSupport.makeLayerDirectories(count: 1)
        defer { LayerFixtureSupport.removeDirectories(directories) }
        let root = directories[0]
        _ = try LayerFixtureSupport.writeTextFile(
            "---\nname: \(Self.skillID)\ndescription: Greets a person.\n---\nSay hello.\n",
            at: Self.documentPath, in: root)
        let registry = SkillsRegistry(
            layers: [DotfolderStack.Layer(source: .user, root: root)], mode: .open, watch: .none)
        let graph = try SkillsGraph(registry: registry)

        let reply = try await Self.run(denied.document, from: denied.origin, on: graph)

        #expect(reply.codes == [denied.code])
        #expect(reply.data?["trashSkill"] == nil)
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(Self.documentPath).path))
    }
}
