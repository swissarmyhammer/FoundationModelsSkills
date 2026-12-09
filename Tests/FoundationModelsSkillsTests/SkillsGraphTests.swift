import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsSkills

/// The `skills` GraphQL endpoint (SK-5) under the conventions of EXTRAS-9:
/// the flat root fields `skills` and `skill(id:)`, the refusal of a wrong
/// name with a correction, the skills that are off listed with
/// `enabled: false`, and the checks of rule 11 of the test kit.
///
/// Each test uses ``Fixture``: a temporary layer with one skill that is on
/// and one that is off, and an unwatched registry over it.
struct SkillsGraphTests {
    // MARK: - Constants

    /// The skill that is on.
    private static let onSkillID = "alpha"

    /// The skill that its `enabled` key turns off.
    private static let offSkillID = "bravo"

    /// An id that no skill has.
    private static let missingSkillID = "nosuchskill"

    /// The description of each fixture skill.
    private static let skillDescription = "Greets a person."

    /// The one parameter of each fixture skill.
    private static let parameterName = "person"

    /// The placeholder summary of ``parameterName``.
    private static let parameterSummary = "[person]"

    /// The code of an error of validation, for example of a wrong name.
    private static let validationFailedCode = GraphQLToolkitError.unknownName(correction: "").code

    /// The GraphQL name of the project layer.
    private static let projectSource = "PROJECT"

    /// The golden file of the schema, from the package root.
    private static let goldenFilePath = "Tests/Fixtures/skills.graphql"

    /// The selection of each field of a `Skill`.
    private static let skillFields = "id name description parameters layer { name } marketplace marketplaceId enabled"

    // MARK: - Rule 11

    /// The endpoint has the facts of a host and the response conventions of
    /// the toolkit, and obeys each rule of EXTRAS-9 with no exception: rule
    /// 9 too, the `changes` subscription and the root `cursor`. The endpoint
    /// gives the codes of `SkillsGraphError`, for rule 8.
    @Test func theEndpointConforms() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let problems = await GraphQLEndpointConformance.problems(
            of: fixture.graph, scope: .sessionFolder, codes: SkillsGraphError.codes, exceptions: [])

        #expect(problems.isEmpty)
    }

    /// The endpoint is `skills`, version `4`, of the session folder scope.
    @Test func theEndpointHasItsNameVersionAndScope() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(fixture.graph.name == "skills")
        #expect(fixture.graph.version == "4")
        #expect(fixture.graph.scope == .sessionFolder)
    }

    /// Each type, field, argument and enum value of the schema has a
    /// description, because a client learns the schema with introspection.
    @Test func eachPartOfTheSchemaHasADescription() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let undescribed = try GraphQLSchemaDescriptions.undescribed(in: buildSchema(source: fixture.graph.schema))

        #expect(undescribed.isEmpty)
    }

    /// The SDL schema is the schema in the golden file.
    @Test func theSchemaMatchesTheGoldenFile() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let goldenFile = FixtureLibrary.packageRoot().appendingPathComponent(Self.goldenFilePath)

        #expect(GraphQLSchemaGolden.problems(of: fixture.graph.schema, against: goldenFile).isEmpty)
    }

    /// The app edits skills in place (D190), thus the schema has the skill
    /// writes and the three mutations of the Trash, and the two work verbs
    /// `useSkill` and `runScript` (the fixture is in the open mode). The `marketplaces` endpoint has the
    /// marketplace mutations (D249).
    @Test func theSchemaHasOnlyTheSkillMutations() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let mutation = try #require(try buildSchema(source: fixture.graph.schema).mutationType)

        #expect(
            try mutation.fields().keys.sorted()
                == [
                    "addSkill", "emptyTrash", "restoreSkill", "runScript", "trashSkill", "updateSkill", "useSkill",
                ])
    }

    // MARK: - skills

    /// `skills` gives each field of a skill that is on.
    @Test func skillsGivesEachFieldOfASkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let skills = try await fixture.list("{ skills { items { \(Self.skillFields) } } }", at: "skills")
        let skill = try #require(skills.first)

        #expect(skill["id"] as? String == Self.onSkillID)
        #expect(skill["name"] as? String == Self.onSkillID)
        #expect(skill["description"] as? String == Self.skillDescription)
        #expect(skill["parameters"] as? [String] == [Self.parameterSummary])
        #expect((skill["layer"] as? [String: Any])?["name"] as? String == Self.projectSource)
        #expect(skill["marketplace"] is NSNull)
        #expect(skill["marketplaceId"] is NSNull)
        #expect(skill["enabled"] as? Bool == true)
    }

    /// `skills` lists a skill that is off too, with `enabled: false`.
    @Test func skillsListsADisabledSkillAsNotEnabled() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let skills = try await fixture.list("{ skills { items { id enabled } } }", at: "skills")

        #expect(skills.map { skill in skill["id"] as? String } == [Self.onSkillID, Self.offSkillID])
        #expect(skills.map { skill in skill["enabled"] as? Bool } == [true, false])
    }

    // MARK: - skill(id:)

    /// `skill(id:)` gives one skill, also one that is off.
    @Test func skillGivesOneSkillByItsID() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run("{ skill(id: \"\(Self.offSkillID)\") { id enabled } }")
        let skill = try #require(reply.data?["skill"] as? [String: Any])

        #expect(skill["id"] as? String == Self.offSkillID)
        #expect(skill["enabled"] as? Bool == false)
    }

    /// `skill(id:)` of an id that no skill has is `null`, and no error.
    @Test func skillOfAMissingIDIsNull() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run("{ skill(id: \"\(Self.missingSkillID)\") { id } }")

        #expect(reply.errors.isEmpty)
        #expect(reply.data?["skill"] is NSNull)
    }

    /// `skill(name:)` fails validation: the endpoint rewrites no name. The
    /// correction names the real argument `id`, from the name hint of the
    /// endpoint, because `name` is too far from `id` by spelling.
    @Test func skillOfNameIsRefusedWithACorrectionThatNamesID() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await GraphQLTestSupport.reply(
            to: "{ skill(name: \"\(Self.onSkillID)\") { id } }", of: fixture.graph, viewer: nil)

        #expect(Set(reply.codes) == [Self.validationFailedCode])
        #expect(
            reply.corrections == [
                #"Query.skill has no argument "name". Did you mean "id"? The arguments of Query.skill are: id."#
            ])
    }

    // MARK: - Fixtures

    /// One parsed GraphQL response.
    private struct Reply {
        /// The `data` object, or `nil` when the response has none.
        let data: [String: Any]?

        /// The `errors` list.
        let errors: [[String: Any]]

        /// Reads a response.
        ///
        /// - Parameter json: The JSON text of the response.
        /// - Throws: An error when the text is not JSON, or a failure of
        ///   `#require` when it is not an object.
        init(json: String) throws {
            let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
            data = object["data"] as? [String: Any]
            errors = object["errors"] as? [[String: Any]] ?? []
        }
    }

    /// A temporary layer with ``onSkillID`` and ``offSkillID``, an unwatched
    /// registry over it, and the endpoint over that registry.
    ///
    /// A fake marketplace provider with no layer backs the registry.
    private struct Fixture {
        /// The temporary layer root.
        let root: URL

        /// The provider of the marketplace layers of the registry: none.
        let provider = FakeMarketplaceProvider(layers: [])

        /// The endpoint under test.
        let graph: SkillsGraph

        /// Writes the two skills into a new root, and builds the endpoint.
        ///
        /// - Throws: Whatever the directory, a file write, or the schema
        ///   builder throws.
        init() throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            try Self.writeSkill(id: SkillsGraphTests.onSkillID, extraFrontmatter: "", in: root)
            try Self.writeSkill(id: SkillsGraphTests.offSkillID, extraFrontmatter: "enabled: false\n", in: root)
            graph = try SkillsGraph(registry: provider.makeRegistry(projectRoot: root))
        }

        /// Runs one document with no viewer.
        ///
        /// - Parameter query: The document.
        /// - Returns: The parsed response.
        /// - Throws: An error of the endpoint, or of the parse.
        func run(_ query: String) async throws -> Reply {
            try Reply(json: await graph.execute(query: query, variables: [:], operationName: nil, viewer: nil))
        }

        /// Runs one document that must give a page, with no error.
        ///
        /// - Parameters:
        ///   - query: The document.
        ///   - key: The key of the page in `data`.
        /// - Returns: The objects of the `items` of the page.
        /// - Throws: An error of the endpoint, or a failure of `#require`.
        func list(_ query: String, at key: String) async throws -> [[String: Any]] {
            let reply = try await run(query)
            #expect(reply.errors.isEmpty)
            let page = try #require(reply.data?[key] as? [String: Any])
            return try #require(page["items"] as? [[String: Any]])
        }

        /// Deletes the temporary root.
        func remove() {
            try? FileManager.default.removeItem(at: root)
        }

        /// Writes one fixture skill with the shared description and
        /// parameter.
        ///
        /// - Parameters:
        ///   - id: The skill id.
        ///   - extraFrontmatter: More frontmatter lines, each ending in a
        ///     newline.
        ///   - directory: The layer root.
        /// - Throws: Whatever the directory or the file write throws.
        private static func writeSkill(id: String, extraFrontmatter: String, in directory: URL) throws {
            let text =
                "---\nname: \(id)\ndescription: \(SkillsGraphTests.skillDescription)\n"
                + "arguments: \(SkillsGraphTests.parameterName)\n\(extraFrontmatter)---\nHello $\(SkillsGraphTests.parameterName).\n"
            _ = try LayerFixtureSupport.writeTextFile(text, at: "\(id)/\(SkillDiscovery.skillFileName)", in: directory)
        }
    }
}
