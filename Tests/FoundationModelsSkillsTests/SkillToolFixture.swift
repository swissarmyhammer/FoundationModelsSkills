import Foundation
import GraphQL
import Testing

@testable import FoundationModelsSkills

/// A temporary registry over the skills that a test gives, the `skills` tool
/// over it, and its endpoint: the one fixture of the tests that compare the
/// tool with the endpoint.
struct SkillToolFixture {
    /// One skill of the fixture, as `ReloadTestSupport.writeSkillFile` writes
    /// it.
    struct Skill {
        /// The id of the skill.
        let id: String

        /// The text after the description of the skill.
        var descriptionSuffix = ""

        /// More lines of the frontmatter, each one with its line break.
        var extraFrontmatter = ""

        /// The body, or `nil` for the body of the writer.
        var body: String?
    }

    /// The root of the layer.
    let root: URL

    /// The tool over the registry.
    let tool: SkillsCatalogTool

    /// The endpoint of the tool.
    let graph: SkillsGraph

    /// Writes the skills into a new temporary root, and makes the tool and
    /// the endpoint over it.
    ///
    /// - Parameter skills: The skills to write.
    /// - Throws: An error of a write, or of the tool.
    init(skills: [Skill]) throws {
        root = try HotReloadTestSupport.makeTempDirectory()
        for skill in skills {
            try ReloadTestSupport.writeSkillFile(
                id: skill.id, in: root, descriptionSuffix: skill.descriptionSuffix,
                extraFrontmatter: skill.extraFrontmatter, body: skill.body)
        }
        let context = try FixtureLibrary.makeSkillsToolContext(registry: SkillsRegistry(roots: [root], mode: .open, watch: .none))
        tool = try SkillsTool.make(context: context)
        graph = try #require(tool.graphQLEndpoints.first as? SkillsGraph)
    }

    /// Runs one call of the tool and reads the ids of its answer.
    ///
    /// - Parameter fields: The arguments of the call.
    /// - Returns: The ids of the skills of the answer, in order.
    func toolIDs(_ fields: [String: String]) async throws -> [String] {
        SkillLineReader.ids(in: try await tool.call(arguments: ToolArguments.generatedContent(fields)))
    }

    /// Runs one document on the endpoint.
    ///
    /// - Parameter document: The document.
    /// - Returns: The parsed reply.
    func reply(_ document: String) async throws -> GraphQLTestSupport.Reply {
        try await GraphQLTestSupport.reply(to: document, of: graph, viewer: nil)
    }

    /// The ids of the page of `skills(filter:)` of the endpoint.
    ///
    /// - Parameter filter: The text of the filter.
    /// - Returns: The ids of the page, in order.
    func endpointIDs(filter: String) async throws -> [String] {
        try await Self.endpointIDs(filter: filter, of: graph)
    }

    /// The ids of the page of `skills(filter:)` of an endpoint: the one read
    /// of that page for each fixture of the tests.
    ///
    /// - Parameters:
    ///   - filter: The text of the filter.
    ///   - graph: The endpoint.
    /// - Returns: The ids of the page, in order.
    ///
    /// The filter goes in a variable, not in the text of the document, thus a
    /// quote or a backslash of the filter needs no escape.
    static func endpointIDs(filter: String, of graph: SkillsGraph) async throws -> [String] {
        let json = try await graph.execute(
            query: "query($filter: String) { skills(filter: $filter) { items { id } } }",
            variables: ["filter": .string(filter)], operationName: nil, viewer: nil)
        return try GraphQLTestSupport.Reply(json: json).items(at: "skills").compactMap { $0["id"] as? String }
    }

    /// Removes the root.
    func remove() {
        LayerFixtureSupport.removeDirectories([root])
    }
}
