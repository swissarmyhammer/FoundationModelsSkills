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

    // MARK: - The rows of the unified search

    /// The noun of each row of a search of the skills.
    private static let rowNoun = "skills"

    /// The items and the rows of one search for the query `commit`, which
    /// finds each skill of the fixture.
    ///
    /// - Parameter fixture: The fixture.
    /// - Returns: The id of each item, and the object of each row, in order.
    /// - Throws: An error of the endpoint, or a failure of `#require` when the
    ///   page does not have each skill.
    private static func itemsAndRows(on fixture: SkillToolFixture) async throws -> (
        itemIDs: [String], rows: [[String: Any]]
    ) {
        let reply = try await fixture.reply(
            #"{ searchSkills(query: "commit") { items { item { id } } rows { id noun title } } }"#)
        let page = try #require(reply.data?["searchSkills"] as? [String: Any], "\(reply.codes)")
        let itemIDs = try reply.items(at: "searchSkills").compactMap { ($0["item"] as? [String: Any])?["id"] as? String }
        try #require(Set(itemIDs) == Set(ids))
        return (itemIDs, try #require(page["rows"] as? [[String: Any]]))
    }

    /// The rows have the ids of the items, in the same order.
    @Test func theRowsHaveTheIDsOfTheItemsInTheSameOrder() async throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }

        let (itemIDs, rows) = try await Self.itemsAndRows(on: fixture)

        #expect(rows.compactMap { $0["id"] as? String } == itemIDs)
    }

    /// The noun of each row is `skills`.
    @Test func theNounOfEachRowIsSkills() async throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }

        let (_, rows) = try await Self.itemsAndRows(on: fixture)

        #expect(rows.map { $0["noun"] as? String } == Array(repeating: Self.rowNoun, count: Self.ids.count))
    }

    /// The title of a row is the `name` key of the skill, which is its id.
    @Test func theTitleOfARowIsTheNameOfTheSkill() async throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }

        let (itemIDs, rows) = try await Self.itemsAndRows(on: fixture)

        #expect(rows.compactMap { $0["title"] as? String } == itemIDs)
    }
}
