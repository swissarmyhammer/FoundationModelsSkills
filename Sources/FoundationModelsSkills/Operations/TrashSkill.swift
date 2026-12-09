import FoundationModels
import FoundationModelsExtras
import Operations

/// Moves the folder of a skill, with all its files, from the user layer or
/// the project layer to the Trash of that layer.
///
/// The user decided that a removal is a trash (2026-12-07), thus `remove`,
/// `delete`, `rm` and `del` are aliases of the verb `trash`: the catalog table
/// of Extras gives them (`makeCatalog(singular:plural:trash:)`). The move goes to
/// `SkillWriter.trash(name:layer:)`. A copy of the skill in another layer
/// stays, and a copy in a lower layer then applies: the answer names it. The
/// writer then reloads the registry. A refused move changes no file and gives
/// a corrective message. `restore skill` puts the skill back, and only `empty
/// trash` deletes it.
public struct TrashSkill: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: one sentence that names the skill, the
    /// layer, the path in the Trash and the trash id, or a corrective message.
    public typealias Output = SkillWriteAnswer

    /// The id of the skill: the name of its folder.
    public var id: String

    /// The layer to write, `user` or `project`; `nil` is the writable
    /// layer of the highest precedence that holds the skill.
    public var layer: String?

    /// Creates a `TrashSkill` operation by directly assigning its
    /// parameters, bypassing `GeneratedContent` decoding.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - layer: The layer to write; `nil` is the writable layer of the
    ///     highest precedence that holds the skill.
    public init(id: String, layer: String? = nil) {
        self.id = id
        self.layer = layer
    }

    /// What the operation does, for the deny rules: `[.change]`. It moves the
    /// folder of a skill to the Trash and deletes nothing.
    public static let facts: [Fact] = [.change]

    /// The action this operation performs: `"trash"`.
    public static let verb = "trash"

    /// The resource this operation acts on: `"skill"`.
    public static let noun = skillOperationNoun

    /// Where a caller reaches this operation: in the GraphQL group `skills`
    /// only. A model does not see it in the tool.
    public static let exposure: Exposure = .graphQL

    /// This operation states its exposure.
    public static let statesExposure = true

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "Move a skill and all its files to the Trash of its layer, thus no session can load it. "
        + "A copy of the skill in a lower layer then applies. `\(RestoreSkill.modelOp)` puts it back, "
        + "and only `\(EmptyTrash.modelOp)` deletes it."

    /// This operation's parameters, as the resolver and schema fusion need
    /// them: `id` (required), `layer` (optional).
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(
            name: SkillWriteSupport.idKey, type: .string, required: true,
            description: SharedParameterText.id),
        SkillWriteSupport.layerParameter,
    ]

    /// Decodes a `TrashSkill` from a resolved `GeneratedContent` payload.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   missing or mistyped field.
    public init(_ content: GeneratedContent) throws {
        id = try content.value(String.self, forProperty: SkillWriteSupport.idKey)
        layer = try content.value(String?.self, forProperty: SkillWriteSupport.layerKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`, e.g. for
    /// the CLI driver's round trip back to the model-facing payload shape.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(
            requiredKey: SkillWriteSupport.idKey, requiredValue: id, optionalKey: SkillWriteSupport.layerKey,
            optionalValue: layer)
    }

    /// Moves the skill folder to the Trash, or returns a corrective message.
    ///
    /// - Parameter context: The shared context that gives the registry.
    /// - Returns: `.success(_:)` with the sentence; `.corrective(_:)` for a
    ///   bad layer, or with the tool answer of a refusal of `SkillWriter`.
    /// - Throws: A `TrashError` of the file system.
    public func execute(in context: SkillsToolContext) async throws -> SkillWriteAnswer {
        try SkillWriteSupport.answer(
            layerName: layer, absentLayer: .holder(id: id), context: context,
            write: { writer, layer in try writer.trash(name: id, layer: layer) },
            text: Self.sentence(for:))
    }

    /// The sentence of a successful `trash skill`, for example
    /// ``Moved the skill `review` from the user layer to the Trash: `/path`.``
    /// with the trash id, and the layer of the copy that applies now.
    ///
    /// - Parameter result: What the trash changed.
    /// - Returns: The sentence.
    static func sentence(for result: SkillTrashResult) -> String {
        let trashed = result.trashed
        let moved =
            "Moved the skill `\(trashed.name)` from the \(trashed.layer.rawValue) layer to the Trash: "
            + "`\(trashed.path)`. Its trash id is `\(trashed.trashID)`; `\(RestoreSkill.modelOp)` puts it back."
        guard let visible = result.visibleCopyLayer else { return moved }
        return moved + " The copy of the \(visible) layer applies now."
    }

    /// The mutation of the endpoint that runs this operation.
    static let mutation = "trashSkill"
}
