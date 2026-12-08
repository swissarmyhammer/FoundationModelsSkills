import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The search of the skills takes a `filter` (step 3, point 3): the
/// standard search of a noun is `(query, filter, first, after)`. The tool
/// and the endpoint have the same names, and they give the same skills.
struct SkillSearchFilterTests {
    /// The ids of the skills that the query finds. Only the first has the tag.
    private static let ids = ["commit-a", "commit-b", "commit-c"]

    /// The tag of the first skill.
    private static let tag = "release"

    /// A registry with three skills that the query finds, the tool, and the
    /// endpoint.
    private static func makeFixture() throws -> SkillToolFixture {
        try SkillToolFixture(
            skills: ids.enumerated().map { index, id in
                SkillToolFixture.Skill(
                    id: id, descriptionSuffix: " Make the commit.",
                    extraFrontmatter: index == 0 ? "tags: [\(tag)]\n" : "")
            })
    }

    /// The reply of one search of the endpoint.
    private static func search(_ arguments: String, on fixture: SkillToolFixture) async throws -> GraphQLTestSupport.Reply {
        try await fixture.reply("{ searchSkills(\(arguments)) { items { item { id } } nextCursor } }")
    }

    /// With a filter, the search gives only the skills that pass it, in the
    /// tool and in the endpoint.
    @Test func theFilterKeepsOnlyTheSkillsThatPassIt() async throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }

        let all = try await fixture.toolIDs(["op": "search skills", "query": "commit"])
        let tagged = try await fixture.toolIDs(["op": "search skills", "query": "commit", "filter": "#\(Self.tag)"])
        let reply = try await Self.search(##"query: "commit", filter: "#\##(Self.tag)""##, on: fixture)

        #expect(Set(all) == Set(Self.ids))
        #expect(tagged == [Self.ids[0]])
        #expect(
            try reply.items(at: "searchSkills").compactMap { ($0["item"] as? [String: Any])?["id"] as? String }
                == [Self.ids[0]])
    }

    /// A filter that is not a query gives INVALID_QUERY.
    @Test func aBadFilterGivesInvalidQuery() async throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }

        let reply = try await Self.search(#"query: "commit", filter: "(""#, on: fixture)

        #expect(reply.codes == ["INVALID_QUERY"])
    }

    /// A cursor of a search with no filter is not a cursor of a search with a
    /// filter: the filter is a part of the list.
    @Test func aCursorOfOneFilterIsRefusedInAnother() async throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }
        let first = try await Self.search(#"query: "commit", first: 1"#, on: fixture)
        let cursor = try #require((first.data?["searchSkills"] as? [String: Any])?["nextCursor"] as? String)

        let reply = try await Self.search(##"query: "commit", filter: "#\##(Self.tag)", after: "\##(cursor)""##, on: fixture)

        #expect(reply.codes == ["INVALID_CURSOR"])
    }
}
