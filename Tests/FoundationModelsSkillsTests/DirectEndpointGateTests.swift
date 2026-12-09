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
/// no work. A mutation that adds, changes or removes a skill is person only:
/// the call of a model and of a child run gets `PERSON_ONLY`.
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

        /// The code that a mutation that removes a skill (`trashSkill`) gets
        /// from the gate at the direct door, or `nil` when it passes. Only a
        /// person can remove a skill: a model and a child run get
        /// `PERSON_ONLY`, and a call of an unknown origin gets
        /// `UNKNOWN_CALLER`.
        var trashCode: String? {
            switch self {
            case .person: nil
            case .rootModel, .childRun: GraphQLFieldDenial.personOnlyCode
            case .unknown: GraphQLFieldDenial.unknownCallerCode
            }
        }

        var testDescription: String {
            rawValue
        }
    }

    /// The id of the skill of the fixture.
    private static let skillID = "greeter"

    /// The path of the skill document, relative to the layer root.
    private static let documentPath = "\(skillID)/SKILL.md"

    /// Writes the skill of the fixture into `root`, and makes the endpoint
    /// over one user layer at `root`.
    ///
    /// - Parameter root: The layer root. The caller removes it.
    /// - Returns: The endpoint.
    /// - Throws: Whatever the file write or the endpoint throws.
    private static func makeGraph(over root: URL) throws -> SkillsGraph {
        _ = try LayerFixtureSupport.writeTextFile(
            "---\nname: \(skillID)\ndescription: Greets a person.\n---\nSay hello.\n",
            at: documentPath, in: root)
        let registry = SkillsRegistry(
            layers: [DotfolderStack.Layer(source: .user, root: root)], mode: .open, watch: .none)
        return try SkillsGraph(registry: registry)
    }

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
                    query: document, variables: [:], operationName: nil, viewer: GraphQLTestSupport.person)
            case .rootModel:
                try await GraphQLTestSupport.asModel {
                    try await graph.execute(query: document, variables: [:], operationName: nil, viewer: nil)
                }
            case .childRun:
                try await GraphQLTestSupport.asChildRun {
                    try await graph.execute(query: document, variables: [:], operationName: nil, viewer: nil)
                }
            case .unknown:
                try await graph.execute(query: document, variables: [:], operationName: nil, viewer: nil)
            }
        return try GraphQLTestSupport.Reply(json: text)
    }

    @Test(
        "a direct trashSkill trashes for a person only: a model and a child run get PERSON_ONLY, an unknown caller gets UNKNOWN_CALLER",
        arguments: Origin.allCases)
    func trashSkillIsDecidedByTheOriginOnTheDirectPath(origin: Origin) async throws {
        let root = try LayerFixtureSupport.makeLayerDirectories(count: 1)[0]
        defer { LayerFixtureSupport.removeDirectories([root]) }
        let graph = try Self.makeGraph(over: root)

        let reply = try await Self.run(
            #"mutation { trashSkill(input: { id: "\#(Self.skillID)" }) { id } }"#, from: origin, on: graph)
        let isTrashed = !FileManager.default.fileExists(atPath: root.appendingPathComponent(Self.documentPath).path)

        #expect(reply.codes == origin.trashCode.map { [$0] } ?? [], "\(reply.codes)")
        #expect(isTrashed == (origin == .person), "\(reply.codes)")
    }

    /// `useSkill` is open to a model and to a child run: the call of each of
    /// them passes the gate and gives the skill.
    @Test(arguments: [Origin.rootModel, Origin.childRun])
    func useSkillPassesForAModelAndAChildRun(origin: Origin) async throws {
        let root = try LayerFixtureSupport.makeLayerDirectories(count: 1)[0]
        defer { LayerFixtureSupport.removeDirectories([root]) }
        let graph = try Self.makeGraph(over: root)

        let reply = try await Self.run(
            #"mutation { useSkill(input: { id: "\#(Self.skillID)" }) }"#, from: origin, on: graph)

        #expect(reply.codes.isEmpty, "\(reply.codes)")
        #expect(reply.data?["useSkill"] as? String != nil, "\(reply.data ?? [:])")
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
        let root = try LayerFixtureSupport.makeLayerDirectories(count: 1)[0]
        defer { LayerFixtureSupport.removeDirectories([root]) }
        let graph = try Self.makeGraph(over: root)

        let reply = try await Self.run(denied.document, from: denied.origin, on: graph)

        #expect(reply.codes == [denied.code])
        #expect(reply.data?["trashSkill"] == nil)
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(Self.documentPath).path))
    }
}
