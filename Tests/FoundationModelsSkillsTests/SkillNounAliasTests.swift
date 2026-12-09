import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import Testing

@testable import FoundationModelsSkills

/// The one alias table of the noun `skill` (D250, D251): each alias resolves
/// in the `skills` tool. The `skills` GraphQL endpoint takes no alias: each
/// other name fails validation, and the correction gives the real name.
///
/// Each test uses ``Fixture``: a registry with a user layer that holds one
/// skill, and the tool and the endpoint over it.
struct SkillNounAliasTests {
    // MARK: - Constants

    /// The skill of the fixture.
    private static let skillID = "mine"

    /// The id of a skill that a test adds.
    private static let newSkillID = "fresh"

    // MARK: - The tool

    /// Each verb of the table reaches its operation, with the noun in the
    /// singular and in the plural.
    @Test(arguments: [
        ("search", "search skills"), ("find", "search skills"), ("discover", "search skills"),
        ("use", "use skill"), ("call", "use skill"), ("invoke", "use skill"),
    ], ["skill", "skills"])
    func eachVerbReachesItsOperation(verb: (alias: String, op: String), noun: String) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let fields = ["query": Self.skillID, "id": Self.skillID]

        let canonical = try await fixture.call(op: verb.op, fields: fields)
        let aliased = try await fixture.call(op: "\(verb.alias) \(noun)", fields: fields)

        #expect(aliased == canonical && !aliased.contains("Unknown operation"))
    }

    /// Each alias of `id` names the skill in an operation.
    @Test(arguments: ["id", "name", "skillName", "skillId", "skillID", "skill_id"])
    func eachAliasOfIDNamesTheSkillInTheTool(key: String) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call(op: "use skill", fields: [key: Self.skillID])

        #expect(answer.contains(Fixture.body))
    }

    // MARK: - The endpoint

    /// Each other name of a root field fails validation: the endpoint
    /// rewrites no name. The correction offers the real field.
    @Test(arguments: wrongRootFields)
    func eachOtherNameOfARootFieldIsRefused(wrong: WrongName) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        let reply = try await GraphQLTestSupport.reply(to: wrong.document, of: fixture.graph, viewer: nil)

        #expect(Set(reply.codes) == [Self.validationFailedCode])
        #expect(Self.offeredNames(in: reply.corrections.first).contains(wrong.realName))
    }

    /// Each other name of `id` in an argument or in an `input` fails
    /// validation, and the correction offers `id`.
    @Test(arguments: wrongIDNames)
    func eachOtherNameOfIDIsRefused(wrong: WrongName) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        let reply = try await GraphQLTestSupport.reply(to: wrong.document, of: fixture.graph, viewer: nil)

        #expect(Set(reply.codes) == [Self.validationFailedCode])
        #expect(Self.offeredNames(in: reply.corrections.first).contains(wrong.realName))
    }

    /// Each other name of a parameter of the tool fails validation in an
    /// `input` of the endpoint, and changes no file. The correction lists
    /// the real field.
    @Test(arguments: wrongInputFields)
    func eachOtherNameOfAnInputFieldIsRefused(wrong: WrongName) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        let reply = try await GraphQLTestSupport.reply(to: wrong.document, of: fixture.graph, viewer: nil)

        #expect(reply.codes == [Self.validationFailedCode])
        #expect(Self.listedNames(in: reply.corrections.first).contains(wrong.realName))
        #expect(!fixture.fileExists("\(Self.newSkillID)/SKILL.md", in: .project))
    }

    /// Each other name of `changes` fails validation, and the correction
    /// offers `changes`.
    @Test(arguments: ["skillChanges", "skillsChanges"])
    func eachOtherNameOfChangesIsRefused(field: String) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        let response = try await GraphQLTestSupport.firstResponse(
            of: "subscription { \(field) { removed } }", in: fixture.graph)
        let corrections = try GraphQLTestSupport.extensions(of: response).compactMap { $0["correction"] as? String }

        #expect(Self.offeredNames(in: corrections.first).contains(GraphQLCatalogGroup.Standard.changes))
    }

    /// `since` is no argument of `changes`: the correction lists `after`.
    @Test func sinceIsRefusedOnChanges() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        let response = try await GraphQLTestSupport.firstResponse(
            of: #"subscription { changes(since: "0") { removed } }"#, in: fixture.graph)
        let corrections = try GraphQLTestSupport.extensions(of: response).compactMap { $0["correction"] as? String }

        #expect(Self.listedNames(in: corrections.first) == [GraphQLPage.afterArgument])
    }

    // MARK: - The wrong names

    /// A document with one wrong name, and the real name that its correction
    /// must give.
    struct WrongName: Sendable, CustomTestStringConvertible {
        /// The document.
        let document: String

        /// The real name.
        let realName: String

        /// The name of the case.
        var testDescription: String {
            document
        }
    }

    /// The other names of the root fields that the endpoint once rewrote.
    private static let wrongRootFields = [
        WrongName(document: "{ listSkills { items { id } } }", realName: "skills"),
        WrongName(document: "{ allSkills { items { id } } }", realName: "skills"),
        WrongName(document: #"{ getSkill(id: "mine") { id } }"#, realName: "skill"),
        WrongName(document: #"{ showSkill(id: "mine") { id } }"#, realName: "skill"),
        WrongName(document: #"{ discoverSkills(query: "mine") { total } }"#, realName: "searchSkills"),
        WrongName(document: #"{ findSkills(query: "mine") { total } }"#, realName: "searchSkills"),
        WrongName(document: #"{ listFiles(id: "mine") { total } }"#, realName: "listResources"),
        WrongName(document: #"{ readFile(id: "mine", path: "SKILL.md") { content } }"#, realName: "readResource"),
        WrongName(document: "{ listDiagnostics { total } }", realName: "diagnostics"),
        WrongName(document: #"mutation { createSkill(input: { id: "fresh" }) { id } }"#, realName: "addSkill"),
        WrongName(document: #"mutation { editSkill(input: { id: "mine" }) { id } }"#, realName: "updateSkill"),
        WrongName(document: #"mutation { removeSkill(input: { id: "mine" }) { id } }"#, realName: "trashSkill"),
        WrongName(document: #"mutation { deleteSkill(input: { id: "mine" }) { id } }"#, realName: "trashSkill"),
        WrongName(document: #"mutation { callSkill(input: { id: "mine" }) }"#, realName: "useSkill"),
        WrongName(document: #"mutation { invokeSkill(input: { id: "mine" }) }"#, realName: "useSkill"),
    ]

    /// The other names of `id` that the endpoint once rewrote: `name`, the
    /// field of a skill that has the same value as its id, in each argument
    /// and `input` that names a skill, and `skillId`.
    private static let wrongIDNames = [
        WrongName(document: #"{ skill(name: "mine") { id } }"#, realName: "id"),
        WrongName(document: #"{ skill(skillId: "mine") { id } }"#, realName: "id"),
        WrongName(document: #"mutation { addSkill(input: { name: "fresh" }) { id } }"#, realName: "id"),
        WrongName(document: #"mutation { updateSkill(input: { name: "mine" }) { id } }"#, realName: "id"),
        WrongName(document: #"mutation { trashSkill(input: { name: "mine" }) { id } }"#, realName: "id"),
        WrongName(document: #"mutation { restoreSkill(input: { name: "mine" }) { id } }"#, realName: "id"),
    ]

    /// The other names of the parameters of the tool in an `input`: `source`
    /// and `target` for `layer`, `text` for `content`, and `document` and
    /// `file` for `path`.
    private static let wrongInputFields = [
        WrongName(document: #"mutation { addSkill(input: { id: "fresh", source: PROJECT }) { id } }"#, realName: "layer"),
        WrongName(document: #"mutation { addSkill(input: { id: "fresh", target: PROJECT }) { id } }"#, realName: "layer"),
        WrongName(document: #"mutation { addSkill(input: { id: "fresh", text: "x" }) { id } }"#, realName: "content"),
        WrongName(document: #"mutation { updateSkill(input: { id: "mine", document: "a.md" }) { id } }"#, realName: "path"),
        WrongName(document: #"mutation { updateSkill(input: { id: "mine", file: "a.md" }) { id } }"#, realName: "path"),
    ]

    /// The code of an error of validation, for example of a wrong name.
    private static let validationFailedCode = GraphQLToolkitError.unknownName(correction: "").code

    /// Gives the names that the "Did you mean" sentence of a correction
    /// offers.
    ///
    /// - Parameter correction: The correction, for example
    ///   `Query has no field "a". Did you mean "b" or "c"? The fields of Query are: b, c.`.
    /// - Returns: The quoted names of the sentence, or none.
    private static func offeredNames(in correction: String?) -> [String] {
        guard let correction, let question = correction.firstMatch(of: #/Did you mean (?<names>[^?]+)\?/#) else {
            return []
        }
        return question.names.matches(of: #/"(?<name>[^"]+)"/#).map { String($0.name) }
    }

    /// Gives the real names that the last sentence of a correction lists.
    ///
    /// - Parameter correction: The correction, for example
    ///   `… The fields of AddSkillInput are: id, description.`.
    /// - Returns: The names, or none.
    private static func listedNames(in correction: String?) -> [String] {
        guard let correction, let listing = correction.firstMatch(of: #/ are: (?<names>[^.]+)\.$/#) else {
            return []
        }
        return listing.names.split(separator: ", ").map(String.init)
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
