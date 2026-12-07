import FoundationModelsExtras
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
        "use skill: Load the instructions of a skill, which can run the shell commands in its text.",
        "run script: Run a script of a skill with the rights of the user, thus it can change or delete files "
            + "and start programs.",
        "add skill: Make a new skill, which takes the place of a skill with the same id in a lower layer.",
        "edit skill: Replace the description, the body or one full file of a skill, and keep no copy of the old text.",
        "remove skill: Delete a skill and all its files from one layer, with no way to restore them.",
        "enable skill: Turn a skill on in its `SKILL.md`, thus each session that has the skill can load it.",
        "disable skill: Turn a skill off in its `SKILL.md`, thus no session can load it.",
    ]

    /// The operations of the tool in the open mode, which has all of them.
    private static func descriptors() async throws -> [OperationDescriptor] {
        try await SkillsTool.make(registry: SkillsRegistry(roots: [], mode: .open), sandboxProbe: .fixed(false))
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

    /// No operation with the mark has a verb that usually changes something,
    /// thus the list of the known ones is empty.
    @Test func noOperationWithTheMarkHasAWriteVerb() async throws {
        #expect(try await OperationMarkCheck.readOnlyOperationsWithWriteVerb(in: Self.descriptors()) == [])
    }

    /// The marker of an operation has the mark of the operation.
    @Test func theMarkerHasTheMarkOfItsOperation() {
        #expect(PlainTextMarker<ListSkill>.isReadOnly)
        #expect(!PlainTextMarker<RemoveSkill>.isReadOnly)
    }
}
