import FoundationModels
import Operations

/// Adds tags to a skill.
///
/// The operation writes the tags through `SkillWriter`, by the rule of
/// storage of the tags design of FoundationModelsExtras: a skill of the user
/// layer or the project layer gets them in the `tags` key of its `SKILL.md`,
/// and each other byte of the file stays; a read-only skill (only in a
/// `defaults` or a `marketplace` layer) gets them in the facts file of the
/// user layer. A tag that the skill already has, by the tag rule (`TagKey`),
/// does not come again. The writer then reloads the registry, thus `#tag` in
/// a search or a filter finds the skill. A refused write changes no file and
/// gives a corrective message. No gate stands in front of the write.
public struct TagSkill: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: one sentence that names the skill, the
    /// layer and the path, or a corrective message.
    public typealias Output = SkillWriteAnswer

    /// The id of the skill: the name of its folder.
    public var id: String

    /// The tags to add, as the call writes them.
    public var tags: [String]

    /// Creates the operation by directly assigning its parameters, bypassing
    /// `GeneratedContent` decoding.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - tags: The tags to add.
    public init(id: String, tags: [String]) {
        self.id = id
        self.tags = tags
    }

    /// What the operation does, for the deny rules: `[.change]`. It writes the tags of a skill.
    public static let facts: [Fact] = [.change]

    /// The action this operation performs: `"tag"`.
    public static let verb = "tag"

    /// The resource this operation acts on: `"skill"`.
    public static let noun = skillOperationNoun

    /// Where a caller reaches this operation: in the GraphQL group `skills`
    /// only. A model does not see it in the tool.
    public static let exposure: Exposure = .graphQL

    /// This operation states its exposure.
    public static let statesExposure = true

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "Add tags to a skill, thus `#tag` in a search or a filter finds it. "
        + "A skill of the user or the project layer keeps its tags in its `SKILL.md`, "
        + "and a read-only skill keeps them in the facts file of the user layer."

    /// This operation's parameters: `id` and `tags` (both required).
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(
            name: SkillWriteSupport.idKey, type: .string, required: true,
            description: SharedParameterText.id),
        SkillTaggingSupport.tagsParameter,
    ]

    /// The sentence of a successful `tag skill`.
    private static let sentence = SkillWriteSupport.Sentence(action: "Tagged", preposition: "in")

    /// Decodes the operation from a resolved `GeneratedContent` payload.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   missing or mistyped field.
    public init(_ content: GeneratedContent) throws {
        id = try content.value(String.self, forProperty: SkillWriteSupport.idKey)
        tags = try content.value([String].self, forProperty: SkillTaggingSupport.tagsKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`.
    public var generatedContent: GeneratedContent {
        SkillTaggingSupport.content(id: id, tags: tags)
    }

    /// Adds the tags, or returns a corrective message.
    ///
    /// - Parameter context: The shared context that gives the registry.
    /// - Returns: `.success(_:)` with the sentence; `.corrective(_:)` for no
    ///   tag, when no layer holds the skill, or when the file cannot change.
    /// - Throws: Whatever the YAML emitter or the file system throws.
    public func execute(in context: SkillsToolContext) async throws -> SkillWriteAnswer {
        try SkillTaggingSupport.write(add: tags, remove: [], id: id, context: context, sentence: Self.sentence)
    }
}
