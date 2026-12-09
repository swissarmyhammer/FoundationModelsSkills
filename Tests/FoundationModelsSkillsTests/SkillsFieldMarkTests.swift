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

    /// Each mutation of the endpoint, with the op that its mark names first.
    private static let mutations = [
        (#"mutation { trashSkill(input: { id: "marked" }) { id } }"#, "trash skill"),
        (#"mutation { restoreSkill(input: { id: "marked" }) { id } }"#, "restore skill"),
        ("mutation { emptyTrash(input: {}) { count } }", "empty trash"),
        (#"mutation { addSkill(input: { id: "fresh", description: "New." }) { id } }"#, "add skill"),
        (#"mutation { updateSkill(input: { id: "marked", description: "New." }) { id } }"#, "edit skill"),
        (#"mutation { useSkill(input: { id: "marked" }) }"#, "use skill"),
        (#"mutation { runScript(input: { id: "marked", path: "scripts/a.sh" }) { exitCode } }"#, "run script"),
    ]

    /// The rule gate sees the operation of each mutation of the endpoint:
    /// a GraphQL-only operation stays behind its field, and a tool-only
    /// operation keeps the mark of its root field. The call is the call of a
    /// person: this test is about the view of the gate on an operation, and
    /// a viewer has no other rule of a mark.
    @Test(arguments: mutations)
    func theGateSeesTheOperationOfEachMutation(document: String, op: String) async throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }
        let check = RecordingFieldCheck()

        let denial = await GraphQLGate.check(
            query: document, variables: [:], operationName: nil, endpoint: fixture.graph,
            schema: GraphQLGateSchema(endpoint: fixture.graph),
            viewer: GraphQLTestSupport.person, checks: [check], isChildRun: false, refusesUnknownCaller: false,
            nameHints: SkillsGraph.nameHints)

        #expect(denial == nil)
        #expect(check.ops.recorded.first == op)
    }

    /// The report of what a model may change in the group names each
    /// mutation of the group, and a child run can select each one: the
    /// user's decision D100 (a), and the behavior of the endpoint before the
    /// marks stated it.
    @Test func aModelMayChangeEachMutation() throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }
        let group = fixture.graph.catalogGroup
        let mutations = fixture.graph.fieldMarks.coordinates.filter { $0.hasPrefix("Mutation.") }

        let lines = GraphQLCatalogGroupConformance.modelChanges(of: group)

        #expect(lines.count == mutations.count, "\(lines)")
        for coordinate in mutations {
            #expect(
                lines.contains { $0.hasPrefix("A model may change \(coordinate) ") && $0.hasSuffix("a child run can too.") },
                "\(coordinate): \(lines)")
        }
    }

    /// The mark of each field of the group names only operations of the
    /// field view of the tool.
    @Test func theMarksOfTheGroupNameTheFieldView() throws {
        let fixture = try Self.makeFixture()
        defer { fixture.remove() }
        let group = fixture.graph.catalogGroup
        let fieldView = Set(fixture.tool.fieldOperationDescriptors.map(\.opString))
        let fields = group.standardFields.query.values.map { "Query.\($0)" }
            + group.standardFields.mutation.values.map { "Mutation.\($0)" }

        let ops = Set(fields.flatMap { fixture.graph.fieldMarks[$0]?.operations.map(\.op) ?? [] })

        #expect(!ops.isEmpty)
        #expect(ops.isSubset(of: fieldView))
    }
}

/// A check of the rule gate that lets each field run and records the op of
/// each field that it sees.
private struct RecordingFieldCheck: GraphQLFieldCheck {
    /// The op of each field, in the order of the checks.
    let ops = Recorder<String>()

    /// Records the op of `work` and lets the field run.
    ///
    /// - Parameter work: The field and its operation.
    /// - Returns: `nil`.
    func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
        ops.record(work.operation.op)
        return nil
    }
}
