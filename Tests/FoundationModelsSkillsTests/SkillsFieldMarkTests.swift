import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The marks of the root fields of the `skills` endpoint: each field names
/// the declared operations of its work (the coordinator, 2026-12-08). The
/// rule gate reads the facts of those operations, thus a field with no mark
/// would go to the check with every fact, and a plain edit would wait for
/// the judge model.
struct SkillsFieldMarkTests {
    /// A registry with one skill, the tool and its endpoint.
    private static func makeFixture() throws -> SkillToolFixture {
        try SkillToolFixture(skills: [SkillToolFixture.Skill(id: "marked")])
    }

    /// Each root field of `Query`, `Mutation` and `Subscription` has a mark,
    /// and each mutation names at least one operation.
    @Test func eachRootFieldHasAMark() async throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }
        let marks = fixture.graph.fieldMarks

        for root in ["Query", "Mutation", "Subscription"] {
            let reply = try await fixture.reply("{ __type(name: \"\(root)\") { fields { name } } }")
            let fields = ((reply.data?["__type"] as? [String: Any])?["fields"] as? [[String: Any]] ?? [])
                .compactMap { $0["name"] as? String }
            #expect(!fields.isEmpty)
            for field in fields {
                let mark = marks["\(root).\(field)"]
                #expect(mark != nil, "\(root).\(field) has no mark")
                if root == "Mutation" {
                    #expect(mark?.operations.isEmpty == false, "\(root).\(field) names no operation")
                }
            }
        }
    }

    /// A plain edit of a skill (an edit, an enable, a tag) has the fact
    /// `change`, and no `network` or `send`.
    @Test func aPlainEditIsAChangeOnly() throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }

        let mark = try #require(fixture.graph.fieldMarks["Mutation.updateSkill"])
        let facts = Set(mark.operations.flatMap(\.facts))

        #expect(facts.contains(.change))
        #expect(!facts.contains(.network) && !facts.contains(.send))
        #expect(Set(mark.operations.map(\.op)).isSuperset(of: ["edit skill", "enable skill", "tag skill"]))
    }

    /// A field that gives content names its read operation.
    @Test(arguments: [("Query.skill", "show skill"), ("Query.readResource", "read resource")])
    func aFieldThatGivesContentHasItsReadOperation(coordinate: String, op: String) throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }

        let mark = try #require(fixture.graph.fieldMarks[coordinate])

        #expect(mark.operations.map(\.op).contains(op))
    }
}
