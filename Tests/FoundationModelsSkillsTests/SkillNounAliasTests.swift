import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import Testing

@testable import FoundationModelsSkills

/// The one alias table of the noun `skill` (D250, D251): each alias resolves
/// in the `skills` tool and in the `skills` GraphQL endpoint.
///
/// Each test uses ``Fixture``: a registry with a user layer that holds one
/// skill, and the tool and the endpoint over it.
struct SkillNounAliasTests {
    // MARK: - Constants

    /// The skill of the fixture.
    private static let skillID = "mine"

    /// The id of a skill that a test adds.
    private static let newSkillID = "fresh"

    /// The text of a valid `SKILL.md` of ``newSkillID``.
    private static let newSkillText = "---\nname: fresh\ndescription: Says goodbye.\n---\nSay goodbye.\n"

    // MARK: - The tool

    /// Each verb of the table reaches its operation, with the noun in the
    /// singular and in the plural.
    @Test(arguments: [
        ("search", "search skills"), ("find", "search skills"), ("discover", "search skills"),
        ("list", "list skill"), ("all", "list skill"),
        ("use", "use skill"), ("call", "use skill"), ("invoke", "use skill"),
        ("show", "show skill"), ("get", "show skill"),
        ("add", "add skill"), ("create", "add skill"), ("new", "add skill"),
        ("edit", "edit skill"), ("update", "edit skill"), ("change", "edit skill"),
        ("trash", "trash skill"), ("remove", "trash skill"), ("delete", "trash skill"), ("rm", "trash skill"),
        ("del", "trash skill"), ("restore", "restore skill"), ("untrash", "restore skill"),
    ], ["skill", "skills"])
    func eachVerbReachesItsOperation(verb: (alias: String, op: String), noun: String) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let id = verb.op == "add skill" ? Self.newSkillID : Self.skillID
        let fields = ["query": Self.skillID, "id": id, "content": Self.newSkillText]

        let canonical = try await fixture.call(op: verb.op, fields: fields)
        fixture.reset()
        let aliased = try await fixture.call(op: "\(verb.alias) \(noun)", fields: fields)

        // Each trash makes a new trash id, thus the two answers of a trash
        // differ only in it.
        let mask = TrashTestSupport.maskingTrashIDs(in:)
        #expect(mask(aliased) == mask(canonical) && !aliased.contains("Unknown operation"))
    }

    /// Each alias of `id` names the skill in an operation.
    @Test(arguments: ["id", "name", "skillName", "skillId", "skillID", "skill_id"])
    func eachAliasOfIDNamesTheSkillInTheTool(key: String) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call(op: "use skill", fields: [key: Self.skillID])

        #expect(answer.contains(Fixture.body))
    }

    /// Each alias of `layer` and of `content` reaches `add skill`.
    @Test(arguments: ["layer", "source", "target"], ["content", "text"])
    func eachAliasOfLayerAndContentReachesAddSkill(layerKey: String, contentKey: String) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        _ = try await fixture.call(
            op: "add skill", fields: ["id": Self.newSkillID, contentKey: Self.newSkillText, layerKey: "project"])

        #expect(fixture.fileExists("\(Self.newSkillID)/SKILL.md", in: .project))
    }

    /// Each alias of `path` reaches `edit skill`.
    @Test(arguments: ["path", "document", "file"])
    func eachAliasOfPathReachesEditSkill(key: String) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        _ = try await fixture.call(
            op: "edit skill", fields: ["id": Self.skillID, "content": "Notes.", key: "references/notes.md"])

        #expect(fixture.fileExists("\(Self.skillID)/references/notes.md", in: .user))
    }

    // MARK: - The endpoint

    /// Each alias of a root query field gives the result of that field.
    @Test(arguments: [
        "skills { items { id } }", "listSkills { items { id } }", "allSkills { items { id } }",
        "skill(id: \"mine\") { id }", "getSkill(id: \"mine\") { id }", "showSkill(id: \"mine\") { id }",
    ])
    func eachAliasOfAQueryResolves(field: String) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        let response = try await fixture.run("{ \(field) }")

        #expect(try GraphQLTestSupport.codes(of: response).isEmpty && response.contains(Self.skillID))
    }

    /// The endpoint takes the other names that the tool takes: `discover`
    /// for `search`, `call` and `invoke` for `use`, and `file` for
    /// `resource`. Each alias gives the result of its field.
    @Test(arguments: [
        ("discoverSkills(query: \"mine\") { items { item { id } } }", "discoverSkills"),
        ("listFiles(id: \"mine\") { total }", "listFiles"),
    ])
    func eachVerbAliasOfAQueryResolves(field: String, key: String) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        let response = try await fixture.run("{ \(field) }")

        #expect(try GraphQLTestSupport.codes(of: response).isEmpty)
        #expect(try GraphQLTestSupport.data(of: response)[key] != nil)
    }

    /// `callSkill` and `invokeSkill` are aliases of `useSkill`.
    @Test(arguments: ["callSkill", "invokeSkill"])
    func eachVerbAliasOfUseSkillResolves(field: String) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        let response = try await fixture.run("mutation { \(field)(input: { id: \"\(Self.skillID)\" }) }")

        #expect(try GraphQLTestSupport.codes(of: response).isEmpty)
        #expect(try GraphQLTestSupport.data(of: response)[field] is String)
    }

    /// Each alias of `id` names the skill in `skill(id:)` and in the input of
    /// a mutation.
    @Test(arguments: ["id", "name", "skillName", "skillId", "skillID"])
    func eachAliasOfIDNamesTheSkillInTheEndpoint(key: String) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        let responses = [
            try await fixture.run("{ skill(\(key): \"\(Self.skillID)\") { id } }"),
            try await fixture.run(
                "mutation { addSkill(input: { \(key): \"\(Self.newSkillID)\", description: \"New.\" }) { id } }"),
            try await fixture.run("mutation { updateSkill(input: { \(key): \"\(Self.newSkillID)\", body: \"x\" }) { id } }"),
            try await fixture.run("mutation { trashSkill(input: { \(key): \"\(Self.newSkillID)\" }) { id } }"),
            try await fixture.run("mutation { restoreSkill(input: { \(key): \"\(Self.newSkillID)\" }) { id } }"),
        ]

        #expect(try responses.flatMap(GraphQLTestSupport.codes(of:)).isEmpty)
    }

    /// Each alias of a mutation, with each alias of `layer`, resolves.
    @Test(
        arguments: [
            ("addSkill", "updateSkill", "trashSkill"), ("createSkill", "editSkill", "removeSkill"),
            ("addSkill", "updateSkill", "deleteSkill"),
        ],
        ["layer", "source", "target"])
    func eachAliasOfAMutationResolves(names: (add: String, update: String, remove: String), layer: String) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let id = "id: \"\(Self.newSkillID)\", \(layer): PROJECT"

        let responses = [
            try await fixture.run("mutation { \(names.add)(input: { \(id), description: \"New.\" }) { id } }"),
            try await fixture.run("mutation { \(names.update)(input: { \(id), body: \"x\" }) { id } }"),
            // The `layer` of a mutation of the Trash is a `String`.
            try await fixture.run(
                "mutation { \(names.remove)(input: { id: \"\(Self.newSkillID)\", \(layer): \"PROJECT\" }) { id } }"),
        ]

        #expect(try responses.flatMap(GraphQLTestSupport.codes(of:)).isEmpty)
    }

    /// Each alias of `changes`, with `after` and with `since`, gives the
    /// change after the cursor.
    @Test(arguments: ["changes", "skillChanges", "skillsChanges"], ["after", "since"])
    func eachAliasOfChangesResolves(field: String, argument: String) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let start = try await GraphQLTestSupport.cursor(of: fixture.graph)
        _ = try await fixture.run("mutation { trashSkill(input: { id: \"\(Self.skillID)\" }) { id } }")

        let stream = try await fixture.graph.subscribe(
            query: "subscription { \(field)(\(argument): \"\(start)\") { removed } }", variables: [:],
            operationName: nil, viewer: nil)
        var iterator = stream.makeAsyncIterator()
        let response = try #require(try await iterator.next())

        #expect(try GraphQLTestSupport.codes(of: response).isEmpty && response.contains(Self.skillID))
    }

    // MARK: - Fixture

    /// A user layer with one skill, an empty project layer, and the tool and
    /// the endpoint over them.
    private struct Fixture {
        /// The body of the skill.
        static let body = "Say hello."

        /// The source of each layer, lowest precedence first.
        private let sources: [DotfolderStack.Source] = [.user, .project]

        /// The root of each layer, in the order of ``sources``.
        private let directories: [URL]

        /// The registry over the layers.
        private let registry: SkillsRegistry

        /// The tool under test.
        private let tool: SkillsCatalogTool

        /// The endpoint under test.
        let graph: SkillsGraph

        /// Writes the skill, and builds the tool and the endpoint.
        ///
        /// - Throws: Whatever a file write or an assembly throws.
        init() async throws {
            directories = try LayerFixtureSupport.makeLayerDirectories(count: sources.count)
            try Self.writeSkill(in: directories[0])
            registry = SkillsRegistry(
                layers: zip(sources, directories).map { DotfolderStack.Layer(source: $0, root: $1) }, mode: .open)
            tool = try await SkillsTool.make(registry: registry, sandboxProbe: .fixed(false))
            graph = try SkillsGraph(registry: registry)
        }

        /// Calls one operation of the tool.
        ///
        /// - Parameters:
        ///   - op: The op string.
        ///   - fields: The other fields of the payload.
        /// - Returns: The answer.
        /// - Throws: An error of the tool.
        func call(op: String, fields: [String: String]) async throws -> String {
            let pairs = fields.merging(["op": op]) { _, op in op }.map { ($0.key, $0.value) }
            return try await tool.call(
                arguments: GeneratedContent(properties: pairs, uniquingKeysWith: { _, new in new }))
        }

        /// Runs one document with no viewer.
        ///
        /// - Parameter query: The document.
        /// - Returns: The response.
        /// - Throws: An error of the endpoint.
        func run(_ query: String) async throws -> String {
            try await graph.execute(query: query, variables: [:], operationName: nil, viewer: nil)
        }

        /// Puts the layers back to the start state, and reloads the registry.
        func reset() {
            for directory in directories {
                for id in [SkillNounAliasTests.skillID, SkillNounAliasTests.newSkillID, Trash.folderName] {
                    try? FileManager.default.removeItem(at: directory.appendingPathComponent(id))
                }
            }
            try? Self.writeSkill(in: directories[0])
            registry.reload()
        }

        /// Whether the layer of `source` holds the file at `path`.
        ///
        /// - Parameters:
        ///   - path: The path, relative to the layer root.
        ///   - source: The source of the layer.
        /// - Returns: `true` when the file exists.
        func fileExists(_ path: String, in source: DotfolderStack.Source) -> Bool {
            let index = sources.firstIndex(of: source) ?? sources.startIndex
            return FileManager.default.fileExists(atPath: directories[index].appendingPathComponent(path).path)
        }

        /// Deletes the layer roots.
        func remove() {
            LayerFixtureSupport.removeDirectories(directories)
        }

        /// Writes the skill of the fixture.
        ///
        /// - Parameter directory: The layer root.
        /// - Throws: Whatever the file write throws.
        private static func writeSkill(in directory: URL) throws {
            _ = try LayerFixtureSupport.writeTextFile(
                "---\nname: \(SkillNounAliasTests.skillID)\ndescription: Greets a person.\n---\n\(body)\n",
                at: "\(SkillNounAliasTests.skillID)/SKILL.md", in: directory)
        }
    }
}
