import FoundationModels
import Operations

/// Makes a new skill: the folder `<root>/<id>/` and its `SKILL.md`, in the
/// user layer or the project layer.
///
/// A call gives `description` and `body`, or `content`: the full text of the
/// `SKILL.md`. The write goes to `SkillWriter.add(name:fields:layer:)`, which
/// checks the name and the file, writes the file, and reloads the registry.
/// Thus `use skill` of the new id gives its body in the same session. A
/// refused write changes no file and gives a corrective message. No gate
/// stands in front of the write.
public struct AddSkill: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: one sentence that names the skill, the
    /// layer and the path, or a corrective message.
    public typealias Output = SkillWriteAnswer

    /// The id of the new skill: the name of its folder.
    public var id: String

    /// The description of the skill, or `nil` when the call gives
    /// `content`.
    public var description: String?

    /// The Markdown body of the skill, or `nil` when the call gives
    /// `content` or no body.
    public var body: String?

    /// The full text of the `SKILL.md`, or `nil` when the call gives the
    /// separate fields.
    public var content: String?

    /// Whether the new skill is on; `nil` is on.
    public var enabled: Bool?

    /// The layer to write, `user` or `project`; `nil` is `user`.
    public var layer: String?

    /// Creates an `AddSkill` operation by directly assigning its parameters,
    /// bypassing `GeneratedContent` decoding.
    ///
    /// - Parameters:
    ///   - id: The id of the new skill.
    ///   - content: The full text of the `SKILL.md`.
    ///   - layer: The layer to write; `nil` is `user`.
    public init(id: String, content: String, layer: String? = nil) {
        self.init(id: id, description: nil, body: nil, content: content, layer: layer)
    }

    /// Creates an `AddSkill` operation of a skill that is on.
    ///
    /// - Parameters:
    ///   - id: The id of the new skill.
    ///   - description: The description of the skill, or `nil`.
    ///   - body: The Markdown body of the skill, or `nil`.
    ///   - content: The full text of the file, in place of the two, or `nil`.
    ///   - layer: The layer to write; `nil` is `user`.
    public init(id: String, description: String?, body: String?, content: String?, layer: String?) {
        self.init(id: id, description: description, body: body, content: content, enabled: nil, layer: layer)
    }

    /// Creates an `AddSkill` operation with each field.
    ///
    /// - Parameters:
    ///   - id: The id of the new skill.
    ///   - description: The description of the skill, or `nil`.
    ///   - body: The Markdown body of the skill, or `nil`.
    ///   - content: The full text of the file, in place of the separate
    ///     fields, or `nil`.
    ///   - enabled: Whether the new skill is on; `nil` is on.
    ///   - layer: The layer to write; `nil` is `user`.
    public init(id: String, description: String?, body: String?, content: String?, enabled: Bool?, layer: String?) {
        self.id = id
        self.description = description
        self.body = body
        self.content = content
        self.enabled = enabled
        self.layer = layer
    }

    /// What the operation does, for the deny rules: `[.change]`. It writes a new skill folder and its `SKILL.md`.
    public static let facts: [Fact] = [.change]

    /// The action this operation performs: `"add"`.
    public static let verb = "add"

    /// The resource this operation acts on: `"skill"`.
    public static let noun = skillOperationNoun

    /// Where a caller reaches this operation: in the GraphQL group `skills`
    /// only. A model does not see it in the tool.
    public static let exposure: Exposure = .graphQL

    /// This operation states its exposure.
    public static let statesExposure = true

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "Make a new skill, which takes the place of a skill with the same id in a lower layer. "
        + "Give the id, the description and the body, or the full text of its `SKILL.md`."

    /// This operation's parameters, as the resolver and schema fusion need
    /// them: `id` (required), `description`, `body`, `content`,
    /// `enabled` and `layer` (optional).
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(
            name: SkillWriteSupport.idKey, type: .string, required: true,
            description: SharedParameterText.id),
        SkillWriteSupport.descriptionParameter,
        SkillWriteSupport.bodyParameter,
        SkillWriteSupport.contentParameter,
        SkillWriteSupport.enabledParameter,
        SkillWriteSupport.layerParameter,
    ]


    /// The sentence of a successful `add skill`.
    private static let sentence = SkillWriteSupport.Sentence(action: "Added", preposition: "to")

    /// Decodes an `AddSkill` from a resolved `GeneratedContent` payload.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   missing or mistyped field.
    public init(_ content: GeneratedContent) throws {
        id = try content.value(String.self, forProperty: SkillWriteSupport.idKey)
        description = try content.value(String?.self, forProperty: SkillWriteSupport.descriptionKey)
        body = try content.value(String?.self, forProperty: SkillWriteSupport.bodyKey)
        self.content = try content.value(String?.self, forProperty: SkillWriteSupport.contentKey)
        enabled = try content.value(Bool?.self, forProperty: SkillWriteSupport.enabledKey)
        layer = try content.value(String?.self, forProperty: SkillWriteSupport.layerKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`, e.g. for
    /// the CLI driver's round trip back to the model-facing payload shape.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(
            required: [(SkillWriteSupport.idKey, id)],
            optional: [
                (SkillWriteSupport.descriptionKey, description), (SkillWriteSupport.bodyKey, body),
                (SkillWriteSupport.contentKey, content), (SkillWriteSupport.enabledKey, enabled),
                (SkillWriteSupport.layerKey, layer),
            ])
    }

    /// Writes the new skill, or returns a corrective message.
    ///
    /// - Parameter context: The shared context that gives the registry.
    /// - Returns: `.success(_:)` with the sentence; `.corrective(_:)` for a
    ///   bad layer, or with the tool answer of a refusal of `SkillWriter`.
    /// - Throws: Whatever the file system throws when it writes the skill.
    public func execute(in context: SkillsToolContext) async throws -> SkillWriteAnswer {
        try SkillWriteSupport.answer(
            layerName: layer, absentLayer: .userLayer, context: context, sentence: Self.sentence
        ) { writer, layer in
            try writer.add(
                name: id,
                fields: SkillWriteFields(description: description, body: body, enabled: enabled, content: content),
                layer: layer)
        }
    }
}
