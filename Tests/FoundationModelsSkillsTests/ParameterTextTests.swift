import FoundationModelsExtras
import Operations
import Testing

@testable import FoundationModelsSkills

/// The texts of the parameters of the `skills` tool. One parameter has one
/// text, unless its meaning differs between the operations.
struct ParameterTextTests {
    /// One parameter whose texts must differ.
    private struct Golden {
        /// The name of the parameter.
        let parameter: String

        /// Why one text is not true for each operation.
        let reason: String

        /// The operations of each text, in the order of the tool.
        let operations: [[String]]
    }

    /// Each parameter with more than one text.
    private static let golden = [
        Golden(
            parameter: "path",
            reason: "In `edit skill` the path must be relative and has a default; the others accept an absolute path.",
            operations: [["read resource", "run script"], ["edit skill"]])
    ]

    /// Only the parameters of the golden list have different texts. A new
    /// difference needs one text for all its operations, or an entry with a
    /// reason.
    @Test func onlyTheParametersOfTheGoldenListHaveDifferentTexts() async throws {
        let registry = SkillsRegistry(roots: [], mode: .open, watch: .none)
        let tool = try await SkillsTool.make(registry: registry, sandboxProbe: .fixed(false))

        let differences = tool.operationTool.parameterTextDifferences

        let report = differences.map(\.description).joined(separator: "\n")
        #expect(differences.map(\.parameter) == Self.golden.map(\.parameter), "\(report)")
        #expect(differences.map { $0.texts.map(\.operations) } == Self.golden.map(\.operations), "\(report)")
        #expect(Self.golden.allSatisfy { !$0.reason.isEmpty })
    }
}
