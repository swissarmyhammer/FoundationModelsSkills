import FoundationModels
import FoundationModelsExtras
import Operations

/// Deletes skills in the Trash for good. It is the only operation of the
/// `skills` tool that deletes a skill.
///
/// The delete goes to `SkillWriter.emptyTrash(ids:layer:)`. With no `ids`,
/// it deletes each trashed skill; with no `layer`, it empties the Trash of
/// each writable layer. It empties the Trash of the skills only. The answer
/// gives the count and the ids. The catalog does not change, thus no reload
/// follows.
public struct EmptyTrash: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: one sentence that gives the count and the
    /// ids of the deleted skills, or a corrective message.
    public typealias Output = SkillWriteAnswer

    /// The trashed skills to delete, or `nil` for each trashed skill. The id
    /// of a skill selects each trashed copy of it, and a trash id selects one
    /// copy.
    public var ids: [String]?

    /// The layer whose Trash to empty, `user` or `project`; `nil` is each
    /// writable layer.
    public var layer: String?

    /// Creates an `EmptyTrash` operation by directly assigning its
    /// parameters, bypassing `GeneratedContent` decoding.
    ///
    /// - Parameters:
    ///   - ids: The ids of the trashed skills to delete, or `nil` for each
    ///     trashed skill.
    ///   - layer: The layer whose Trash to empty, or `nil` for each writable
    ///     layer.
    public init(ids: [String]? = nil, layer: String? = nil) {
        self.ids = ids
        self.layer = layer
    }

    /// What the operation does, for the deny rules: `[.delete]`. It deletes
    /// skill folders for good.
    public static let facts: [Fact] = [.delete]

    /// A call with no `op` never runs this operation. Each of its parameters
    /// is optional, thus an empty payload fits it, and with no `ids` it
    /// deletes each trashed skill. Only a call that names `empty trash` runs
    /// it.
    public static let isInferable = false

    /// The action this operation performs: `"empty"`.
    public static let verb = "empty"

    /// The resource this operation acts on: `"trash"`.
    public static let noun = "trash"

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "Delete skills in the Trash for good, with no way to restore them. "
        + "With no `ids`, it deletes each skill in the Trash; with no `layer`, it empties the Trash of each layer."

    /// The `GeneratedContent` property name for `ids`.
    private static let idsKey = "ids"

    /// This operation's parameters, as the resolver and schema fusion need
    /// them: `ids` and `layer`, both optional.
    ///
    /// The noun of this operation is `trash`, not `skill`, thus the resolver
    /// gives its parameters no alias of the table of the noun `skill`. The
    /// endpoint takes the aliases of that table for `emptyTrash` (`id` for
    /// `ids`, `source` and `target` for `layer`), thus each parameter declares
    /// them, from the same table. When the shared table of the noun `trash` of
    /// Extras (`NounAliasTable.trash`, lane O) is on Extras main, these
    /// aliases go.
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(
            name: idsKey, type: .array(of: .string), required: false,
            description: "The skills in the Trash to delete. The id of a skill deletes each of its trashed "
                + "copies, and a trash id deletes one copy. Leave it out to delete each skill in the Trash.",
            aliases: NounAliasTable.skill.operationParameters[verb]?[idsKey] ?? []),
        ParamMeta(
            name: SkillWriteSupport.layerKey, type: .string, required: false,
            description: SkillWriteSupport.layerGuide,
            aliases: NounAliasTable.skillAliases(ofParameter: SkillWriteSupport.layerKey)),
    ]

    /// Decodes an `EmptyTrash` from a resolved `GeneratedContent` payload.
    ///
    /// A mistyped `ids` throws, thus it never reads as no `ids`, which would
    /// delete each trashed skill.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   mistyped field.
    public init(_ content: GeneratedContent) throws {
        ids = try content.value([String]?.self, forProperty: Self.idsKey)
        layer = try content.value(String?.self, forProperty: SkillWriteSupport.layerKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(
            required: [], optional: [(Self.idsKey, ids), (SkillWriteSupport.layerKey, layer)])
    }

    /// Deletes the trashed skills, or returns a corrective message.
    ///
    /// - Parameter context: The shared context that gives the registry.
    /// - Returns: `.success(_:)` with the sentence; `.corrective(_:)` for a
    ///   bad layer, or with the corrective of `SkillWriter`.
    /// - Throws: A `TrashError` of the file system.
    public func execute(in context: SkillsToolContext) async throws -> SkillWriteAnswer {
        if let layer, SkillWriteSupport.writeLayer(named: layer) == nil {
            return .corrective(
                SkillWriteSupport.invalidLayerMessage(layer, absentSummary: RestoreSkill.eachLayerSummary))
        }
        let writeLayer = layer.flatMap(SkillWriteSupport.writeLayer(named:))
        switch try SkillWriter(registry: context.registry).emptyTrash(ids: ids, layer: writeLayer) {
        case .success(let result):
            return .success(Self.sentence(for: result))
        case .corrective(let message):
            return .corrective(message)
        }
    }

    /// The sentence of a successful `empty trash`: the count, the id of each
    /// deleted skill with its layer and its trash id, the folders of the Trash
    /// that were not a readable entry, and the ids that the Trash did not hold.
    ///
    /// - Parameter result: What the empty deleted.
    /// - Returns: The sentence.
    static func sentence(for result: SkillEmptyTrashResult) -> String {
        let missing =
            result.missingIDs.isEmpty
            ? "" : " Not in the Trash: \(SkillWriter.quotedList(result.missingIDs))."
        guard result.count > 0 else {
            return "The Trash has no skill, thus nothing was deleted." + missing
        }
        let skills = result.deleted.map { skill in
            "`\(skill.name)` (\(skill.layer.rawValue) layer, trash id `\(skill.trashID)`)"
        }
        let folders = result.unreadablePaths.map { "the folder `\($0)`, which was not a readable skill" }
        return "Deleted these skills in the Trash for good (\(result.count) in all): "
            + "\((skills + folders).joined(separator: ", "))." + missing
    }

    /// The mutation of the endpoint that runs this operation.
    static let mutation = "emptyTrash"
}
