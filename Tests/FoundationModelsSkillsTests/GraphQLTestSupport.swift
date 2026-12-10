import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsSkills
import Testing
import ULID

/// Shared reads and writes of the `skills` GraphQL endpoint for the test
/// suites.
///
/// `SkillsGraphChangesTests` and `SkillsCatalogToolEndpointTests` both read
/// the root `cursor` and the events of the `changes` subscription. The write
/// suites run the documents of `addSkill` and `updateSkill`. They call these
/// helpers, thus each read, each run and each document builder has one copy.
enum GraphQLTestSupport {
    /// The code of an error of validation, for example of a wrong name.
    static let validationFailedCode = GraphQLToolkitError.unknownName(correction: "").code

    /// The person that makes each write of the tests that are about the write
    /// itself: a client with a viewer.
    ///
    /// A person and a model can each write a skill. A test of a write runs it
    /// with this viewer, so that the test is about the write and not about
    /// the origin of the call. A test of a call of a model uses
    /// ``asModel(_:)``, and no viewer; `DirectEndpointGateTests` tests each
    /// origin.
    static let person = GraphQLViewer(clientId: "phone")

    /// The settle period of the host of the tests, in seconds: the time that
    /// a background call waits for its own run before it answers with a
    /// pending envelope. Extras has no default (the safety audit of the
    /// coordinator, 2026-12-09). The source of the number: the tests of this
    /// package ran with 6 seconds, the value of
    /// `GraphQLTestSupport.hostSettleGrace` in Extras before the audit
    /// (deb1c52, ToolMount.swift:30). Thus the tests keep their behavior.
    static let hostSettleGrace: TimeInterval = 6

    /// Makes the context of one tool call of the model of a root session.
    ///
    /// The gate of the direct door of the endpoint refuses a mutation of a
    /// call with no viewer and no `ToolContext` (`UNKNOWN_CALLER`). A run of
    /// the agent in a test thus runs in this context.
    ///
    /// - Returns: The context.
    static func modelCall() -> ToolContext {
        ToolContext(
            sessionID: ULID(), runPlane: RunPlane(userPresence: .interactive), sink: BudgetedCall.SilentSink(),
            tool: "graphql", op: "query", completionToken: RunPlane.makeCompletionToken(), isCancelled: { false }, inlineSettleGrace: GraphQLTestSupport.hostSettleGrace, correctiveRetryCap: nil, personNoticeSink: DroppingPersonNoticeSink())
    }

    /// Runs `operation` as a tool call of the model of a root session.
    ///
    /// - Parameter operation: The work of the call.
    /// - Returns: The result of `operation`.
    /// - Throws: The error of `operation`.
    static func asModel<Output>(
        _ operation: nonisolated(nonsending) () async throws -> Output
    ) async throws -> Output {
        try await ToolContext.$current.withValue(modelCall(), operation: operation)
    }

    /// Runs `operation` as a tool call of a child run: the call runs in the
    /// context of a session that has a parent session, the way the call of a
    /// subagent does.
    ///
    /// The call is real: a probe tool is mounted on the site of the child
    /// session (`MountSite/childSite(sessionID:runPlane:sink:modelTextBudget:toolOutputFolder:)`),
    /// and the work of `operation` runs in the call of that tool. The test
    /// fails by name when the call has no parent session.
    ///
    /// - Parameter operation: The work of the call.
    /// - Returns: The result of `operation`.
    /// - Throws: The error of `operation`, or a failure of `#require` when
    ///   the call is not a call of a child run.
    static func asChildRun<Output: Sendable>(
        _ operation: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        let outcomes = Recorder<Result<Output, any Error>>()
        let parentSessionIDs = Recorder<ULID?>()
        let probe = ContextProbeTool {
            parentSessionIDs.record(ToolContext.current?.parentSessionID)
            do {
                outcomes.record(.success(try await operation()))
            } catch {
                outcomes.record(.failure(error))
            }
        }
        let root = MountSite(
            sessionID: ULID(), runPlane: RunPlane(userPresence: .interactive), sink: BudgetedCall.SilentSink(), inlineSettleGrace: GraphQLTestSupport.hostSettleGrace, correctiveRetryCap: nil, personNoticeSink: DroppingPersonNoticeSink())
        let child = root.childSite(
            sessionID: ULID(), runPlane: RunPlane(userPresence: .interactive), sink: BudgetedCall.SilentSink())
        let mounted = try #require(
            ToolMounting.makeWrapped(tool: probe, site: child, configuration: .synchronous)
                as? any Tool<GeneratedContent, String>)

        _ = try await mounted.call(arguments: ToolArguments.generatedContent([:]))

        try #require(parentSessionIDs.recorded.compactMap { $0 }.count == 1, "the call has no parent session")
        return try #require(outcomes.recorded.first, "the work of the call did not run").get()
    }

    /// A tool whose call runs one piece of work: the way to get a real
    /// `ToolContext` of a mounted session.
    private struct ContextProbeTool: Tool {
        let name = "probe"
        let description = "Runs its work in the context of its call."

        /// The work of the call.
        let work: @Sendable () async -> Void

        /// Makes the tool.
        ///
        /// - Parameter work: The work of each call.
        init(work: @escaping @Sendable () async -> Void) {
            self.work = work
        }

        /// Runs the work.
        ///
        /// - Parameter arguments: The arguments, which the work does not read.
        /// - Returns: An empty text.
        func call(arguments: GeneratedContent) async -> String {
            await work()
            return ""
        }
    }

    /// The selection set of a mutation that reads only the id of the skill.
    static let idSelection = "{ id }"

    /// One parsed GraphQL response.
    struct Reply {
        /// The `data` object, or `nil` when the response has none.
        let data: [String: Any]?

        /// The `extensions.code` of each error.
        let codes: [String]

        /// The `extensions.correction` of each error that has one: the text
        /// for a model.
        let corrections: [String]

        /// Reads a response.
        ///
        /// - Parameter json: The JSON text of the response.
        /// - Throws: An error when the text is not a JSON object.
        init(json: String) throws {
            data = try GraphQLTestSupport.object(json)["data"] as? [String: Any]
            codes = try GraphQLTestSupport.codes(of: json)
            corrections = try GraphQLTestSupport.extensions(of: json).compactMap { $0["correction"] as? String }
        }

        /// Gives the `items` of the page at `key` of `data`.
        ///
        /// - Parameter key: The field of the page, for example `skills`.
        /// - Returns: The objects of the items.
        /// - Throws: A failure of `#require` when `data` has no page there.
        func items(at key: String) throws -> [[String: Any]] {
            let page = try #require(data?[key] as? [String: Any], "no page at \(key): \(codes)")
            return try #require(page["items"] as? [[String: Any]])
        }
    }

    /// Runs one document on `endpoint`.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - endpoint: The `skills` endpoint.
    ///   - viewer: The client that makes the call, or `nil` for the agent.
    /// - Returns: The parsed response.
    /// - Throws: An error of the endpoint, or of the parse.
    static func reply(to query: String, of endpoint: SkillsGraph, viewer: GraphQLViewer?) async throws -> Reply {
        try Reply(json: await response(to: query, of: endpoint, viewer: viewer))
    }

    /// Runs one document on `endpoint`, and gives the JSON text of the
    /// response. This is the one raw path: each other run of a document
    /// reads this text.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - endpoint: The `skills` endpoint.
    ///   - viewer: The client that makes the call. The default is `nil`: the
    ///     agent, which has no viewer, and runs in a tool call
    ///     (``asModel(_:)``).
    /// - Returns: The JSON text of the response.
    /// - Throws: An error of the endpoint.
    static func response(to query: String, of endpoint: SkillsGraph, viewer: GraphQLViewer? = nil) async throws
        -> String
    {
        guard let viewer else {
            return try await asModel {
                try await endpoint.execute(query: query, variables: [:], operationName: nil, viewer: nil)
            }
        }
        return try await endpoint.execute(query: query, variables: [:], operationName: nil, viewer: viewer)
    }

    /// Runs `updateSkill` of one skill on `endpoint`, as ``person``: the
    /// mutation is person only.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - fields: The other fields of the input, in GraphQL.
    ///   - selection: The selection set of the result. The default is
    ///     ``idSelection``.
    ///   - endpoint: The `skills` endpoint.
    /// - Returns: The parsed response.
    /// - Throws: An error of the endpoint, or of the parse.
    static func updateSkill(
        id: String, fields: String, selection: String = idSelection, of endpoint: SkillsGraph
    ) async throws -> Reply {
        try await reply(
            to: updateSkillDocument(id: id, fields: fields, selection: selection), of: endpoint, viewer: person)
    }

    /// The document of one `updateSkill` mutation.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - fields: The other fields of the input, in GraphQL, or an empty
    ///     text for no other field.
    ///   - selection: The selection set of the result. The default is
    ///     ``idSelection``.
    /// - Returns: The document.
    static func updateSkillDocument(id: String, fields: String, selection: String = idSelection) -> String {
        mutationDocument("updateSkill", id: id, fields: fields, selection: selection)
    }

    /// The document of one `addSkill` mutation.
    ///
    /// - Parameters:
    ///   - id: The id of the new skill.
    ///   - fields: The other fields of the input, in GraphQL, or an empty
    ///     text for no other field.
    ///   - selection: The selection set of the result. The default is
    ///     ``idSelection``.
    /// - Returns: The document.
    static func addSkillDocument(id: String, fields: String, selection: String = idSelection) -> String {
        mutationDocument("addSkill", id: id, fields: fields, selection: selection)
    }

    /// The document of one `addSkill` mutation with the full text of the
    /// `SKILL.md` in `content`.
    ///
    /// - Parameters:
    ///   - id: The id of the new skill.
    ///   - content: The full text of the `SKILL.md`.
    ///   - layer: The GraphQL name of the layer, or `nil` for no layer.
    /// - Returns: The document.
    /// - Throws: An error of the encoder of the text.
    static func addSkillDocument(id: String, content: String, layer: String? = nil) throws -> String {
        addSkillDocument(id: id, fields: "content: \(try literal(content))\(layerField(layer))")
    }

    /// The text of the `layer` field of an input, or nothing.
    ///
    /// - Parameter layer: The GraphQL name of the layer, or `nil`.
    /// - Returns: The field, with its leading comma, or an empty text.
    static func layerField(_ layer: String?) -> String {
        layer.map { ", layer: \($0)" } ?? ""
    }

    /// The document of one mutation of a skill whose input has an `id`.
    ///
    /// - Parameters:
    ///   - field: The name of the mutation field, for example `addSkill`.
    ///   - id: The id of the skill.
    ///   - fields: The other fields of the input, in GraphQL, or an empty
    ///     text for no other field.
    ///   - selection: The selection set of the result.
    /// - Returns: The document.
    private static func mutationDocument(_ field: String, id: String, fields: String, selection: String) -> String {
        let otherFields = fields.isEmpty ? "" : ", \(fields)"
        return "mutation { \(field)(input: { id: \"\(id)\"\(otherFields) }) \(selection) }"
    }

    /// Gives the `skills` endpoint of `tool`.
    ///
    /// - Parameter tool: The `skills` tool.
    /// - Returns: The endpoint.
    /// - Throws: A failure of `#require` when the tool has no `skills`
    ///   endpoint.
    static func endpoint(of tool: SkillsCatalogTool) throws -> SkillsGraph {
        try #require(tool.graphQLEndpoints.first as? SkillsGraph)
    }

    /// Runs one document on the `skills` endpoint of `tool`.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - tool: The `skills` tool.
    ///   - viewer: The client that makes the call. The default is `nil`: the
    ///     agent. A write passes ``person``.
    /// - Returns: The parsed response.
    /// - Throws: An error of the endpoint, or of the parse.
    static func reply(to query: String, of tool: SkillsCatalogTool, viewer: GraphQLViewer? = nil) async throws -> Reply {
        try await reply(to: query, of: endpoint(of: tool), viewer: viewer)
    }

    /// Gives `text` as a GraphQL string literal: in quotation marks, with
    /// each quotation mark, backslash and line break escaped.
    ///
    /// - Parameter text: The text.
    /// - Returns: The literal.
    /// - Throws: An error of the JSON encoder.
    static func literal(_ text: String) throws -> String {
        String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
    }

    /// Reads the JSON text of one GraphQL response as a JSON object.
    ///
    /// - Parameter response: The JSON text of the response.
    /// - Returns: The object.
    /// - Throws: A failure of `#require` when the text is not an object.
    static func object(_ response: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any])
    }

    /// Reads the `data` object of one GraphQL response.
    ///
    /// - Parameter response: The JSON text of the response.
    /// - Returns: The `data` object.
    /// - Throws: A failure of `#require` when the response has no `data`
    ///   object.
    static func data(of response: String) throws -> [String: Any] {
        try #require(try object(response)["data"] as? [String: Any])
    }

    /// Gives the `extensions.code` of each error of one GraphQL response.
    ///
    /// - Parameter response: The JSON text of the response.
    /// - Returns: The codes, in order.
    /// - Throws: A failure of `#require` when the text is not an object.
    static func codes(of response: String) throws -> [String] {
        try extensions(of: response).compactMap { $0["code"] as? String }
    }

    /// Gives the `extensions` object of each error of one GraphQL response.
    ///
    /// - Parameter response: The JSON text of the response.
    /// - Returns: The objects, in order.
    /// - Throws: A failure of `#require` when the text is not an object.
    static func extensions(of response: String) throws -> [[String: Any]] {
        let errors = try object(response)["errors"] as? [[String: Any]] ?? []
        return errors.compactMap { error in error["extensions"] as? [String: Any] }
    }

    /// Starts the `changes` subscription after a cursor, and gives its first
    /// response. This is the one subscription read of the tests.
    ///
    /// - Parameters:
    ///   - cursor: The cursor that the subscription starts after.
    ///   - selection: The fields of the event to select.
    ///   - endpoint: The endpoint that runs the subscription.
    /// - Returns: The JSON text of the first response.
    /// - Throws: An error of the run, or a failure of `#require` when the
    ///   stream ends with no response.
    static func firstChangesResponse(after cursor: String, selection: String, in endpoint: SkillsGraph) async throws
        -> String
    {
        try await firstResponse(of: "subscription { changes(after: \"\(cursor)\") { \(selection) } }", in: endpoint)
    }

    /// Reads the first `changes` event after a cursor, with its `changed` ids.
    ///
    /// - Parameters:
    ///   - cursor: The cursor that the subscription starts after.
    ///   - endpoint: The endpoint that runs the subscription.
    /// - Returns: The event object.
    /// - Throws: An error of the run, or a failure of `#require` when the
    ///   response has no event.
    static func firstChangeEvent(after cursor: String, in endpoint: SkillsGraph) async throws -> [String: Any] {
        try changeEvent(in: try await firstChangesResponse(after: cursor, selection: "changed", in: endpoint))
    }

    /// Reads the `changes` event object of one subscription response.
    ///
    /// - Parameter response: The JSON text of the response.
    /// - Returns: The event object.
    /// - Throws: A failure of `#require` when the response has no event.
    static func changeEvent(in response: String) throws -> [String: Any] {
        try #require(try data(of: response)["changes"] as? [String: Any])
    }

    /// Queries the root `cursor` of `endpoint`.
    ///
    /// - Parameter endpoint: The `skills` endpoint.
    /// - Returns: The cursor of the newest event.
    /// - Throws: An error of the endpoint, or a failure of `#require` when
    ///   the response has no cursor.
    static func cursor(of endpoint: SkillsGraph) async throws -> String {
        let text = try await response(to: "{ cursor }", of: endpoint)
        return try #require(try data(of: text)["cursor"] as? String)
    }

    /// Starts a subscription on `endpoint` with no viewer, and gives its
    /// first response.
    ///
    /// A `changes(after:)` subscription answers when the change log has an
    /// event after the cursor, thus the call waits for that event and not
    /// for a time.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - endpoint: The `skills` endpoint.
    /// - Returns: The JSON text of the first response.
    /// - Throws: An error of the endpoint, or a failure of `#require` when
    ///   the stream ends with no response.
    static func firstResponse(of query: String, in endpoint: SkillsGraph) async throws -> String {
        try #require(try await responses(of: query, count: 1, in: endpoint).first)
    }

    /// Starts a subscription on `endpoint` with no viewer, and gives its
    /// first responses, in the order of the stream.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - count: The number of responses to read.
    ///   - endpoint: The `skills` endpoint.
    /// - Returns: The JSON text of each response. The list is shorter than
    ///   `count` when the stream ends first.
    /// - Throws: An error of the endpoint.
    static func responses(of query: String, count: Int, in endpoint: SkillsGraph) async throws -> [String] {
        let stream = try await endpoint.subscribe(query: query, variables: [:], operationName: nil, viewer: nil)
        return try await stream.prefix(count).reduce(into: []) { responses, response in responses.append(response) }
    }
}
