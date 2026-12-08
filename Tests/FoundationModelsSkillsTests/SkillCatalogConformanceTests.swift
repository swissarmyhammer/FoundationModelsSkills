import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The `skills` tool and the `skills` endpoint agree with the catalog contract
/// for the noun `skill` (D250, D251): the check of Extras, and one test for
/// each catalog operation that the two sides do the same work.
struct SkillCatalogConformanceTests {
    /// The skill of the user layer of each fixture.
    private static let skillID = "mine"

    /// A second skill of the user layer.
    private static let otherSkillID = "other"

    /// The skill whose file does not decode.
    private static let brokenSkillID = "broken"

    /// The id of a skill that a test adds.
    private static let newSkillID = "fresh"

    /// An id that no skill has.
    private static let missingSkillID = "xqzjvw"

    /// A text that only the description of ``otherSkillID`` holds, in another
    /// case.
    private static let filterText = "GOODBYE"

    // MARK: - The check of Extras

    /// The check of Extras finds no problem, with no name that only one side
    /// has.
    @Test func theToolAndTheEndpointConform() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let problems = await GraphQLCatalogConformance.problems(
            tool: fixture.tool, endpoint: fixture.graph, rules: SkillsGraph.rules, noun: .skill,
            columns: SkillsGraph.catalogColumns)

        #expect(problems == [])
    }

    /// The problem of the group check that waits for the `searchPage` of the
    /// metadata registry: `searchSkills` takes `filter` then (task ^zyfj6ay).
    private static let searchFilterProblem =
        "The field search of the group skills (Query.searchSkills) has no argument filter."

    /// The group check of Extras finds no problem in the group `skills` and
    /// the tool, but the one known problem of ``searchFilterProblem``. It runs
    /// beside the old check until step 4 of the move. The known issue is not
    /// intermittent: when `searchSkills` takes `filter`, this test fails, and
    /// the mark goes.
    @Test func theGroupAndTheToolConform() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let problems = await GraphQLCatalogGroupConformance.problems(
            group: fixture.graph.catalogGroup, tool: fixture.tool, noun: .skill, columns: SkillsGraph.catalogColumns)

        #expect(problems.filter { $0 != Self.searchFilterProblem } == [])
        withKnownIssue("searchSkills takes filter with the searchPage of the registry (task ^zyfj6ay)") {
            #expect(!problems.contains(Self.searchFilterProblem))
        }
    }

    /// The codes of the mutations are the codes of the contract.
    @Test func theCodesAreTheCodesOfTheContract() {
        #expect(
            SkillsGraphError.codes
                == [
                    "SKILL_EXISTS", "SKILL_READ_ONLY", "INVALID_SKILL", "SCRIPT_REFUSED", CatalogTags.Code.invalidTags,
                    CatalogTags.Code.fileFailed, CatalogTags.Code.uneditableFile,
                ])
    }

    // MARK: - The reads

    /// `list skills` and the query `skills` give the same skills, with and
    /// with no filter.
    @Test(arguments: [nil, filterText, missingSkillID])
    func theListsAreEqual(filter: String?) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call(op: "list skills", filter.map { ["filter": $0] } ?? [:])
        let data = try #require(
            try await fixture.run("{ skills\(filter.map { "(filter: \"\($0)\")" } ?? "") { items { id } } }").data)
        let page = try #require(data["skills"] as? [String: Any])
        let skills = try #require(page["items"] as? [[String: Any]])

        #expect(SkillLineReader.ids(in: answer) == skills.compactMap { $0["id"] as? String })
    }

    /// The filter gives only the skill that matches.
    @Test func theFilterGivesTheSkillThatMatches() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call(op: "list skills", ["filter": Self.filterText])

        #expect(SkillLineReader.ids(in: answer) == [Self.otherSkillID])
    }

    /// The page of the query `skills` has `unknownKeys` (Extras K2): an empty
    /// first page of a filter names the keys that no skill has, and a page with
    /// items gives none.
    @Test func theSkillsPageGivesTheUnknownKeysOfTheFilter() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let empty = try await fixture.run(#"{ skills(filter: "nokey:x") { items { id } unknownKeys } }"#)
        let full = try await fixture.run(#"{ skills(filter: "\#(Self.filterText)") { items { id } unknownKeys } }"#)

        let emptyPage = try #require(empty.data?["skills"] as? [String: Any])
        let fullPage = try #require(full.data?["skills"] as? [String: Any])
        #expect((emptyPage["items"] as? [Any])?.isEmpty == true)
        #expect(emptyPage["unknownKeys"] as? [String] == ["nokey"])
        #expect(fullPage["unknownKeys"] as? [String] == [])
    }

    /// `show skills` with no `id` gives the list.
    @Test(arguments: ["show skills", "get skills", "show skill"])
    func showWithNoIDGivesTheList(op: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(try await fixture.call(op: op) == (try await fixture.call(op: "list skills")))
    }

    /// `show skill` and the query `skill` give the same fields.
    @Test func theShownSkillsAreEqual() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call(op: "show skill", ["id": Self.skillID])
        let data = try #require(
            try await fixture.run(
                "{ skill(id: \"\(Self.skillID)\") { id name description path layer { name root } enabled body } }"
            ).data)
        let skill = try #require(data["skill"] as? [String: Any])
        let layer = try #require(skill["layer"] as? [String: Any])
        let field = { (name: String) in skill[name] as? String ?? "" }
        let layerName = (layer["name"] as? String ?? "").lowercased()

        #expect(
            answer == """
                id: \(field("id"))
                name: \(field("name"))
                description: \(field("description"))
                path: \(field("path"))
                layer: \(layerName) (\(layer["root"] as? String ?? ""))
                enabled: \(skill["enabled"] as? Bool ?? false)
                diagnostics: none

                \(field("body"))
                """)
    }

    /// For an unknown id, `show skill` gives `NOT_FOUND` and the query gives
    /// null. The contract permits this difference.
    @Test func anUnknownIDGivesNotFoundInTheToolAndNullInTheQuery() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call(op: "show skill", ["id": Self.missingSkillID])
        let reply = try await fixture.run("{ skill(id: \"\(Self.missingSkillID)\") { id } }")

        #expect(answer.hasPrefix("NOT_FOUND: "))
        #expect(reply.data?["skill"] is NSNull && reply.codes.isEmpty)
    }

    /// `list diagnostics` and the query `diagnostics` give the same findings.
    @Test func theDiagnosticsAreEqual() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("---\nname: [unterminated\n---\nBody.\n", id: Self.brokenSkillID)

        let answer = try await fixture.call(op: "list diagnostics")
        let diagnostics = try await fixture.run("{ diagnostics { items { code severity id path message } } }")
            .items(at: "diagnostics")
        let lines = diagnostics.map { diagnostic in
            let field = { (name: String) in diagnostic[name] as? String ?? "" }
            return "- \(field("severity")) \(field("code")) `\(field("id"))` (`\(field("path"))`): \(field("message"))"
        }

        #expect(!lines.isEmpty && answer == lines.joined(separator: "\n"))
    }

    // MARK: - The writes

    /// One write, as a call of the tool and as a mutation of the endpoint.
    struct Write: Sendable, CustomTestStringConvertible {
        /// The op of the tool.
        let op: String

        /// The text fields of the call.
        let fields: [String: String]

        /// The `enabled` field of the call, or `nil`.
        var enabled: Bool?

        /// The `tags` field of the call, or `nil`.
        var tags: [String]?

        /// The mutation of the endpoint.
        let mutation: String

        /// The fields of the `input`, in GraphQL.
        let input: String

        /// The name of the case.
        var testDescription: String { "\(op) \(input)" }
    }

    /// The writes: each operation, and each way to give the fields.
    private static let writes = [
        Write(
            op: "add skill", fields: ["id": newSkillID, "description": "Says hi.", "body": "Say hi."],
            mutation: "addSkill", input: #"id: "fresh", description: "Says hi.", body: "Say hi.""#),
        Write(
            op: "add skill", fields: ["id": newSkillID, "description": "Says hi."], enabled: false,
            mutation: "addSkill", input: #"id: "fresh", description: "Says hi.", enabled: false"#),
        Write(
            op: "add skill", fields: ["id": newSkillID, "description": "Says hi."], enabled: true,
            mutation: "addSkill", input: #"id: "fresh", description: "Says hi.", enabled: true"#),
        Write(
            op: "add skill",
            fields: ["id": newSkillID, "content": "---\nname: fresh\ndescription: Says hi.\n---\nSay hi.\n"],
            mutation: "addSkill",
            input: #"id: "fresh", content: "---\nname: fresh\ndescription: Says hi.\n---\nSay hi.\n""#),
        Write(
            op: "edit skill", fields: ["id": skillID, "description": "Says hi.", "body": "Say hi."],
            mutation: "updateSkill", input: #"id: "mine", description: "Says hi.", body: "Say hi.""#),
        Write(
            op: "edit skill", fields: ["id": skillID, "path": "notes.md", "content": "A note."],
            mutation: "updateSkill", input: #"id: "mine", path: "notes.md", content: "A note.""#),
        Write(
            op: "trash skill", fields: ["id": skillID], mutation: "trashSkill", input: #"id: "mine""#),
        Write(
            op: "remove skill", fields: ["id": skillID], mutation: "removeSkill", input: #"id: "mine""#),
        Write(
            op: "disable skill", fields: ["id": skillID], mutation: "updateSkill",
            input: #"id: "mine", enabled: false"#),
        Write(
            op: "enable skill", fields: ["id": skillID], mutation: "updateSkill", input: #"id: "mine", enabled: true"#),
        Write(
            op: "tag skill", fields: ["id": skillID], tags: ["Bug Fix", "review"], mutation: "updateSkill",
            input: #"id: "mine", addTags: ["Bug Fix", "review"]"#),
    ]

    /// A write of the tool and the same write of the endpoint leave the same
    /// files.
    @Test(arguments: writes)
    func theWritesLeaveTheSameFiles(write: Write) async throws {
        let (toolSide, endpointSide) = (try Fixture(), try Fixture())
        defer {
            toolSide.remove()
            endpointSide.remove()
        }
        let before = try toolSide.files()

        _ = try await toolSide.call(op: write.op, write.fields, enabled: write.enabled, tags: write.tags)
        let reply = try await endpointSide.run("mutation { \(write.mutation)(input: { \(write.input) }) { id } }")

        #expect(reply.codes.isEmpty)
        #expect(try toolSide.files() != before)
        #expect(try toolSide.files() == endpointSide.files())
    }

    /// `untag skill` of the tool and `removeTags` of `updateSkill` leave the
    /// same files. Each side first gets the same tags from `tag skill`, thus
    /// the removal changes the file.
    @Test func theRemovalOfATagLeavesTheSameFiles() async throws {
        let (toolSide, endpointSide) = (try Fixture(), try Fixture())
        defer {
            toolSide.remove()
            endpointSide.remove()
        }
        let tags = ["Bug Fix", "review"]
        for side in [toolSide, endpointSide] {
            _ = try await side.call(op: "tag skill", ["id": Self.skillID], tags: tags)
        }
        let before = try toolSide.files()

        _ = try await toolSide.call(op: "untag skill", ["id": Self.skillID], tags: ["bug-fix"])
        let reply = try await endpointSide.run(
            #"mutation { updateSkill(input: { id: "mine", removeTags: ["bug-fix"] }) { id } }"#)

        #expect(reply.codes.isEmpty)
        #expect(try toolSide.files() != before)
        #expect(try toolSide.files() == endpointSide.files())
    }

    /// An add with `enabled` false makes a skill that is off.
    @Test func anAddWithEnabledFalseMakesASkillThatIsOff() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.call(op: "add skill", ["id": Self.newSkillID, "description": "Says hi."], enabled: false)

        #expect(fixture.registry.records().first { $0.id == Self.newSkillID }?.isEnabled == false)
    }

    /// An add with `content` and `enabled` writes nothing on the two sides.
    @Test func anAddWithContentAndEnabledWritesNothing() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = try fixture.files()
        let content = "---\nname: fresh\ndescription: Says hi.\n---\n"

        let answer = try await fixture.call(
            op: "add skill", ["id": Self.newSkillID, "content": content], enabled: false)
        let reply = try await fixture.run(
            #"mutation { addSkill(input: { id: "fresh", content: "Say hi.", enabled: false }) { id } }"#)

        #expect(answer.contains("Give `content`, or give the separate fields"))
        #expect(reply.codes == ["INVALID_SKILL"])
        #expect(try fixture.files() == before)
    }

    // MARK: - Fixture

    /// A user layer with two skills, and the tool and the endpoint over it.
    private struct Fixture {
        /// The root of the user layer.
        private let root: URL

        /// The registry over the layer.
        let registry: SkillsRegistry

        /// The tool under test.
        let tool: SkillsCatalogTool

        /// The endpoint under test.
        let graph: SkillsGraph

        /// Writes the skills, and makes the registry, the tool and the
        /// endpoint.
        ///
        /// - Throws: Whatever a file write or an assembly throws.
        init() throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            registry = SkillsRegistry(layers: [DotfolderStack.Layer(source: .user, root: root)], mode: .open)
            tool = try SkillsTool.make(context: ResourceTestSupport.makeContext(registry: registry))
            graph = try SkillsGraph(registry: registry)
            for (id, description) in [(skillID, "Greets a person."), (otherSkillID, "Says goodbye.")] {
                try write("---\nname: \(id)\ndescription: \(description)\n---\nSay it.\n", id: id)
            }
        }

        /// Writes the `SKILL.md` of a skill, and reloads the registry.
        ///
        /// - Parameters:
        ///   - text: The text of the file.
        ///   - id: The id of the skill.
        /// - Throws: Whatever the file write throws.
        func write(_ text: String, id: String) throws {
            _ = try LayerFixtureSupport.writeTextFile(text, at: "\(id)/\(SkillDiscovery.skillFileName)", in: root)
            registry.reload()
        }

        /// Calls one operation of the tool.
        ///
        /// - Parameters:
        ///   - op: The op string.
        ///   - fields: The text fields of the call.
        ///   - enabled: The `enabled` field, or `nil`.
        ///   - tags: The `tags` field, or `nil`.
        /// - Returns: The answer.
        /// - Throws: An error of the tool.
        func call(
            op: String, _ fields: [String: String] = [:], enabled: Bool? = nil, tags: [String]? = nil
        ) async throws -> String {
            var properties: [(String, any ConvertibleToGeneratedContent)] = [("op", op)]
            properties += fields.map { ($0.key, $0.value) }
            if let enabled { properties.append(("enabled", enabled)) }
            if let tags { properties.append(("tags", tags)) }
            return try await tool.call(
                arguments: GeneratedContent(properties: properties, uniquingKeysWith: { _, new in new }))
        }

        /// Runs one document on the endpoint.
        ///
        /// - Parameter document: The document.
        /// - Returns: The parsed response.
        /// - Throws: An error of the endpoint.
        func run(_ document: String) async throws -> GraphQLTestSupport.Reply {
            try await GraphQLTestSupport.reply(to: document, of: graph, viewer: nil)
        }

        /// Reads each file of the layer.
        ///
        /// Each trash makes a new trash id, thus a path in the Trash has its
        /// trash id masked: the tool and the endpoint then leave the same
        /// paths.
        ///
        /// - Returns: The text of each file, by its path in the layer.
        /// - Throws: Whatever a read throws.
        func files() throws -> [String: String] {
            let paths = try FileManager.default.subpathsOfDirectory(atPath: root.path)
            return try paths.reduce(into: [:]) { files, path in
                let url = root.appendingPathComponent(path)
                guard !url.hasDirectoryPath, (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
                else { return }
                files[TrashTestSupport.maskingTrashIDs(in: path)] = try String(contentsOf: url, encoding: .utf8)
            }
        }

        /// Deletes the layer.
        func remove() {
            LayerFixtureSupport.removeDirectories([root])
        }
    }
}
