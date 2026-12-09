import Foundation
@testable import FoundationModelsSkills
import Testing

/// Tests for `SkillsToolDescription`, the text that the `skills` tool gives
/// the model as its description.
///
/// The text has fixed sentences and the guidance lines of the group
/// `skills`, then a list of the visible skills. The
/// list has no limit, unless the host gives one. With a limit, the text tries
/// four steps in order and stops at the first one that fits: (a) each skill
/// with its full description, (b) each description shortened to the longest
/// length that fits, (c) the ids only on
/// one line, and (d) as many ids as fit and a count of the others. Each case
/// below makes a catalog that stops at one step.
struct SkillsToolDescriptionTests {
    // MARK: - Constants

    /// A limit that each small catalog of these cases fits in.
    private static let generousLimit = 8_000

    /// The length of each long description in the limit cases.
    private static let longDescriptionLength = 300

    /// The number of skills in the case that stops at step (b).
    private static let fewSkillCount = 3

    /// A limit that holds the few skills with shortened descriptions, but
    /// not with their full descriptions.
    private static let shortenLimit = 700

    /// The number of skills in the case that stops at step (c).
    private static let manySkillCount = 20

    /// A limit that holds each id of the many skills on one line, but not a
    /// description of one word for each of them.
    private static let idOnlyLimit = 300

    /// The number of skills in the case that stops at step (d).
    private static let hugeSkillCount = 200

    /// A limit that cannot hold each id of the huge catalog.
    private static let dropLimit = 700

    /// The fixed sentence that tells the model that a skill can have files,
    /// and how to read one, word for word from the card.
    private static let filesSentence =
        "A skill can have files, such as references/guide.md. "
        + #"To read one, call the `skills` tool with {"op": "read resource", "id": "<id>", "#
        + #""path": "<path relative to the skill>"}. "#
        + "The answer of `use` lists the files of the skill."

    /// The guidance lines of a group, as the tool gets them from Extras
    /// (`GraphQLCatalogGroup.toolGuidance(operations:)`).
    private static let guidance = [
        "Skills are managed through GraphQL, in the group skills.",
        "Queries: list, show, diagnostics. Mutations: add, update.",
    ]

    /// The fixed sentences, the guidance lines and the blank line after them,
    /// word for word from the card.
    private static let header =
        "Skills are procedures for kinds of work. Each one tells you how to do the work and which tools to use.\n"
        + "Read the skills below before you start. If a skill helps with any part of your task, "
        + #"load it now: call this tool with {"op": "use", "id": "<id>"}. "#
        + "Load each skill that helps. More than one can apply. "
        + "The answer is the text of the skill. Do the work the way it says. "
        + "Read this list again when the work changes.\n"
        + filesSentence + "\n"
        + guidance.joined(separator: "\n") + "\n\n"

    /// The host guide of the operations, relative to the package root.
    private static let operationsPath = "docs/operations.md"

    /// How many times the host guide shows the files sentence: the one example
    /// of the tool description.
    private static let filesSentenceCountInOperations = 1

    /// One case for each of the four steps of the limit: the size of the
    /// catalog and the limit that stops the list at that step.
    private static let limitSteps = [
        (skillCount: fewSkillCount, characterLimit: generousLimit),
        (skillCount: fewSkillCount, characterLimit: shortenLimit),
        (skillCount: manySkillCount, characterLimit: idOnlyLimit),
        (skillCount: hugeSkillCount, characterLimit: dropLimit),
    ]

    /// The words of the step (d) note, after the count.
    private static let notListedNote = "more skills are not listed. Find them with `search`."

    // MARK: - (a) The full descriptions fit

    @Test func aCatalogThatFitsGivesTheFixedSentencesAndEachSkillWithItsDescription() {
        let catalog = [
            Self.skill(id: "explore", description: "Understand how code works before you change it."),
            Self.skill(id: "code-context", description: "Find symbols and their callers."),
        ]

        let text = SkillsToolDescription.make(
            catalog: catalog, characterLimit: Self.generousLimit, groupGuidance: Self.guidance)

        #expect(
            text == Self.header
                + "- explore: Understand how code works before you change it.\n"
                + "- code-context: Find symbols and their callers.")
    }

    @Test func aDescriptionOnManyLinesBecomesOneLine() {
        let catalog = [Self.skill(id: "explore", description: "Understand code.\n  Then change it.")]

        let text = SkillsToolDescription.make(
            catalog: catalog, characterLimit: Self.generousLimit, groupGuidance: Self.guidance)

        #expect(text.hasSuffix("- explore: Understand code. Then change it."))
    }

    // MARK: - No skill

    @Test func anEmptyCatalogGivesTheFirstSentenceTheGuidanceAndTheNoSkillsLine() {
        let text = SkillsToolDescription.make(
            catalog: [], characterLimit: Self.generousLimit, groupGuidance: Self.guidance)

        #expect(
            text == "Skills are procedures for kinds of work.\n" + Self.guidance.joined(separator: "\n")
                + "\nNo skills are installed now.")
    }

    // MARK: - (b) The descriptions shorten

    @Test func overTheLimitEachDescriptionShortensToTheLongestLengthThatFits() throws {
        let catalog = Self.longCatalog(count: Self.fewSkillCount)

        let text = SkillsToolDescription.make(
            catalog: catalog, characterLimit: Self.shortenLimit, groupGuidance: Self.guidance)

        let list = try Self.list(in: text)
        #expect(list.count <= Self.shortenLimit)
        let lines = list.split(separator: "\n")
        #expect(lines.count == catalog.count)
        for (line, entry) in zip(lines, catalog) {
            let prefix = "- \(entry.id): "
            #expect(line.hasPrefix(prefix))
            #expect(line.hasSuffix("…"), "a shortened description ends with an ellipsis")
        }
        let oneMoreWordOnEachLine = catalog.count * "word ".count
        #expect(list.count + oneMoreWordOnEachLine > Self.shortenLimit, "one more word on each line does not fit")
    }

    @Test func aDescriptionWithNoSpaceShortensInsideTheText() throws {
        let catalog = [Self.skill(id: "explore", description: String(repeating: "技", count: 50))]
        let shortened = "- explore: " + String(repeating: "技", count: 10) + "…"

        let text = SkillsToolDescription.make(
            catalog: catalog, characterLimit: shortened.count, groupGuidance: Self.guidance)

        #expect(try Self.list(in: text) == shortened)
    }

    // MARK: - No limit

    @Test func withNoLimitEachSkillOfAHugeCatalogShowsItsFullDescription() throws {
        let catalog = Self.longCatalog(count: Self.hugeSkillCount)

        let text = SkillsToolDescription.make(
            catalog: catalog, characterLimit: nil, groupGuidance: Self.guidance)

        #expect(
            try Self.list(in: text) == catalog.map { "- \($0.id): \($0.description)" }.joined(separator: "\n"))
    }

    // MARK: - (c) The ids only

    @Test func overTheLimitWithShortenedDescriptionsTheIDsShowOnOneLine() throws {
        let catalog = Self.longCatalog(count: Self.manySkillCount)

        let text = SkillsToolDescription.make(
            catalog: catalog, characterLimit: Self.idOnlyLimit, groupGuidance: Self.guidance)

        #expect(try Self.list(in: text) == catalog.map(\.id).joined(separator: ", "))
    }

    // MARK: - (d) Some ids drop

    @Test func overTheLimitWithTheIDsOnlyTheRestDropAndTheCountShows() throws {
        let catalog = Self.longCatalog(count: Self.hugeSkillCount)

        let text = SkillsToolDescription.make(
            catalog: catalog, characterLimit: Self.dropLimit, groupGuidance: Self.guidance)

        let list = try Self.list(in: text)
        #expect(list.count <= Self.dropLimit)
        let lines = list.split(separator: "\n").map(String.init)
        #expect(lines.count == 2)
        let shown = try #require(lines.first).components(separatedBy: ", ")
        #expect(shown == Array(catalog.map(\.id).prefix(shown.count)))
        #expect(lines.last == "\(catalog.count - shown.count) \(Self.notListedNote)")
    }

    // MARK: - The files sentence

    @Test(arguments: limitSteps)
    func theFilesSentenceFollowsTheUseRuleAtEachStepOfTheLimit(
        step: (skillCount: Int, characterLimit: Int)
    ) throws {
        let catalog = Self.longCatalog(count: step.skillCount)

        let text = SkillsToolDescription.make(
            catalog: catalog, characterLimit: step.characterLimit, groupGuidance: Self.guidance)

        #expect(try Self.list(in: text).count <= step.characterLimit)
    }

    @Test func theFilesSentenceUsesNoCharacterOfTheListLimit() throws {
        let catalog = Self.longCatalog(count: Self.hugeSkillCount)

        let text = SkillsToolDescription.make(
            catalog: catalog, characterLimit: Self.dropLimit, groupGuidance: Self.guidance)

        let list = try Self.list(in: text)
        #expect(list.count + Self.filesSentence.count > Self.dropLimit, "the list fills the limit by itself")
    }

    @Test func anEmptyCatalogHasNoFilesSentence() {
        let text = SkillsToolDescription.make(
            catalog: [], characterLimit: Self.generousLimit, groupGuidance: Self.guidance)

        #expect(!text.contains(Self.filesSentence))
    }

    @Test func theFilesSentenceHoldsNoTag() {
        #expect(!Self.filesSentence.contains("</"))
    }

    @Test func theHostGuideShowsTheFilesSentence() throws {
        let guide = try FixtureLibrary.readText(relativePath: Self.operationsPath)

        let count = guide.components(separatedBy: Self.filesSentence).count - 1
        #expect(count == Self.filesSentenceCountInOperations)
    }

    // MARK: - Fixtures

    /// Gives the list part of `text`: the text after the fixed sentences.
    ///
    /// - Parameter text: A full description.
    /// - Returns: The list part.
    /// - Throws: A `#require` failure when `text` does not start with the
    ///   fixed sentences.
    private static func list(in text: String) throws -> String {
        try #require(text.hasPrefix(header), "the fixed sentences are never cut")
        return String(text.dropFirst(header.count))
    }

    /// Makes one visible skill.
    ///
    /// - Parameters:
    ///   - id: The skill id.
    ///   - description: The skill description.
    /// - Returns: The metadata row.
    private static func skill(id: String, description: String) -> SkillMetadata {
        SkillMetadata(id: id, description: description, isModelVisible: true)
    }

    /// Makes `count` skills whose descriptions are each about
    /// `longDescriptionLength` characters of words.
    ///
    /// - Parameter count: The number of skills.
    /// - Returns: The catalog, in id order.
    private static func longCatalog(count: Int) -> [SkillMetadata] {
        let word = "word "
        let words = String(repeating: word, count: longDescriptionLength / word.count)
            .trimmingCharacters(in: .whitespaces)
        return (0..<count).map { index in
            skill(id: "skill-\(paddedIndex(index))", description: words)
        }
    }

    /// The width of each index in a fixture id.
    private static let indexWidth = 3

    /// Pads `index` with leading zeros to `indexWidth` digits.
    ///
    /// - Parameter index: The index to pad.
    /// - Returns: The padded index.
    private static func paddedIndex(_ index: Int) -> String {
        let digits = String(index)
        return String(repeating: "0", count: max(0, indexWidth - digits.count)) + digits
    }
}
