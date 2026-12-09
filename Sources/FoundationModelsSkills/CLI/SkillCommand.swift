import FoundationModels
import Operations

/// An operation of the `skills` tool as the command line gives it.
///
/// The command line has each operation of the tool, also the operations that
/// are in the GraphQL group `skills` only: a person at the command line has
/// no GraphQL. The command line of `Operations` reads the model view of its
/// tool, thus this operation is in the tool and in the group (`.both`).
///
/// The command line has one group for each noun text. The op `list skills` of
/// the tool would thus move `skill list` to a second group, `skills list`.
/// This operation keeps each operation on the plural noun `skills` in the
/// group `skill`, with the other skill operations. Each other noun stays as
/// it is.
struct SkillCommand<Operation: OperationDefinition>: OperationDefinition
where Operation.Context == SkillsToolContext {
    /// The shared context this operation dispatches against.
    typealias Context = SkillsToolContext

    /// The operation that gives the answer.
    private let operation: Operation

    /// The verb of `Operation`.
    static var verb: String { Operation.verb }

    /// The group of the command line: `"skill"` for the plural noun `skills`,
    /// else the noun of `Operation`.
    static var noun: String { Operation.noun == SkillsTool.toolName ? skillOperationNoun : Operation.noun }

    /// The summary of `Operation`.
    static var operationDescription: String { Operation.operationDescription }

    /// The parameters of `Operation`.
    static var parameterMetadata: [ParamMeta] { Operation.parameterMetadata }

    /// The `isInferable` of `Operation`.
    static var isInferable: Bool { Operation.isInferable }

    /// The `isReadOnly` of `Operation`.
    static var isReadOnly: Bool { Operation.isReadOnly }

    /// The facts of `Operation`.
    static var facts: [Fact] { Operation.facts }

    /// In the tool of the command line and in the group: the command line
    /// reads the model view of its tool, and it has each operation.
    static var exposure: Exposure { .both }

    /// This operation states its exposure.
    static var statesExposure: Bool { true }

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

/// Erases each operation of the `skills` tool as a ``SkillCommand``, for the
/// command line.
struct SkillCommandEraser: SkillsOperationEraser {
    /// Erases `type` as a ``SkillCommand`` of it.
    ///
    /// - Parameter type: The operation type.
    /// - Returns: The type-erased command.
    func erase<Operation: OperationDefinition>(
        _ type: Operation.Type
    ) -> AnyOperation<SkillsToolContext> where Operation.Context == SkillsToolContext {
        AnyOperation(SkillCommand<Operation>.self)
    }
}
