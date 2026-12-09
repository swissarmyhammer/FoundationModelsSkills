import FoundationModels
import Operations

/// `use skill` over a registry in the sandboxed mode.
///
/// The work is the work of `UseSkill`. Only the description and the read-only
/// mark differ, because a registry in this mode runs no shell command of a
/// body. Each one is a static value of an operation, thus this is a type of its
/// own.
internal struct SandboxedUseSkill: OperationDefinition {
    /// The shared context this operation dispatches against.
    internal typealias Context = SkillsToolContext

    /// The operation that does the work.
    private let operation: UseSkill

    /// The verb of `UseSkill`.
    internal static var verb: String { UseSkill.verb }

    /// The noun of `UseSkill`.
    internal static var noun: String { UseSkill.noun }

    /// The exposure of `UseSkill`: in the tool only.
    internal static var exposure: Exposure { UseSkill.exposure }

    /// The statement of the exposure of `UseSkill`.
    internal static var statesExposure: Bool { UseSkill.statesExposure }

    /// What the operation does when no command runs.
    internal static let operationDescription = "Load the instructions of a skill. Follow the instructions."

    /// The parameters of `UseSkill`.
    internal static var parameterMetadata: [ParamMeta] { UseSkill.parameterMetadata }

    /// A call changes nothing that the user, another session or a later call
    /// can see, because no command runs.
    internal static let isReadOnly = true

    /// Decodes the operation from a resolved payload.
    ///
    /// - Parameter content: The payload of `UseSkill`.
    /// - Throws: Whatever the decoding of `UseSkill` throws.
    internal init(_ content: GeneratedContent) throws {
        operation = try UseSkill(content)
    }

    /// The payload of `UseSkill`.
    internal var generatedContent: GeneratedContent { operation.generatedContent }

    /// Loads the skill.
    ///
    /// - Parameter context: The shared context that gives the registry.
    /// - Returns: The answer of `UseSkill`.
    /// - Throws: Whatever `UseSkill` throws.
    internal func execute(in context: SkillsToolContext) async throws -> UseSkill.Output {
        try await operation.execute(in: context)
    }
}
