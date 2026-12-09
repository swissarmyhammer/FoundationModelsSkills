import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The `skills` tool and the `skills` endpoint agree with the catalog contract
/// for the noun `skill` (D250, D251): the checks of Extras, and the catalog
/// operations of the endpoint. The catalog operations but `search skills` are
/// in the GraphQL group `skills` only, thus their tests read the endpoint.
struct SkillCatalogConformanceTests {
    /// The skill of the user layer of each fixture.
    private static let skillID = "mine"

    /// A second skill of the user layer.
    private static let otherSkillID = "other"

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

    /// The group check of Extras finds no problem in the group `skills` and
    /// the tool. It runs beside the old check until step 4 of the move.
    @Test func theGroupAndTheToolConform() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let problems = await GraphQLCatalogGroupConformance.problems(
            group: fixture.graph.catalogGroup, tool: fixture.tool, noun: .skill, columns: SkillsGraph.catalogColumns)

        #expect(problems == [])
    }

    /// The codes of the mutations are the codes of the contract.
    @Test func theCodesAreTheCodesOfTheContract() {
        #expect(
            SkillsGraphError.codes
                == [
                    "SKILL_EXISTS", "SKILL_READ_ONLY", "INVALID_SKILL", "SCRIPT_REFUSED", CatalogTags.Code.invalidTags,
                    CatalogTags.Code.fileFailed, CatalogTags.Code.uneditableFile, "SKILLS_UNAVAILABLE",
                ])
    }

    // MARK: - The reads

    /// The query `skills` gives the skills that match the filter, and each
    /// skill with no filter. `list skills` is in the GraphQL group only.
    @Test(arguments: [
        (nil, [skillID, otherSkillID]), (filterText, [otherSkillID]), (missingSkillID, []),
    ] as [(String?, [String])])
    func theListGivesTheSkillsOfTheFilter(filter: String?, expected: [String]) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let skills = try await fixture.run("{ skills\(filter.map { "(filter: \"\($0)\")" } ?? "") { items { id } } }")
            .items(at: "skills")

        #expect(skills.compactMap { $0["id"] as? String } == expected)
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

    // MARK: - The writes

    /// One write: a mutation of the endpoint and its input.
    struct Write: Sendable, CustomTestStringConvertible {
        /// The mutation of the endpoint.
        let mutation: String

        /// The fields of the `input`, in GraphQL.
        let input: String

        /// The name of the case.
        var testDescription: String { "\(mutation) \(input)" }
    }

    /// The writes: each mutation, and each way to give the fields.
    private static let writes = [
        Write(mutation: "addSkill", input: #"id: "fresh", description: "Says hi.", body: "Say hi.""#),
        Write(mutation: "addSkill", input: #"id: "fresh", description: "Says hi.", enabled: false"#),
        Write(mutation: "addSkill", input: #"id: "fresh", description: "Says hi.", enabled: true"#),
        Write(
            mutation: "addSkill",
            input: #"id: "fresh", content: "---\nname: fresh\ndescription: Says hi.\n---\nSay hi.\n""#),
        Write(mutation: "updateSkill", input: #"id: "mine", description: "Says hi.", body: "Say hi.""#),
        Write(mutation: "updateSkill", input: #"id: "mine", path: "notes.md", content: "A note.""#),
        Write(mutation: "trashSkill", input: #"id: "mine""#),
        Write(mutation: "removeSkill", input: #"id: "mine""#),
        Write(mutation: "updateSkill", input: #"id: "mine", enabled: false"#),
        Write(mutation: "updateSkill", input: #"id: "mine", enabled: true"#),
        Write(mutation: "updateSkill", input: #"id: "mine", addTags: ["Bug Fix", "review"]"#),
    ]

    /// Each write of the endpoint gives no error and changes the files of the
    /// layer.
    @Test(arguments: writes)
    func eachWriteChangesTheFiles(write: Write) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = try fixture.files()

        let reply = try await fixture.run("mutation { \(write.mutation)(input: { \(write.input) }) { id } }")

        #expect(reply.codes.isEmpty)
        #expect(try fixture.files() != before)
    }

    /// `removeTags` of `updateSkill` takes a tag off the skill, in any
    /// spelling of the tag, and keeps the other tags.
    @Test func theRemovalOfATagKeepsTheOtherTags() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try await fixture.run(#"mutation { updateSkill(input: { id: "mine", addTags: ["Bug Fix", "review"] }) { id } }"#)
        let before = try fixture.files()

        let reply = try await fixture.run(
            #"mutation { updateSkill(input: { id: "mine", removeTags: ["bug-fix"] }) { tags } }"#)

        #expect(reply.codes.isEmpty)
        #expect(try fixture.files() != before)
        #expect((reply.data?["updateSkill"] as? [String: Any])?["tags"] as? [String] == ["review"])
    }

    /// An add with `enabled` false makes a skill that is off.
    @Test func anAddWithEnabledFalseMakesASkillThatIsOff() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.run(
            #"mutation { addSkill(input: { id: "fresh", description: "Says hi.", enabled: false }) { id } }"#)

        #expect(fixture.registry.records().first { $0.id == Self.newSkillID }?.isEnabled == false)
    }

    /// An add with `content` and `enabled` gives `INVALID_SKILL` and writes
    /// nothing.
    @Test func anAddWithContentAndEnabledWritesNothing() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = try fixture.files()

        let reply = try await fixture.run(
            #"mutation { addSkill(input: { id: "fresh", content: "Say hi.", enabled: false }) { id } }"#)

        #expect(reply.codes == ["INVALID_SKILL"])
        #expect(try fixture.files() == before)
    }

    // MARK: - Fixture

    /// A user layer with two skills, and the tool and the endpoint over it.
    /// The check of Extras reads the tool; each other test reads the
    /// endpoint.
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
