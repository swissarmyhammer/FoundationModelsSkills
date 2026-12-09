import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Testing

@testable import FoundationModelsSkills

/// The read-only marks of the operations of the `skills` tool, and the first
/// sentence of each other operation.
struct OperationMarkTests {
    /// The operations that only read.
    private static let readOnly = [
        "search skills", "list skills", "show skill", "list resource", "read resource", "list diagnostics",
    ]

    /// The first sentence of each operation that can change something. A model
    /// reads only this sentence, thus it must name the worst effect.
    private static let firstSentences = [
        "use skill: Load the instructions of a skill, and run the shell commands that the skill text has.",
        "run script: Run a script of a skill with the rights of the user, thus it can change or delete files "
            + "and start programs.",
        "add skill: Make a new skill, which takes the place of a skill with the same id in a lower layer.",
        "edit skill: Replace the description, the body or one full file of a skill, and keep no copy of the old text.",
        "trash skill: Move a skill and all its files to the Trash of its layer, thus no session can load it.",
        "restore skill: Put a skill from the Trash back in its layer, thus each session can load it again.",
        "empty trash: Delete skills in the Trash for good, with no way to restore them.",
        "enable skill: Turn a skill on, thus each session that has the skill can load it.",
        "disable skill: Turn a skill off, thus no session can load it.",
        "tag skill: Add tags to a skill, thus `#tag` in a search or a filter finds it.",
        "untag skill: Remove tags from a skill.",
    ]

    /// The operations of the tool in the open mode, which has all of them.
    private static func descriptors() async throws -> [OperationDescriptor] {
        try await SkillsTool.make(registry: SkillsRegistry(roots: [], mode: .open, watch: .none), sandboxProbe: .fixed(false))
            .operationDescriptors
    }

    @Test func onlyTheOperationsThatReadHaveTheMark() async throws {
        #expect(try await Self.descriptors().filter(\.isReadOnly).map(\.opString) == Self.readOnly)
    }

    @Test func eachOtherOperationNamesItsWorstEffect() async throws {
        let descriptors = try await Self.descriptors()

        #expect(OperationMarkCheck.operationsWithNoFirstSentence(in: descriptors).isEmpty)
        let sentences = descriptors.filter { !$0.isReadOnly }.map { "\($0.opString): \($0.firstSentence)" }
        #expect(sentences == Self.firstSentences)
    }

    /// In the sandboxed mode, the load of a skill runs no command, thus `use
    /// skill` only reads.
    @Test(arguments: [(ToolMode.open, false), (ToolMode.sandboxed, true)])
    func useSkillOnlyReadsInTheSandboxedMode(mode: ToolMode, isReadOnly: Bool) throws {
        let registry = SkillsRegistry(roots: [], mode: mode, watch: .none)
        let agent = SkillSearchAgent(searcher: MetadataSearcher(items: [SkillMetadata]()))
        let context = try SkillsToolContext(
            registry: registry, searchAgent: agent, mode: mode, sandboxProbe: .fixed(false))

        let descriptors = try SkillsTool.make(context: context).operationDescriptors
        let use = try #require(descriptors.first { $0.opString == "use skill" })

        #expect(use.isReadOnly == isReadOnly)
        #expect(use.description.contains("shell commands") == !isReadOnly)
    }

    /// No operation with the mark has a verb that usually changes something,
    /// thus the list of the known ones is empty.
    @Test func noOperationWithTheMarkHasAWriteVerb() async throws {
        #expect(try await OperationMarkCheck.readOnlyOperationsWithWriteVerb(in: Self.descriptors()) == [])
    }

    /// The marker of an operation has the mark of the operation.
    @Test func theMarkerHasTheMarkOfItsOperation() {
        #expect(PlainTextMarker<ListSkill>.isReadOnly)
        #expect(!PlainTextMarker<TrashSkill>.isReadOnly)
    }
}
