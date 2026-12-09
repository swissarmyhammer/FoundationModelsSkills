import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// Tests for the writes of a skill: `addSkill`, `updateSkill`, `trashSkill`,
/// `restoreSkill` and `emptyTrash` of the `skills` endpoint, each with the
/// `layer` option. The write operations are in the GraphQL group `skills`
/// only, thus each write goes through the endpoint of the tool, and `use
/// skill` reads the result through the tool.
///
/// The registry has a user layer and a project layer in temporary folders,
/// lowest precedence first. The test then reads the files on disk.
struct SkillWriteOperationsTests {
    // MARK: - Constants

    /// The name of the skill that a test writes. `WriteFixture` reads it
    /// too, thus it is `fileprivate`.
    fileprivate static let skillName = "new-skill"

    /// The file name of the skill file.
    private static let skillFileName = "SKILL.md"

    /// The path of a file of a skill that is not the skill file.
    private static let referencePath = "references/guide.md"

    /// The text of a file of a skill that is not the skill file.
    private static let referenceText = "Guide text.\n"

    /// A layer name that is not a layer of the endpoint.
    private static let badLayer = "GLOBAL"

    /// The exact guide text of the `layer` parameter of each write
    /// operation.
    private static let layerGuideText =
        "Optional. Where to write: user (the user folder, for all projects) or project "
        + "(the .skills folder of this project). With no layer, `add` writes user, `restore` and `empty trash` "
        + "read the Trash of each layer, and each other operation writes the highest of these layers that holds "
        + "the skill."

    /// The name of the `layer` parameter.
    private static let layerFieldName = "layer"

    /// The GraphQL name of the project layer.
    private static let projectLayer = "PROJECT"

    // MARK: - addSkill

    @Test func addSkillWithABadLayerWritesNothing() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }

        let response = try await fixture.response(to: Self.addDocument(layer: Self.badLayer))

        #expect(try GraphQLTestSupport.object(response)["errors"] != nil)
        #expect(fixture.allFiles().isEmpty)
    }

    @Test func useSkillAfterAddSkillGivesTheBodyOfTheNewSkill() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument())

        let answer = try await fixture.useSkill(Self.skillName)

        #expect(answer.contains(Self.body))
    }

    // MARK: - updateSkill

    @Test func updateSkillWithAPathAndTheProjectLayerWritesThatFileOfTheProjectLayer() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument(layer: Self.projectLayer))

        try await fixture.expectNoError(
            Self.updateDocument(path: Self.referencePath, content: Self.referenceText, layer: Self.projectLayer))

        #expect(try fixture.text(of: Self.referencePath, in: .project) == Self.referenceText)
    }

    @Test func updateSkillWithABadLayerWritesNothing() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument())

        let response = try await fixture.response(
            to: Self.updateDocument(path: Self.referencePath, content: Self.referenceText, layer: Self.badLayer))

        #expect(try GraphQLTestSupport.object(response)["errors"] != nil)
        #expect(!fixture.fileExists(Self.referencePath, in: .user))
    }

    @Test func updateSkillWithADescriptionKeepsTheBody() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument())

        try await fixture.expectNoError(
            GraphQLTestSupport.updateSkillDocument(id: Self.skillName, fields: "description: \"A new text.\""))

        let skill = try #require(fixture.registry.skillContents()[Self.skillName])
        #expect(skill.frontmatter.description == "A new text.")
        #expect(skill.body.contains(Self.body))
    }

    // MARK: - trashSkill

    @Test func trashSkillWithTheProjectLayerTakesTheFolderOutOfTheProjectLayer() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument(layer: Self.projectLayer))

        try await fixture.expectNoError(Self.trashDocument(layer: Self.projectLayer))

        #expect(!fixture.folderExists(in: .project))
    }

    @Test func trashSkillWithABadLayerKeepsTheFolder() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument())

        let reply = try await fixture.run(Self.trashDocument(layer: Self.badLayer))

        #expect(reply.codes == ["INVALID_SKILL"])
        #expect(fixture.folderExists(in: .user))
    }

    @Test func useSkillAfterTrashSkillGivesNoBody() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument())
        try await fixture.expectNoError(Self.trashDocument())

        let answer = try await fixture.useSkill(Self.skillName)

        #expect(!answer.contains(Self.body))
    }

    // MARK: - The filter is:trashed

    @Test func isTrashedGivesNoLiveSkill() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument())

        let items = try await fixture.run(#"{ skills(filter: "is:trashed") { items { id } } }"#).items(at: "skills")

        #expect(items.isEmpty)
    }

    @Test func notTrashedGivesTheLiveSkillOnly() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument())
        try await fixture.expectNoError(Self.trashDocument())
        try await fixture.expectNoError(Self.addDocument(layer: Self.projectLayer))

        let items = try await fixture.run(#"{ skills(filter: "not:trashed") { items { id trashID } } }"#)
            .items(at: "skills")

        #expect(items.map { $0["id"] as? String } == [Self.skillName])
        #expect(items.allSatisfy { $0["trashID"] is NSNull })
    }

    // MARK: - emptyTrash

    @Test func emptyTrashWithIDsAndALayerKeepsTheOtherTrashedSkills() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument())
        try await fixture.expectNoError(Self.trashDocument())
        try await fixture.expectNoError(Self.addDocument(layer: Self.projectLayer))
        try await fixture.expectNoError(Self.trashDocument(layer: Self.projectLayer))

        try await fixture.expectNoError(
            "mutation { emptyTrash(input: { ids: [\"\(Self.skillName)\"], layer: \"\(Self.projectLayer)\" }) { count } }")

        #expect(try fixture.trashed().map(\.layer) == [.user])
    }

    /// A payload of the tool with no `op` and only `ids` never empties the
    /// Trash: `empty trash` is not in the tool, and it is not inferable.
    @Test func aPayloadWithNoOpDoesNotEmptyTheTrash() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument())
        try await fixture.expectNoError(Self.trashDocument())

        let properties: [(String, any ConvertibleToGeneratedContent)] = [("ids", [Self.skillName])]
        _ = try await fixture.tool.call(
            arguments: GeneratedContent(properties: properties, uniquingKeysWith: { _, new in new }))

        #expect(try fixture.trashedNames() == [Self.skillName])
    }

    // MARK: - The layer of a write

    @Test func updateSkillWithNoLayerWritesTheOneLayerThatHoldsTheSkill() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument(layer: Self.projectLayer))

        try await fixture.expectNoError(Self.updateDocument(path: Self.referencePath, content: Self.referenceText))

        #expect(fixture.fileExists(Self.referencePath, in: .project))
    }

    @Test func updateSkillWithNoLayerWritesTheHighestLayerThatHoldsTheSkill() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument())
        try await fixture.expectNoError(Self.addDocument(layer: Self.projectLayer))

        try await fixture.expectNoError(Self.updateDocument(path: Self.referencePath, content: Self.referenceText))

        #expect(
            fixture.fileExists(Self.referencePath, in: .project) && !fixture.fileExists(Self.referencePath, in: .user))
    }

    @Test func trashSkillWithNoLayerMovesTheHighestCopyAndKeepsTheOther() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        try await fixture.expectNoError(Self.addDocument())
        try await fixture.expectNoError(Self.addDocument(layer: Self.projectLayer))

        try await fixture.expectNoError(Self.trashDocument())

        #expect(!fixture.folderExists(in: .project) && fixture.folderExists(in: .user))
    }

    /// A trash of a name that no layer holds has no next step, thus no
    /// correction.
    @Test func trashSkillWithNoLayerOfAMissingSkillGivesNotFoundWithNoCorrection() async throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(Self.trashDocument())

        #expect(reply.codes == ["NOT_FOUND"])
        #expect(reply.corrections.isEmpty)
    }

    // MARK: - The declarations

    @Test(arguments: ["add skill", "edit skill", "trash skill", "restore skill", "empty trash"])
    func eachWriteOperationDeclaresTheLayerParameterWithTheGuideText(op: String) throws {
        let fixture = try WriteFixture()
        defer { fixture.remove() }
        let operation = try #require(fixture.tool.operations.first { $0.opString == op })

        let layer = try #require(operation.parameters.first { $0.name == Self.layerFieldName })

        #expect(layer.description == Self.layerGuideText && !layer.required)
    }

    // MARK: - Helpers

    /// The body of the skill file that `markdown()` gives.
    private static let body = "Body text for \(skillName)."

    /// A valid skill file of `skillName`.
    ///
    /// - Returns: The text of the skill file.
    private static func markdown() -> String {
        ReloadTestSupport.skillFileContents(id: skillName)
    }

    /// The `addSkill` document of `skillName`, with the full text of its
    /// skill file.
    ///
    /// - Parameter layer: The GraphQL name of the layer, or `nil`.
    /// - Returns: The document.
    /// - Throws: An error of the encoder of the text.
    private static func addDocument(layer: String? = nil) throws -> String {
        try GraphQLTestSupport.addSkillDocument(id: skillName, content: markdown(), layer: layer)
    }

    /// The `updateSkill` document of `skillName`.
    ///
    /// - Parameters:
    ///   - path: The file of the skill.
    ///   - content: The full new text of the file.
    ///   - layer: The GraphQL name of the layer, or `nil`.
    /// - Returns: The document.
    /// - Throws: An error of the encoder of the text.
    private static func updateDocument(path: String, content: String, layer: String? = nil) throws -> String {
        GraphQLTestSupport.updateSkillDocument(
            id: skillName,
            fields: "path: \"\(path)\", content: \(try GraphQLTestSupport.literal(content))"
                + GraphQLTestSupport.layerField(layer))
    }

    /// The `trashSkill` document of `skillName`. The `layer` of a mutation of
    /// the Trash is a `String`.
    ///
    /// - Parameter layer: The name of the layer, or `nil`.
    /// - Returns: The document.
    private static func trashDocument(layer: String? = nil) -> String {
        "mutation { trashSkill(input: { id: \"\(skillName)\"\(layer.map { ", layer: \"\($0)\"" } ?? "") }) { id } }"
    }
}

/// A user layer and a project layer in temporary folders, a registry over
/// them, and the `skills` tool and its endpoint over that registry.
private struct WriteFixture {
    /// The source of each layer, lowest precedence first.
    private static let sources: [DotfolderStack.Source] = [.user, .project]

    /// The root of each layer, in the order of `sources`.
    let directories: [URL]

    /// The registry over the layers.
    let registry: SkillsRegistry

    /// The tool under test.
    let tool: SkillsCatalogTool

    /// Makes one temporary folder for each layer, a registry over them, and
    /// the tool.
    ///
    /// - Throws: Whatever `LayerFixtureSupport.makeLayerDirectories(count:)`
    ///   or `SkillsTool.make(context:)` throws.
    init() throws {
        directories = try LayerFixtureSupport.makeLayerDirectories(count: Self.sources.count)
        registry = SkillsRegistry(
            layers: zip(Self.sources, directories).map { DotfolderStack.Layer(source: $0, root: $1) }, mode: .open, watch: .none)
        tool = try SkillsTool.make(context: ResourceTestSupport.makeContext(registry: registry))
    }

    /// Removes each layer folder.
    func remove() {
        LayerFixtureSupport.removeDirectories(directories)
    }

    /// Each skill in the Trash of the layers, newest first.
    ///
    /// - Returns: The trashed skills.
    /// - Throws: A `TrashError` of the file system.
    func trashed() throws -> [TrashedSkill] {
        try SkillWriter(registry: registry).trashedSkills()
    }

    /// The name of each skill in the Trash of the layers, newest first.
    ///
    /// - Returns: The names.
    /// - Throws: A `TrashError` of the file system.
    func trashedNames() throws -> [String] {
        try trashed().map(\.name)
    }

    /// Runs one document on the endpoint of the tool as a person, and gives the JSON
    /// text of the response. A test that reads an error with no code reads
    /// this text.
    ///
    /// - Parameter document: The document.
    /// - Returns: The JSON text of the response.
    /// - Throws: An error of the endpoint.
    func response(to document: String) async throws -> String {
        try await GraphQLTestSupport.response(
            to: document, of: GraphQLTestSupport.endpoint(of: tool), viewer: GraphQLTestSupport.person)
    }

    /// Runs one document on the endpoint of the tool as a person: a write
    /// of a skill is person only.
    ///
    /// - Parameter document: The document.
    /// - Returns: The parsed response.
    /// - Throws: An error of the endpoint.
    func run(_ document: String) async throws -> GraphQLTestSupport.Reply {
        try await GraphQLTestSupport.reply(to: document, of: tool, viewer: GraphQLTestSupport.person)
    }

    /// Calls `use skill` of the tool.
    ///
    /// - Parameter id: The id of the skill.
    /// - Returns: The answer of the tool.
    /// - Throws: An error of the tool.
    func useSkill(_ id: String) async throws -> String {
        try await tool.call(arguments: GeneratedContent(properties: ["op": "use skill", "id": id]))
    }

    /// Runs one document on the endpoint of the tool, and expects no error.
    ///
    /// - Parameter document: The document.
    /// - Throws: An error of the endpoint.
    func expectNoError(_ document: String) async throws {
        let response = try await response(to: document)
        #expect(try GraphQLTestSupport.object(response)["errors"] == nil, "\(response)")
    }

    /// The folder of the test skill in the layer of `source`.
    ///
    /// - Parameter source: The source of the layer.
    /// - Returns: The URL of the folder.
    func folderURL(in source: DotfolderStack.Source) -> URL {
        let index = Self.sources.firstIndex(of: source) ?? Self.sources.startIndex
        return directories[index].appendingPathComponent(SkillWriteOperationsTests.skillName, isDirectory: true)
    }

    /// The file `path` of the test skill in the layer of `source`.
    ///
    /// - Parameters:
    ///   - path: The path of the file, relative to the skill folder.
    ///   - source: The source of the layer.
    /// - Returns: The URL of the file.
    func url(of path: String, in source: DotfolderStack.Source) -> URL {
        folderURL(in: source).appendingPathComponent(path)
    }

    /// Whether the file `path` of the test skill is in the layer of `source`.
    ///
    /// - Parameters:
    ///   - path: The path of the file, relative to the skill folder.
    ///   - source: The source of the layer.
    /// - Returns: `true` when the file exists.
    func fileExists(_ path: String, in source: DotfolderStack.Source) -> Bool {
        FileManager.default.fileExists(atPath: url(of: path, in: source).path)
    }

    /// Whether the folder of the test skill is in the layer of `source`.
    ///
    /// - Parameter source: The source of the layer.
    /// - Returns: `true` when the folder exists.
    func folderExists(in source: DotfolderStack.Source) -> Bool {
        FileManager.default.fileExists(atPath: folderURL(in: source).path)
    }

    /// The text of the file `path` of the test skill in the layer of
    /// `source`.
    ///
    /// - Parameters:
    ///   - path: The path of the file, relative to the skill folder.
    ///   - source: The source of the layer.
    /// - Returns: The text of the file.
    /// - Throws: Whatever `String(contentsOf:encoding:)` throws.
    func text(of path: String, in source: DotfolderStack.Source) throws -> String {
        try String(contentsOf: url(of: path, in: source), encoding: .utf8)
    }

    /// Every path below each layer root, sorted.
    ///
    /// - Returns: The sorted paths.
    func allFiles() -> [String] {
        directories.flatMap { FileManager.default.subpaths(atPath: $0.path) ?? [] }.sorted()
    }
}
