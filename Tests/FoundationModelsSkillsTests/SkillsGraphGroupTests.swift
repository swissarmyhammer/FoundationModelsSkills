import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// Tests of the group `skills` of the unified GraphQL namespace (Extras
/// `docs/SHARED-SURFACES.md`, "The unified namespace", parts 3 to 5), against
/// the Extras type `GraphQLCatalogGroup`.
struct SkillsGraphGroupTests {
    /// The standard fields of the group, with the root field of the endpoint
    /// of each one.
    private static let standardFields = GraphQLCatalogGroup.Fields(
        query: [
            "list": "skills", "show": "skill", "search": "searchSkills", "diagnostics": "diagnostics",
            "cursor": "cursor",
        ],
        mutation: [
            "add": "addSkill", "update": "updateSkill", "trash": "trashSkill", "restore": "restoreSkill",
            "emptyTrash": "emptyTrash",
        ])

    /// The root fields of the endpoint that run the work of a skill, with no
    /// field in the group (the user, 2026-12-08: tool only).
    private static let toolOnlyFields: Set<String> = ["useSkill", "runScript"]

    /// The id of the skill of the fixture.
    private static let skillID = "grouped"

    /// A registry with one skill, and the tool over it in one mode.
    private struct Fixture {
        let root: URL
        let tool: SkillsCatalogTool
        let graph: SkillsGraph

        init(mode: ToolMode = .open) throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            try ResourceTestSupport.writeMinimalSkillFile(id: SkillsGraphGroupTests.skillID, in: root)
            tool = try SkillsTool.make(context: ResourceTestSupport.makeContext(roots: [root], mode: mode))
            graph = try #require(tool.graphQLEndpoints.first as? SkillsGraph)
        }

        /// The names of the fields of one root type of the endpoint.
        func rootFields(of type: String) async throws -> Set<String> {
            let reply = try await GraphQLTestSupport.reply(
                to: "{ __type(name: \"\(type)\") { fields { name } } }", of: graph, viewer: nil)
            let fields = (reply.data?["__type"] as? [String: Any])?["fields"] as? [[String: Any]] ?? []
            return Set(fields.compactMap { $0["name"] as? String })
        }

        func remove() {
            LayerFixtureSupport.removeDirectories([root])
        }
    }

    /// The tool gives one group, with the standard fields, the other fields
    /// and the feed.
    @Test func theToolGivesOneGroup() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let groups = fixture.tool.graphQLGroups
        let group = try #require(groups.first)

        #expect(groups.count == 1)
        #expect(group.name == "skills")
        #expect(group.queryTypeName == "SkillsQuery")
        #expect(group.mutationTypeName == "SkillsMutation")
        #expect(group.scope == fixture.graph.scope)
        #expect(group.sdl == fixture.graph.schema)
        #expect(group.standardFields == Self.standardFields)
        #expect(
            group.extraFields
                == GraphQLCatalogGroup.Fields(
                    query: ["listResources": "listResources", "readResource": "readResource"],
                    mutation: [:]))
        #expect(group.feeds == ["skillsChanged": "changes"])
        #expect(group.fieldMarks == fixture.graph.fieldMarks)
    }

    /// A skill has no standard field `enable`, `disable` or `remove`:
    /// `update(input: { id, enabled })` turns it on and off, and the Trash
    /// takes the place of `remove`. Each group has the standard `cursor`.
    @Test func aSkillHasNoStandardFieldEnableDisableOrRemove() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = fixture.graph.catalogGroup
        let names = Set(group.standardFields.query.keys).union(group.standardFields.mutation.keys)

        #expect(names.isDisjoint(with: ["enable", "disable", "remove"]))
        #expect(
            names.union(["remove"])
                == Set(
                    GraphQLCatalogGroup.Standard.queries + GraphQLCatalogGroup.Standard.mutations
                        + [GraphQLCatalogGroup.Standard.cursor]))
    }

    /// Each field of the group delegates to a root field of the endpoint, of
    /// the right root type, in each mode. `useSkill` and `runScript` have no
    /// group field: the work of a skill is tool only (the user, 2026-12-08).
    @Test(arguments: [ToolMode.open, .sandboxed])
    func eachFieldDelegatesToARootField(mode: ToolMode) async throws {
        let fixture = try Fixture(mode: mode)
        defer { fixture.remove() }
        let group = fixture.graph.catalogGroup

        let queries = Set(group.standardFields.query.values).union(group.extraFields.query.values)
        let mutations = Set(group.standardFields.mutation.values).union(group.extraFields.mutation.values)

        #expect(queries == (try await fixture.rootFields(of: "Query")))
        #expect(mutations == (try await fixture.rootFields(of: "Mutation")).subtracting(Self.toolOnlyFields))
        #expect(Set(group.feeds.values) == (try await fixture.rootFields(of: "Subscription")))
        #expect(mutations.isDisjoint(with: Self.toolOnlyFields))
    }

    /// Each name hint of the group gives a real name in the one composed
    /// schema of a host: a wrong name that is too far by spelling from the
    /// field of the group, for example `delete` for `trash`, or `name` for
    /// the `id` of a skill.
    @Test(arguments: [
        ("SkillsQuery.get", "show"), ("SkillsQuery.show.name", "id"), ("SkillsMutation.create", "add"),
        ("SkillsMutation.edit", "update"), ("SkillsMutation.delete", "trash"), ("SkillsMutation.remove", "trash"),
        ("AddSkillInput.name", "id"), ("UpdateSkillInput.name", "id"), ("TrashSkillInput.name", "id"),
        ("RestoreSkillInput.name", "id"),
    ])
    func eachNameHintOfTheGroupGivesTheRealName(key: String, name: String) throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(fixture.graph.catalogGroup.composedNameHints[key] == name)
    }

    /// Each name hint of the group on its root fields names a field of the
    /// group.
    @Test func eachRootHintOfTheGroupNamesAFieldOfTheGroup() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = fixture.graph.catalogGroup
        let fields = Set(group.standardFields.query.keys).union(group.extraFields.query.keys)
            .union(group.standardFields.mutation.keys).union(group.extraFields.mutation.keys)

        let rootHints = group.nameHints.filter { key, _ in
            let parts = key.split(separator: ".")
            return parts.count == 2 && ["Query", "Mutation"].contains(parts[0])
        }

        #expect(!rootHints.isEmpty)
        #expect(Set(rootHints.values).isSubset(of: fields))
    }

    /// The group gives the endpoint of the tool, with a session and with no
    /// session, and the endpoint answers.
    @Test func theGroupGivesTheEndpointOfTheTool() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = fixture.graph.catalogGroup

        for session in [nil, "session-1"] as [String?] {
            let endpoint = try #require(group.endpoint(session) as? SkillsGraph)
            #expect(endpoint === fixture.graph)
        }
        let text = try await group.endpoint(nil).execute(
            query: "{ skills { items { id } } }", variables: [:], operationName: nil, viewer: nil)
        #expect(text.contains("\"\(Self.skillID)\""))
    }
}
