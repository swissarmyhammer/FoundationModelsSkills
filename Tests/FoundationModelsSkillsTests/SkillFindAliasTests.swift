import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// `find` is an alias of `search` on each noun (catalog contract): `find
/// skills` in the tool gives the same text as the search. The name comes from
/// the alias table of FoundationModelsExtras; this package has no `find` of
/// its own. The endpoint takes no alias: `SkillNounAliasTests` has the
/// refusal of `findSkills`.
struct SkillFindAliasTests {
    /// The query of each call.
    private static let query = "commit"

    /// A registry with three skills, the tool over it, and its endpoint.
    private static func makeFixture() throws -> SkillToolFixture {
        try SkillToolFixture(skills: [
            SkillToolFixture.Skill(id: "commit", body: "Make the commit."),
            SkillToolFixture.Skill(id: "review", body: "Review a commit."),
            SkillToolFixture.Skill(id: "lint", body: "Lint."),
        ])
    }

    /// `find skills` gives the text of `search skills`.
    @Test func findSkillsGivesTheTextOfSearchSkills() async throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }

        let search = try await fixture.tool.call(
            arguments: ToolArguments.generatedContent(["op": "search skills", "query": Self.query]))
        let find = try await fixture.tool.call(
            arguments: ToolArguments.generatedContent(["op": "find skills", "query": Self.query]))

        #expect(!SkillLineReader.ids(in: search).isEmpty)
        #expect(find == search)
    }
}
