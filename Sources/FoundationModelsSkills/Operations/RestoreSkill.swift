import FoundationModels
import FoundationModelsExtras
import Operations

/// Puts a skill from the Trash back in its layer.
///
/// The restore goes to `SkillWriter.restore(name:trashID:layer:)`. With no
/// `trashID`, it puts back the newest trashed copy of the id, of the Trash of
/// `layer` or of each writable layer. A live skill of the same id in the
/// layer of the copy refuses the restore, and nothing changes: a restore never
/// merges. The writer then reloads the registry.
public struct RestoreSkill: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: one sentence that names the skill, the layer
    /// and the path, or a corrective message.
    public typealias Output = SkillWriteAnswer

    /// The id of the skill: the name of its folder before the trash.
    public var id: String

    /// The trash id of one trashed copy, or `nil` for the newest copy.
    public var trashID: String?

    /// The layer whose Trash to read, `user` or `project`; `nil` is each
    /// writable layer.
    public var layer: String?

    /// Creates a `RestoreSkill` operation by directly assigning its
    /// parameters, bypassing `GeneratedContent` decoding.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - trashID: The trash id of one trashed copy, or `nil` for the newest
    ///     copy.
    ///   - layer: The layer whose Trash to read, or `nil` for each writable
    ///     layer.
    public init(id: String, trashID: String? = nil, layer: String? = nil) {
        self.id = id
        self.trashID = trashID
        self.layer = layer
    }

    /// What the operation does, for the deny rules: `[.change]`. It moves a
    /// skill folder from the Trash back to its layer.
    public static let facts: [Fact] = [.change]

    /// The action this operation performs: `"restore"`.
    public static let verb = "restore"

    /// The resource this operation acts on: `"skill"`.
    public static let noun = skillOperationNoun

    /// Where a caller reaches this operation: in the GraphQL group `skills`
    /// only. A model does not see it in the tool.
    public static let exposure: Exposure = .graphQL

    /// This operation states its exposure.
    public static let statesExposure = true

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "Put a skill from the Trash back in its layer, thus each session can load it again. "
        + "With no `trashID`, it puts back the newest trashed copy. A skill with the same id in that layer "
        + "refuses the restore."

    /// The `GeneratedContent` property name for `trashID`.
    static let trashIDKey = "trashID"

    /// This operation's parameters, as the resolver and schema fusion need
    /// them: `id` (required), `trashID` and `layer` (optional).
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(
            name: SkillWriteSupport.idKey, type: .string, required: true,
            description: SharedParameterText.id),
        ParamMeta(
            name: trashIDKey, type: .string, required: false,
            description: "The trash id of one trashed copy of the skill, from `\(ListSkill.modelOp)` with the "
                + "filter `is:\(Trash.metadataKey)`. Leave it out for the newest copy."),
        SkillWriteSupport.layerParameter,
    ]

    /// Decodes a `RestoreSkill` from a resolved `GeneratedContent` payload.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   missing or mistyped field.
    public init(_ content: GeneratedContent) throws {
        id = try content.value(String.self, forProperty: SkillWriteSupport.idKey)
        trashID = try content.value(String?.self, forProperty: Self.trashIDKey)
        layer = try content.value(String?.self, forProperty: SkillWriteSupport.layerKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(
            required: [(SkillWriteSupport.idKey, id)],
            optional: [(Self.trashIDKey, trashID), (SkillWriteSupport.layerKey, layer)])
    }

    /// Puts the skill back, or returns a corrective message.
    ///
    /// - Parameter context: The shared context that gives the registry.
    /// - Returns: `.success(_:)` with the sentence; `.corrective(_:)` for a
    ///   bad layer, or with the tool answer of a refusal of `SkillWriter`.
    /// - Throws: A `TrashError` of the file system.
    public func execute(in context: SkillsToolContext) async throws -> SkillWriteAnswer {
        if let layer, SkillWriteSupport.writeLayer(named: layer) == nil {
            return .corrective(SkillWriteSupport.invalidLayerMessage(layer, absentSummary: Self.eachLayerSummary))
        }
        let writeLayer = layer.flatMap(SkillWriteSupport.writeLayer(named:))
        return try SkillWriteSupport.answeringCodedErrors {
            let result = try SkillWriter(registry: context.registry).restore(name: id, trashID: trashID, layer: writeLayer)
            return .success(Self.sentence(for: result))
        }
    }

    /// The sentence of a successful `restore skill`, for example
    /// ``Restored the skill `review` to the user layer: `/path`.``, with the
    /// trash ids of the copies that stay in the Trash.
    ///
    /// - Parameter result: What the restore changed.
    /// - Returns: The sentence.
    static func sentence(for result: SkillRestoreResult) -> String {
        let restored = result.restored
        let sentence = "Restored the skill `\(restored.name)` to the \(restored.layer.rawValue) layer: `\(result.path)`."
        guard !result.otherTrashIDs.isEmpty else { return sentence }
        let others = SkillWriter.quotedList(result.otherTrashIDs)
        return sentence + " The Trash still has other copies of it, with the trash id \(others)."
    }

    /// What a call with no `layer` reads, for a corrective message.
    static let eachLayerSummary = "the Trash of each layer"

    /// The mutation of the endpoint that runs this operation.
    static let mutation = "restoreSkill"
}
