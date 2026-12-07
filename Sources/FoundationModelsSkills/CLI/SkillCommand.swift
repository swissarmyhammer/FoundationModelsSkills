import FoundationModels
import Operations

/// An operation of the plural noun `skills` with the noun in the singular, for
/// the command line only.
///
/// The command line has one group for each noun text. The op `list skills` of
/// the model tool would thus move `skill list` to a second group, `skills
/// list`. This operation keeps each skill operation in the group `skill`, and
/// gives the answer of `Operation`.
struct SkillCommand<Operation: OperationDefinition>: OperationDefinition
where Operation.Context == SkillsToolContext {
    /// The shared context this operation dispatches against.
    typealias Context = SkillsToolContext

    /// The operation that gives the answer.
    private let operation: Operation

    /// The verb of `Operation`.
    static var verb: String { Operation.verb }

    /// The group of the command line: `"skill"`.
    static var noun: String { skillOperationNoun }

    /// The summary of `Operation`.
    static var operationDescription: String { Operation.operationDescription }

    /// The parameters of `Operation`.
    static var parameterMetadata: [ParamMeta] { Operation.parameterMetadata }

    /// Decodes the operation from a resolved payload.
    ///
    /// - Parameter content: The payload.
    /// - Throws: Whatever the decoding initializer of `Operation` throws.
    init(_ content: GeneratedContent) throws {
        operation = try Operation(content)
    }

    /// The parameters as a payload.
    var generatedContent: GeneratedContent {
        operation.generatedContent
    }

    /// Runs `Operation`.
    ///
    /// - Parameter context: The shared context of the command line.
    /// - Returns: The answer of `Operation`.
    /// - Throws: Whatever `Operation` throws.
    func execute(in context: SkillsToolContext) async throws -> Operation.Output {
        try await operation.execute(in: context)
    }
}
