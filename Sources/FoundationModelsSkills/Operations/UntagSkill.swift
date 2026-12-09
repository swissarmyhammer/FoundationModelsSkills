import FoundationModels
import Operations

/// Removes tags from a skill.
///
/// The operation removes the tags through `SkillWriter`, by the same rule of
/// storage as `TagSkill`: from the `tags` key of the `SKILL.md` of a skill of
/// the user layer or the project layer and from its facts entry, or from the
/// facts file of the user layer for a read-only skill. A tag that the file of
/// a read-only skill has cannot be removed: the whole call is refused, and
/// nothing changes. A tag of the skill goes when it is the same
/// tag by the tag rule (`TagKey`), thus `untag` of `Bug-Fix` removes `bug
/// fix`. The writer then reloads the registry. A refused write changes no
/// file and gives a corrective message. No gate stands in front of the
/// write.
public struct UntagSkill: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: one sentence that names the skill, the
    /// layer and the path, or a corrective message.
    public typealias Output = SkillWriteAnswer

    /// The id of the skill: the name of its folder.
    public var id: String

    /// The tags to remove, as the call writes them.
    public var tags: [String]

    /// Creates the operation by directly assigning its parameters, bypassing
    /// `GeneratedContent` decoding.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - tags: The tags to remove.
    public init(id: String, tags: [String]) {
        self.id = id
        self.tags = tags
    }

    /// What the operation does, for the deny rules: `[.change]`. It writes the tags of a skill.
    public static let facts: [Fact] = [.change]

    /// The action this operation performs: `"untag"`.
    public static let verb = "untag"

    /// The resource this operation acts on: `"skill"`.
    public static let noun = skillOperationNoun

    /// Where a caller reaches this operation: in the GraphQL group `skills`
    /// only. A model does not see it in the tool.
    public static let exposure: Exposure = .graphQL

    /// This operation states its exposure.
    public static let statesExposure = true

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "Remove tags from a skill. Each tag of the skill that is the same tag in another spelling goes too, "
        + "from the `SKILL.md` and from the facts file of the user layer. "
        + "A tag of the file of a read-only skill cannot be removed: the call then changes nothing."

    /// This operation's parameters: `id` and `tags` (both required).
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(
            name: SkillWriteSupport.idKey, type: .string, required: true,
            description: SharedParameterText.id),
        SkillTaggingSupport.tagsParameter,
    ]

    /// The sentence of a successful `untag skill`.
    private static let sentence = SkillWriteSupport.Sentence(action: "Untagged", preposition: "in")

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

    /// Removes the tags, or returns a corrective message.
    ///
    /// - Parameter context: The shared context that gives the registry.
    /// - Returns: `.success(_:)` with the sentence; `.corrective(_:)` for no
    ///   tag, when no layer holds the skill, or when the file cannot change.
    /// - Throws: Whatever the YAML emitter or the file system throws.
    public func execute(in context: SkillsToolContext) async throws -> SkillWriteAnswer {
        try SkillTaggingSupport.write(add: [], remove: tags, id: id, context: context, sentence: Self.sentence)
    }
}
