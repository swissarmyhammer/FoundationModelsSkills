import FoundationModels
import Operations

/// Turns a skill off. Its files stay, and no model surface shows it.
///
/// The operation writes `enabled: false` through `SkillWriter`: into the
/// `SKILL.md`, in the writable layer of the highest precedence that holds the
/// skill, or, for a read-only skill (only in a `defaults` or a `marketplace`
/// layer), into the facts file of the user layer. The writer then reloads the
/// registry. A refused write changes no file and gives a corrective message.
/// No gate stands in front of the write.
public struct DisableSkill: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: one sentence that names the skill, the
    /// layer and the path, or a corrective message.
    public typealias Output = SkillWriteAnswer

    /// The id of the skill: the name of its folder.
    public var id: String

    /// Creates the operation by directly assigning its parameter, bypassing
    /// `GeneratedContent` decoding.
    ///
    /// - Parameter id: The id of the skill.
    public init(id: String) {
        self.id = id
    }

    /// What the operation does, for the deny rules: `[.change]`. It writes the `enabled` value of a skill.
    public static let facts: [Fact] = [.change]

    /// The action this operation performs: `"disable"`.
    public static let verb = "disable"

    /// The resource this operation acts on: `"skill"`.
    public static let noun = skillOperationNoun

    /// Where a caller reaches this operation: in the GraphQL group `skills`
    /// only. A model does not see it in the tool.
    public static let exposure: Exposure = .graphQL

    /// This operation states its exposure.
    public static let statesExposure = true

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "Turn a skill off, thus no session can load it. "
        + "Its files stay. `\(EnableSkill.modelOp)` turns it on again. "
        + "A skill of the user or the project layer keeps the value in its `SKILL.md`, "
        + "and a read-only skill keeps it in the facts file of the user layer."

    /// This operation's parameter: `id` (required).
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(
            name: SkillWriteSupport.idKey, type: .string, required: true,
            description: SharedParameterText.id)
    ]

    /// The sentence of a successful `disable skill`.
    private static let sentence = SkillWriteSupport.Sentence(action: "Disabled", preposition: "in")

    /// Decodes the operation from a resolved `GeneratedContent` payload.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   missing or mistyped field.
    public init(_ content: GeneratedContent) throws {
        id = try content.value(String.self, forProperty: SkillWriteSupport.idKey)
    }

    /// This operation's parameter re-encoded as `GeneratedContent`.
    public var generatedContent: GeneratedContent {
        SkillEnablementSupport.content(id: id)
    }

    /// Turns the skill off, or returns a corrective message.
    ///
    /// - Parameter context: The shared context that gives the registry.
    /// - Returns: `.success(_:)` with the sentence; `.corrective(_:)` when no
    ///   layer holds the skill, or when the file cannot change.
    /// - Throws: Whatever the YAML emitter or the file system throws.
    public func execute(in context: SkillsToolContext) async throws -> SkillWriteAnswer {
        try SkillEnablementSupport.write(false, id: id, context: context, sentence: Self.sentence)
    }
}
