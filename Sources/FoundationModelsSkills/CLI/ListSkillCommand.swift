import FoundationModels
import Operations

/// `list skills` with the noun in the singular, for the command line only.
///
/// The command line has one group for each noun text. The op `list skills` of
/// the model tool would thus move `skill list` to a second group, `skills
/// list`. This operation keeps `skill list`, and gives the answer of
/// `ListSkill`.
struct ListSkillCommand: OperationDefinition {
    /// The shared context this operation dispatches against.
    typealias Context = SkillsToolContext

    /// The operation that gives the answer.
    private let operation: ListSkill

    /// The action this operation performs: `"list"`.
    static let verb = ListSkill.verb

    /// The group of the command line: `"skill"`.
    static let noun = skillOperationNoun

    /// The summary of `ListSkill`.
    static let operationDescription = ListSkill.operationDescription

    /// The parameters of `ListSkill`.
    static let parameterMetadata = ListSkill.parameterMetadata

    /// Decodes the operation from a resolved payload.
    ///
    /// - Parameter content: The payload.
    /// - Throws: Whatever `ListSkill.init(_:)` throws.
    init(_ content: GeneratedContent) throws {
        operation = try ListSkill(content)
    }

    /// The parameters as a payload.
    var generatedContent: GeneratedContent {
        operation.generatedContent
    }

    /// Lists the catalog of `context`.
    ///
    /// - Parameter context: The shared context of the command line.
    /// - Returns: The answer of `ListSkill`.
    /// - Throws: Whatever `ListSkill.execute(in:)` throws.
    func execute(in context: SkillsToolContext) async throws -> String {
        try await operation.execute(in: context)
    }
}
