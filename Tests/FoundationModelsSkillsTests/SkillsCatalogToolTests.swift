import Foundation
import FoundationModels
import FoundationModelsSkills
import Operations
import Testing

/// Tests for the catalog that the `skills` tool shows the model: the tool
/// description, the plain `id` field of the fused schema, and the texts of
/// the operations.
///
/// A model sees only the name, the description, and the schema of a tool
/// before it plans. These cases show that the description carries the
/// visible skills, and that no model-hidden skill gets into it. The `id`
/// field is a plain string, thus a skill that a reload adds can be loaded in
/// the same session.
struct SkillsCatalogToolTests {
    // MARK: - Constants

    /// The fixture skill that carries `disable-model-invocation: true`, thus
    /// the default visibility predicate must hide it.
    private static let modelHiddenSkillID = "deploy"

    /// The fixed text at the start of the description, word for word from
    /// the card: what a skill is, the rule to load each skill that helps
    /// with the task, and how to read a file of a skill.
    private static let fixedSentences =
        "Skills are procedures for kinds of work. Each one tells you how to do the work and which tools to use.\n"
        + "Read the skills below before you start. If a skill helps with any part of your task, "
        + #"load it now: call this tool with {"op": "use", "id": "<id>"}. "#
        + "Load each skill that helps. More than one can apply. "
        + "The answer is the text of the skill. Do the work the way it says. "
        + "Read this list again when the work changes.\n"
        + "A skill can have files, such as references/guide.md. "
        + #"To read one, call the `skills` tool with {"op": "read resource", "id": "<id>", "#
        + #""path": "<path relative to the skill>"}. "#
        + "The answer of `use` lists the files of the skill."

    /// The line the description gives when no skill is visible.
    private static let noSkillsLine = "No skills are installed now."

    /// The name of the fused schema field that holds a skill id.
    private static let idFieldName = "id"

    /// The JSON schema type name of a plain string field.
    private static let stringTypeName = "string"

    /// The skill in the root when the tool is made.
    private static let skillBeforeReload = "alpha"

    /// The skill that a reload adds after the tool is made.
    private static let skillAddedByReload = "bravo"

    // MARK: - The description

    @Test func theDescriptionListsEachVisibleSkillWithItsDescriptionAndNoHiddenOne() async throws {
        let registry = Self.makeFixtureRegistry()
        let visible = registry.metadata().filter(\.isModelVisible)

        let tool = try await SkillsTool.make(registry: registry)

        #expect(tool.description.hasPrefix(Self.fixedSentences))
        for entry in visible {
            #expect(tool.description.contains("- \(entry.id): \(entry.description)"))
        }
        #expect(!tool.description.contains("- \(Self.modelHiddenSkillID)"))
    }

    @Test func theCatalogCharacterLimitReachesTheDescription() async throws {
        let registry = Self.makeFixtureRegistry()
        let visibleIDs = registry.metadata().filter(\.isModelVisible).map(\.id)
        let idLineLength = visibleIDs.joined(separator: ", ").count

        let tool = try await SkillsTool.make(registry: registry, catalogCharacterLimit: idLineLength)

        #expect(tool.description.hasSuffix("\n\n" + visibleIDs.joined(separator: ", ")))
    }

    // MARK: - The id field

    @Test func theIDFieldOfTheSchemaIsAPlainStringForAFullCatalog() async throws {
        let registry = Self.makeFixtureRegistry()
        #expect(!registry.metadata().filter(\.isModelVisible).isEmpty, "the catalog must hold a visible skill")

        let tool = try await SkillsTool.make(registry: registry)
        let idProperty = try Self.property(named: Self.idFieldName, in: tool.parameters)

        #expect(idProperty["enum"] == nil, "a fixed enum would refuse a skill that a reload adds")
        #expect(idProperty["type"] as? String == Self.stringTypeName)
        #expect(
            idProperty["description"] as? String
                == "The id of the skill, which is the name of its folder.")
    }

    // MARK: - A skill that a reload adds

    @Test func aSkillThatAReloadAddsAfterTheToolIsMadeLoadsThroughTheTool() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ReloadTestSupport.writeSkillFile(id: Self.skillBeforeReload, in: root)
        let registry = SkillsRegistry(roots: [root], mode: .open, watch: .none)
        let tool = try await SkillsTool.make(registry: registry)

        try ReloadTestSupport.writeSkillFile(id: Self.skillAddedByReload, in: root)
        // `reload()` rebuilds the catalog before it returns: the same rebuild
        // as a batch of the folder watch, with no wait for a time.
        registry.reload()
        let idProperty = try Self.property(named: Self.idFieldName, in: tool.parameters)
        let answer = try await tool.call(
            arguments: GeneratedContent(properties: ["op": "use skill", "id": Self.skillAddedByReload]))

        #expect((idProperty["enum"] as? [String])?.contains(Self.skillAddedByReload) ?? true)
        #expect(answer == (try await registry.call(id: Self.skillAddedByReload)))
    }

    @Test func theSchemaKeepsTheOpEnumAndEveryField() async throws {
        let tool = try await SkillsTool.make(registry: Self.makeFixtureRegistry())

        let properties = try Self.properties(in: tool.parameters)
        let opProperty = try Self.property(named: OperationKeys.opFieldName, in: tool.parameters)
        let fieldNames = Set(tool.operationTool.modelOperations.flatMap { $0.parameters.map(\.name) })

        // The op choices are the model form (Extras 99f06b8): the verb alone
        // for the noun of the tool, and the verb and the noun for another noun.
        #expect(
            opProperty["enum"] as? [String]
                == ModelOperationName.of(descriptors: tool.modelOperationDescriptors, inTool: ListSkill.noun).map(\.op))
        #expect(Set(properties.keys) == fieldNames.union([OperationKeys.opFieldName]))
    }

    /// Each op that an answer of the tool names is an `op` choice of the
    /// schema. A model with constrained output can send only a choice, thus
    /// an answer that names another form asks for a call the model cannot
    /// make.
    @Test func eachOpThatAnAnswerNamesIsAnOpChoice() async throws {
        let registry = Self.makeFixtureRegistry()
        let tool = try await SkillsTool.make(registry: registry, model: ScriptedLanguageModel(Self.selectedIDsAnswer))
        let opProperty = try Self.property(named: OperationKeys.opFieldName, in: tool.parameters)
        let choices = Set(try #require(opProperty["enum"] as? [String]))

        var answers: [String] = []
        for arguments in Self.callsThatNameAnOp {
            answers.append(try await tool.call(arguments: arguments))
        }
        let namedOps = Set(try answers.flatMap(Self.namedOps(in:)))

        try #require(!namedOps.isEmpty)
        #expect(namedOps.subtracting(choices) == [])
    }

    /// The description has the guidance lines of the group `skills`
    /// (Extras `toolGuidance`): the group, the operations that a model
    /// reaches only through GraphQL, and one example. They are generated, not
    /// written by hand.
    @Test func theDescriptionHasTheGuidanceOfTheGroup() async throws {
        let tool = try await SkillsTool.make(registry: Self.makeFixtureRegistry())
        let group = try #require(tool.graphQLGroups.first)

        let guidance = group.toolGuidance(operations: tool.operationDescriptors)

        #expect(!guidance.isEmpty)
        #expect(tool.description.contains(guidance.joined(separator: "\n")))
    }

    // MARK: - No visible skill

    @Test func withNoVisibleSkillTheToolStandsWithThePlainIDAndTheNoSkillsLine() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let tool = try await SkillsTool.make(registry: SkillsRegistry(roots: [root], mode: .open, watch: .none))
        let idProperty = try Self.property(named: Self.idFieldName, in: tool.parameters)

        #expect(tool.description.hasSuffix(Self.noSkillsLine))
        #expect(idProperty["enum"] == nil)
        #expect(idProperty["type"] as? String == Self.stringTypeName)
    }

    // MARK: - The tool still works

    @Test func theToolDispatchesAUseCallForAVisibleID() async throws {
        let registry = Self.makeFixtureRegistry()
        let tool = try await SkillsTool.make(registry: registry)

        let answer = try await tool.call(arguments: GeneratedContent(properties: ["op": "use skill", "id": "lint"]))

        #expect(answer == (try await registry.call(id: "lint")))
    }

    // MARK: - The operation texts

    @Test func theOperationTextsSayWhatTheModelGets() async throws {
        let tool = try await SkillsTool.make(registry: Self.makeFixtureRegistry())
        let descriptions = Dictionary(uniqueKeysWithValues: tool.operations.map { ($0.opString, $0.description) })

        #expect(
            descriptions["use skill"]
                == "Load the instructions of a skill, and run the shell commands that the skill text has. "
                + "Follow the instructions.")
        #expect(
            descriptions["search skills"]
                == "Find the skills for the kind of work that you will do next, for example explore code, "
                + "find callers, or run tests. Search by the kind of work, not by the topic of the task.")
        #expect(descriptions["list skills"] == "List each skill with its description.")
    }

    // MARK: - Fixtures

    /// The answer of the selection double: the ids it chooses for each
    /// search.
    private static let selectedIDsAnswer = #"{"ids":["lint","commit"]}"#

    /// The query of the search call. The selection double gives the same ids
    /// for each query.
    private static let anyQuery = "check my code before I commit"

    /// The fixture skill that has files and scripts, thus its `use` answer
    /// names the call that reads a file and the call that runs a script.
    private static let skillWithFilesID = "release-notes"

    /// A skill id that no fixture skill has, thus the call gives the
    /// NOT_FOUND corrective with the search call.
    private static let unknownSkillID = "no-such-skill"

    /// The page size of the second search call: one skill, thus the search
    /// has more than one page and the answer names the call of the next
    /// page.
    private static let onePage = 1

    /// The calls of the tool operations whose answers name an op: a search,
    /// a search with more than one page, a use, a list of resources, and a
    /// use of an unknown id.
    private static var callsThatNameAnOp: [GeneratedContent] {
        [
            GeneratedContent(properties: ["op": "search", "query": anyQuery]),
            GeneratedContent(properties: ["op": "search", "query": anyQuery, "limit": onePage]),
            GeneratedContent(properties: ["op": "use", "id": skillWithFilesID]),
            GeneratedContent(properties: ["op": "list resource", "id": skillWithFilesID]),
            GeneratedContent(properties: ["op": "use", "id": unknownSkillID]),
        ]
    }

    /// The patterns that find the op that a text names: the `op` field of a
    /// call that the text shows, such as `{"op": "use", "id": "lint"}`, and
    /// the op of a sentence that tells the model to call one, such as `call
    /// list with this cursor` or ``call `read resource` again``.
    private static let namedOpPatterns = [
        #""op": "([^"]+)""#,
        #"[Cc]all `?([a-z]+(?: [a-z]+)?)`? (?:with|again)"#,
    ]

    /// Gives each op that `answer` names. A JSON answer escapes the quotes
    /// of a call in a string, thus the quotes are unescaped first.
    ///
    /// - Parameter answer: The answer of one call of the tool.
    /// - Returns: The ops, pattern by pattern, in the order of the answer.
    /// - Throws: The error of a pattern that does not compile.
    private static func namedOps(in answer: String) throws -> [String] {
        let text = answer.replacingOccurrences(of: #"\""#, with: #"""#)
        let range = NSRange(text.startIndex..., in: text)
        return try namedOpPatterns.flatMap { pattern in
            try NSRegularExpression(pattern: pattern).matches(in: text, range: range).compactMap { match in
                Range(match.range(at: 1), in: text).map { String(text[$0]) }
            }
        }
    }

    /// Builds a registry over the `Examples/skill-library` fixture stack.
    ///
    /// - Returns: The registry the cases hand to a factory.
    private static func makeFixtureRegistry() -> SkillsRegistry {
        SkillsRegistry(stack: FixtureLibrary.stack(), mode: .open, watch: .none)
    }

    /// Reads the top-level properties of `schema` from its JSON form.
    ///
    /// - Parameter schema: The fused schema of the tool.
    /// - Returns: Each property schema, by name.
    /// - Throws: An encode error, or a `#require` failure when the JSON has
    ///   no `properties` object.
    private static func properties(in schema: GenerationSchema) throws -> [String: Any] {
        let data = try JSONEncoder().encode(schema)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(root["properties"] as? [String: Any])
    }

    /// Reads one property schema of `schema`.
    ///
    /// - Parameters:
    ///   - name: The property name.
    ///   - schema: The fused schema of the tool.
    /// - Returns: The JSON object of the property.
    /// - Throws: A `#require` failure when the schema has no such property.
    private static func property(named name: String, in schema: GenerationSchema) throws -> [String: Any] {
        try #require(try properties(in: schema)[name] as? [String: Any])
    }
}
