import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The schema-only form of the group `skills`
/// (`SkillsGraph.schemaOnlyGroup(mode:)`): a host composes its schema from it
/// before a session exists. It must give the same group as the endpoint of a
/// `skills` tool in the same mode.
struct SchemaOnlyGroupTests {
    /// The schema-only group in a mode has the same schema text, field
    /// marks, fields, feeds and name hints as the group of the endpoint of a
    /// tool in that mode. The two modes have different schemas: only the
    /// open mode has `runScript`.
    @Test(arguments: [ToolMode.open, .sandboxed])
    func theSchemaOnlyGroupIsTheGroupOfTheTool(mode: ToolMode) async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let registry = SkillsRegistry(roots: [root], mode: mode, watch: .none)
        let tool = try SkillsTool.make(context: FixtureLibrary.makeSkillsToolContext(registry: registry))
        let graph = try #require(tool.graphQLEndpoints.first as? SkillsGraph)

        let group = try SkillsGraph.schemaOnlyGroup(mode: mode)
        let problems = await GraphQLSchemaOnlyGroupCheck.problems(
            schemaOnly: group, live: graph.catalogGroup, liveEndpointNameHints: graph.nameHints)

        #expect(problems.isEmpty, "\(problems)")
        #expect(group.sdl.contains("runScript") == (mode == .open))
        let endpoint = group.endpoint(nil)
        #expect(endpoint.executableSchema != nil, "the gate reads the schema that runs, not the SDL")
        #expect(endpoint.version == graph.version && endpoint.scope == graph.scope)
    }
}
