import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The tags of a skill follow the one tag rule of FoundationModelsExtras
/// (`TagKey`): letter case does not count, and a space, a hyphen and an
/// underscore are the same separator; no other character changes. The filter
/// of a list, the search and the query of the endpoint find a tag by that
/// rule. These tests are ready for `tag skill` and `untag skill`, which come
/// with the tags design of Extras and must keep the same rule.
struct SkillTagTests {
    /// The tagged skill.
    private static let taggedID = "fixer"

    /// The skill with no tag.
    private static let otherID = "reader"

    /// The tag of ``taggedID``, as its file writes it.
    private static let writtenTag = "Bug Fix"

    /// A registry with one tagged skill and one other skill, the tool, and
    /// the endpoint.
    private static func makeFixture() throws -> SkillToolFixture {
        try SkillToolFixture(skills: [
            SkillToolFixture.Skill(id: taggedID, extraFrontmatter: "tags: [\"\(writtenTag)\"]\n"),
            SkillToolFixture.Skill(id: otherID),
        ])
    }


    /// Each spelling of the same tag, by `TagKey.isSame`, finds the tagged
    /// skill: in the filter of a list, in the search, and in the endpoint.
    @Test(arguments: ["#bug-fix", "#BUG_FIX", "#Bug-Fix", "tags:bug_fix"])
    func eachSpellingOfTheSameTagFindsTheSkill(term: String) async throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }
        let spelling = String(term.drop { $0 == "#" }.split(separator: ":").last ?? "")
        #expect(TagKey.isSame(spelling, as: Self.writtenTag))

        #expect(try await fixture.toolIDs(["op": "list skills", "filter": term]) == [Self.taggedID])
        #expect(try await fixture.toolIDs(["op": "search skills", "query": term]) == [Self.taggedID])
        #expect(try await fixture.endpointIDs(filter: term) == [Self.taggedID])
    }

    /// A tag with other letters is another tag: `bugfix` has no separator,
    /// thus it is not `Bug Fix`, and the filter finds no skill.
    @Test func aTagWithOtherLettersIsAnotherTag() async throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }
        #expect(!TagKey.isSame("bugfix", as: Self.writtenTag))

        #expect(try await fixture.toolIDs(["op": "list skills", "filter": "#bugfix"]).isEmpty)
        #expect(try await fixture.endpointIDs(filter: "#bugfix").isEmpty)
    }
}
