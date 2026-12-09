import FoundationModels
import Operations

/// Writes one file of a skill in the user layer or the project layer:
/// `SKILL.md`, or another file of the skill folder.
///
/// A call gives `description`, `body`, `enabled` or more than one of them,
/// which change only these parts of the `SKILL.md`, or `content`: the full new
/// text of one file. `enabled` does what `enable skill` and `disable skill` do, and
/// `addTags` and `removeTags` do what `tag skill` and `untag skill` do, in the
/// same write. The fields mirror the `input` of `updateSkill`. The
/// write goes to `SkillWriter.edit(name:fields:layer:)`. The skill
/// folder must be in the layer, and the path uses the rules of
/// `ReadResource`. A write of `SKILL.md` must be a valid skill file. The
/// writer then reloads the registry. A refused write changes no file and
/// gives a corrective message. No gate stands in front of the write.
public struct EditSkill: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: one sentence that names the skill, the
    /// layer and the path, or a corrective message.
    public typealias Output = SkillWriteAnswer

    /// The id of the skill: the name of its folder.
    public var id: String

    /// The path of the file, relative to the skill folder; `nil` is
    /// `SKILL.md`.
    public var path: String?

    /// The description of the skill, or `nil` when the call gives
    /// `content` or no change.
    public var description: String?

    /// The Markdown body of the skill, or `nil` when the call gives
    /// `content` or no change.
    public var body: String?

    /// The full new text of the file, or `nil` when the call gives the
    /// separate fields.
    public var content: String?

    /// Whether the skill is on, or `nil` for no change.
    public var enabled: Bool?

    /// The tags to add, or `nil` for no change.
    public var addTags: [String]?

    /// The tags to remove, or `nil` for no change.
    public var removeTags: [String]?

    /// The layer to write, `user` or `project`; `nil` is the writable
    /// layer of the highest precedence that holds the skill.
    public var layer: String?

    /// Creates an `EditSkill` operation by directly assigning its
    /// parameters, bypassing `GeneratedContent` decoding.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - path: The path of the file, relative to the skill folder; `nil`
    ///     is `SKILL.md`.
    ///   - content: The full new text of the file.
    ///   - layer: The layer to write; `nil` is the writable layer of the
    ///     highest precedence that holds the skill.
    public init(id: String, path: String? = nil, content: String, layer: String? = nil) {
        self.init(id: id, path: path, description: nil, body: nil, content: content, layer: layer)
    }

    /// Creates an `EditSkill` operation with each field.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - path: The path of the file that `content` goes to, or `nil` for
    ///     `SKILL.md`.
    ///   - description: The description of the skill, or `nil`.
    ///   - body: The Markdown body of the skill, or `nil`.
    ///   - content: The full text of the file, in place of the two, or `nil`.
    ///   - layer: The layer to write; `nil` is the writable layer of the
    ///     highest precedence that holds the skill.
    public init(id: String, path: String?, description: String?, body: String?, content: String?, layer: String?) {
        self.init(
            id: id, path: path, description: description, body: body, content: content, enabled: nil, layer: layer)
    }

    /// Creates an `EditSkill` operation with each field, `enabled` too.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - path: The path of the file that `content` goes to, or `nil` for
    ///     `SKILL.md`.
    ///   - description: The description of the skill, or `nil`.
    ///   - body: The Markdown body of the skill, or `nil`.
    ///   - content: The full text of the file, in place of the two, or `nil`.
    ///   - enabled: Whether the skill is on, or `nil` for no change.
    ///   - layer: The layer to write; `nil` is the writable layer of the
    ///     highest precedence that holds the skill.
    public init(
        id: String, path: String?, description: String?, body: String?, content: String?, enabled: Bool?,
        layer: String?
    ) {
        self.init(
            id: id, path: path, description: description, body: body, content: content, enabled: enabled,
            addTags: nil, removeTags: nil, layer: layer)
    }

    /// Creates an `EditSkill` operation with each field, the tags too.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - path: The path of the file that `content` goes to, or `nil` for
    ///     `SKILL.md`.
    ///   - description: The description of the skill, or `nil`.
    ///   - body: The Markdown body of the skill, or `nil`.
    ///   - content: The full text of the file, in place of the two, or `nil`.
    ///   - enabled: Whether the skill is on, or `nil` for no change.
    ///   - addTags: The tags to add, or `nil` for no change.
    ///   - removeTags: The tags to remove, or `nil` for no change.
    ///   - layer: The layer to write; `nil` is the writable layer of the
    ///     highest precedence that holds the skill.
    public init(
        id: String, path: String?, description: String?, body: String?, content: String?, enabled: Bool?,
        addTags: [String]?, removeTags: [String]?, layer: String?
    ) {
        self.id = id
        self.path = path
        self.description = description
        self.body = body
        self.content = content
        self.enabled = enabled
        self.addTags = addTags
        self.removeTags = removeTags
        self.layer = layer
    }

    /// What the operation does, for the deny rules: `[.change]`. It writes a file of a skill.
    public static let facts: [Fact] = [.change]

    /// The action this operation performs: `"edit"`.
    public static let verb = "edit"

    /// The resource this operation acts on: `"skill"`.
    public static let noun = skillOperationNoun

    /// Where a caller reaches this operation: in the GraphQL group `skills`
    /// only. A model does not see it in the tool.
    public static let exposure: Exposure = .graphQL

    /// This operation states its exposure.
    public static let statesExposure = true

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "Replace the description, the body or one full file of a skill, and keep no copy of the old text. "
        + "The file is `SKILL.md`, or another file of the skill folder. "
        + "The skill must be in the layer that you write."

    /// This operation's parameters, as the resolver and schema fusion need
    /// them: `id` (required), `path`, `description`, `body`, `content` and
    /// `layer` (optional).
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(
            name: SkillWriteSupport.idKey, type: .string, required: true,
            description: SharedParameterText.id),
        ParamMeta(
            name: pathKey, type: .string, required: false,
            description: "The path of the file, relative to the skill folder. Leave it out for `\(SkillDiscovery.skillFileName)`."),
        SkillWriteSupport.descriptionParameter,
        SkillWriteSupport.bodyParameter,
        SkillWriteSupport.contentParameter,
        SkillWriteSupport.enabledParameter,
        SkillTaggingSupport.addTagsParameter,
        SkillTaggingSupport.removeTagsParameter,
        SkillWriteSupport.layerParameter,
    ]

    /// The `GeneratedContent` property name for `path`.
    private static let pathKey = "path"

    /// The sentence of a successful `edit skill`.
    private static let sentence = SkillWriteSupport.Sentence(action: "Edited", preposition: "in")

    /// Decodes an `EditSkill` from a resolved `GeneratedContent` payload.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   missing or mistyped field.
    public init(_ content: GeneratedContent) throws {
        id = try content.value(String.self, forProperty: SkillWriteSupport.idKey)
        path = try content.value(String?.self, forProperty: Self.pathKey)
        description = try content.value(String?.self, forProperty: SkillWriteSupport.descriptionKey)
        body = try content.value(String?.self, forProperty: SkillWriteSupport.bodyKey)
        self.content = try content.value(String?.self, forProperty: SkillWriteSupport.contentKey)
        enabled = try content.value(Bool?.self, forProperty: SkillWriteSupport.enabledKey)
        addTags = try content.value([String]?.self, forProperty: SkillTaggingSupport.addTagsKey)
        removeTags = try content.value([String]?.self, forProperty: SkillTaggingSupport.removeTagsKey)
        layer = try content.value(String?.self, forProperty: SkillWriteSupport.layerKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`, e.g. for
    /// the CLI driver's round trip back to the model-facing payload shape.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(
            required: [(SkillWriteSupport.idKey, id)],
            optional: [
                (Self.pathKey, path), (SkillWriteSupport.descriptionKey, description),
                (SkillWriteSupport.bodyKey, body), (SkillWriteSupport.contentKey, content),
                (SkillWriteSupport.enabledKey, enabled), (SkillTaggingSupport.addTagsKey, addTags),
                (SkillTaggingSupport.removeTagsKey, removeTags), (SkillWriteSupport.layerKey, layer),
            ])
    }

    /// Writes the file, or returns a corrective message.
    ///
    /// A call with only `enabled` and no `layer` for a read-only skill does
    /// what `enable skill` and `disable skill` do: it writes the facts file of
    /// the user layer (`SkillWriter.factsEdit(name:fields:namesLayer:)`).
    ///
    /// - Parameter context: The shared context that gives the registry.
    /// - Returns: `.success(_:)` with the sentence; `.corrective(_:)` for a
    ///   bad layer, or with the tool answer of a refusal of `SkillWriter`.
    /// - Throws: Whatever the file system throws when it writes the file.
    public func execute(in context: SkillsToolContext) async throws -> SkillWriteAnswer {
        let fields = SkillWriteFields(
            description: description, body: body, enabled: enabled, content: content, path: path, addTags: addTags,
            removeTags: removeTags)
        let namesLayer = layer != nil
        return try SkillWriteSupport.answer(
            layerName: layer, absentLayer: .holder(id: id), context: context, sentence: Self.sentence
        ) { writer, layer in
            if let result = try writer.factsEdit(name: id, fields: fields, namesLayer: namesLayer) {
                return result
            }
            return try writer.edit(name: id, fields: fields, layer: layer)
        }
    }
}
