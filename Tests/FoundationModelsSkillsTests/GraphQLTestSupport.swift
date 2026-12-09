import Foundation
import FoundationModelsExtras
import FoundationModelsSkills
import Testing

/// Shared reads of the `skills` GraphQL endpoint for the test suites.
///
/// `SkillsGraphChangesTests` and `SkillsCatalogToolEndpointTests` both read
/// the root `cursor` and the events of the `changes` subscription. They call
/// these helpers, thus each read has one copy.
enum GraphQLTestSupport {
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
        try Reply(json: await endpoint.execute(query: query, variables: [:], operationName: nil, viewer: viewer))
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

    /// Runs one document on the `skills` endpoint of `tool`, with no viewer.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - tool: The `skills` tool.
    /// - Returns: The parsed response.
    /// - Throws: An error of the endpoint, or of the parse.
    static func reply(to query: String, of tool: SkillsCatalogTool) async throws -> Reply {
        try await reply(to: query, of: endpoint(of: tool), viewer: nil)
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
        let response = try await endpoint.execute(query: "{ cursor }", variables: [:], operationName: nil, viewer: nil)
        return try #require(try data(of: response)["cursor"] as? String)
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
        let stream = try await endpoint.subscribe(query: query, variables: [:], operationName: nil, viewer: nil)
        var iterator = stream.makeAsyncIterator()
        return try #require(try await iterator.next())
    }
}
