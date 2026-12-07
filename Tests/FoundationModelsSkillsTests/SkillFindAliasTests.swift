import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// `find` is an alias of `search` on each noun (catalog contract): `find
/// skills` in the tool and `findSkills` in the endpoint give the same page as
/// the search. The names come from the alias table of FoundationModelsExtras;
/// this package has no `find` of its own.
struct SkillFindAliasTests {
    /// The query of each call.
    private static let query = "commit"

    /// A registry with three skills, the tool over it, and its endpoint.
    private struct Fixture {
        let root: URL
        let tool: SkillsCatalogTool
        let graph: SkillsGraph

        init() throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            for (id, body) in [("commit", "Make the commit."), ("review", "Review a commit."), ("lint", "Lint.")] {
                try ReloadTestSupport.writeSkillFile(id: id, in: root, body: body)
            }
            let context = try FixtureLibrary.makeSkillsToolContext(registry: SkillsRegistry(roots: [root], mode: .open))
            tool = try SkillsTool.make(context: context)
            graph = try #require(tool.graphQLEndpoints.first as? SkillsGraph)
        }

        func remove() {
            LayerFixtureSupport.removeDirectories([root])
        }
    }

    /// `find skills` gives the text of `search skills`.
    @Test func findSkillsGivesTheTextOfSearchSkills() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let search = try await fixture.tool.call(
            arguments: ToolArguments.generatedContent(["op": "search skills", "query": Self.query]))
        let find = try await fixture.tool.call(
            arguments: ToolArguments.generatedContent(["op": "find skills", "query": Self.query]))

        #expect(!SkillLineReader.ids(in: search).isEmpty)
        #expect(find == search)
    }

    /// `findSkills` gives the page of `searchSkills`.
    @Test func findSkillsGivesThePageOfSearchSkills() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let selection = #"(query: "\#(Self.query)") { items { item { id } snippets } nextCursor unknownKeys }"#

        let search = try await GraphQLTestSupport.reply(to: "{ searchSkills\(selection) }", of: fixture.graph, viewer: nil)
        let find = try await GraphQLTestSupport.reply(to: "{ findSkills\(selection) }", of: fixture.graph, viewer: nil)

        let searchItems = try search.items(at: "searchSkills")
        #expect(!searchItems.isEmpty)
        #expect(find.codes.isEmpty)
        // The response gives the page under the name that the caller wrote.
        let findItems = try find.items(at: "findSkills")
        #expect(findItems.map { ($0["item"] as? [String: Any])?["id"] as? String }
            == searchItems.map { ($0["item"] as? [String: Any])?["id"] as? String })
    }
}
