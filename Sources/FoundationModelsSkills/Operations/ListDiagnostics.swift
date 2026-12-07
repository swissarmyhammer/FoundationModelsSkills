import FoundationModels
import Operations

/// Lists each finding of the load of the skills.
///
/// The answer is plain text: one line for each finding, with the severity and
/// the code that `Query.diagnostics` of the `skills` GraphQL endpoint gives,
/// the id of the skill, the path of its `SKILL.md`, and the message. A skill
/// that does not load is in the list too, thus a model can find and correct
/// the file.
public struct ListDiagnostics: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: the plain text of the findings, always a
    /// success.
    public typealias Output = String

    /// Creates the operation. It has no parameter.
    public init() {}

    /// The action this operation performs: `"list"`.
    public static let verb = "list"

    /// The resource this operation acts on: `"diagnostics"`.
    public static let noun = "diagnostics"

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "List each problem that the load of the skills found, also for a skill that does not load."

    /// A call changes nothing that the user, another session or a later call
    /// can see.
    public static let isReadOnly = true

    /// This operation has no parameter.
    public static let parameterMetadata: [ParamMeta] = []

    /// The answer when the load found nothing.
    private static let emptyMessage = "The load of the skills found no problem."

    /// Decodes the operation from a resolved payload, which has no field to
    /// read.
    public init(_: GeneratedContent) throws {}

    /// This operation's parameters re-encoded as `GeneratedContent`: none.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(required: [], optional: [])
    }

    /// Lists the diagnostics of the current catalog generation.
    ///
    /// - Parameter context: The shared context that gives the registry.
    /// - Returns: One line for each finding, or one sentence when there is
    ///   none.
    /// - Throws: Nothing; the signature carries `throws` to satisfy the
    ///   `OperationDefinition` protocol requirement.
    public func execute(in context: SkillsToolContext) async throws -> String {
        let diagnostics = context.registry.diagnostics
        guard !diagnostics.isEmpty else { return Self.emptyMessage }
        return diagnostics.map(\.catalogDiagnostic.plainTextLine).joined(separator: "\n")
    }
}
