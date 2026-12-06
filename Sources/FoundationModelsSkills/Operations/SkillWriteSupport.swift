import Operations

/// The outcome of a write operation of the `skills` tool (`add skill`,
/// `edit skill`, `remove skill`, `enable skill`, `disable skill`): one plain-text sentence that names the
/// skill, the layer and the path, or a corrective message.
///
/// Both cases encode as one JSON string, and `SkillsCatalogTool` gives the
/// model that string as plain text (`PlainTextOperations`).
public typealias SkillWriteAnswer = CorrectiveOutcome<String>

/// The parts that `AddSkill`, `EditSkill` and `RemoveSkill` share: the
/// `layer` parameter, the `content` parameter, the check of the layer name,
/// and the sentence of a successful write.
///
/// Each write goes to `SkillWriter`. This type only reads the `layer` value
/// and turns the outcome of the writer into the answer of the tool.
internal enum SkillWriteSupport {
    /// The `GeneratedContent` property name for `id`.
    internal static let idKey = "id"

    /// The `GeneratedContent` property name for `content`.
    internal static let contentKey = "content"

    /// The `GeneratedContent` property name for `layer`.
    internal static let layerKey = "layer"

    /// The guide text of `layer`.
    ///
    /// One `layer` field of the fused schema serves each write operation,
    /// thus the text gives the rule of the catalog contract for an add and
    /// for each other write (D251). The `agents` tool obeys the same rule.
    internal static let layerGuide =
        "Optional. Where to write: user (the user folder, for all projects) or project "
        + "(the .skills folder of this project). With no layer, add skill writes user, and each other "
        + "operation writes the highest of these layers that holds the skill."

    /// The optional `layer` parameter of each write operation.
    internal static let layerParameter = ParamMeta(
        name: layerKey, type: .string, required: false, description: layerGuide)

    /// The required `content` parameter of `add skill` and `edit skill`.
    ///
    /// `add skill` declares `content` first, thus this text is the text of
    /// the fused `content` field. The text is correct for the two
    /// operations.
    internal static let contentParameter = ParamMeta(
        name: contentKey, type: .string, required: true,
        description: "The full new text of the file. For `add skill`, the whole `SKILL.md`.")

    /// The sentence of a successful write, for example
    /// ``Added the skill `review` to the user layer: `/path/review/SKILL.md`.``
    internal struct Sentence: Sendable {
        /// The first word of the sentence: what the write did.
        internal let action: String

        /// The word between the skill and the layer.
        internal let preposition: String

        /// The sentence for `result`.
        ///
        /// - Parameter result: What the write changed.
        /// - Returns: One sentence that names the skill, the layer and the
        ///   path.
        internal func text(for result: SkillWriteResult) -> String {
            "\(action) the skill `\(result.name)` \(preposition) the \(result.layer.rawValue) layer: `\(result.path)`."
        }
    }

    /// The layer of a write that names no layer (D251).
    internal enum AbsentLayer: Sendable {
        /// ``SkillWriteLayer/default``: the layer of an add.
        case userLayer

        /// The writable layer of the highest precedence that holds the skill
        /// with this id: the layer of each other write.
        case holder(id: String)

        /// The layer that the write changes.
        ///
        /// - Parameter writer: The writer of the registry.
        /// - Returns: The layer. When no writable layer holds the skill, it is
        ///   ``SkillWriteLayer/default``, and the writer then refuses the
        ///   write with its corrective for a layer that does not hold it.
        internal func layer(with writer: SkillWriter) -> SkillWriteLayer {
            switch self {
            case .userLayer: .default
            case .holder(let id): writer.writableLayer(holding: id) ?? .default
            }
        }

        /// What a call with no layer writes, for a corrective message.
        internal var summary: String {
            switch self {
            case .userLayer: "`\(SkillWriteLayer.default.rawValue)`"
            case .holder: "the highest of these layers that holds the skill"
            }
        }
    }

    /// Reads `layerName`, runs `write` with a writer of the registry of
    /// `context`, and gives the answer of the tool.
    ///
    /// - Parameters:
    ///   - layerName: The `layer` value of the call, in any case, or `nil`
    ///     when the call names no layer.
    ///   - absentLayer: The layer to write when `layerName` is `nil`.
    ///   - context: The shared context that gives the registry.
    ///   - sentence: The sentence of a successful write.
    ///   - write: The write, with the writer and the layer to write.
    /// - Returns: `.success(_:)` with the sentence; `.corrective(_:)` for a
    ///   layer name that is not a writable layer, or with the corrective of
    ///   the writer.
    /// - Throws: Whatever `write` throws: a failure of the file system.
    internal static func answer(
        layerName: String?, absentLayer: AbsentLayer, context: SkillsToolContext, sentence: Sentence,
        write: (SkillWriter, SkillWriteLayer) throws -> SkillWriteOutcome
    ) rethrows -> SkillWriteAnswer {
        let writer = SkillWriter(registry: context.registry)
        let layer: SkillWriteLayer
        if let layerName {
            guard let named = SkillWriteLayer(rawValue: layerName.lowercased()) else {
                return .corrective(invalidLayerMessage(layerName, absentLayer: absentLayer))
            }
            layer = named
        } else {
            layer = absentLayer.layer(with: writer)
        }
        switch try write(writer, layer) {
        case .success(let result):
            return .success(sentence.text(for: result))
        case .corrective(let message):
            return .corrective(message)
        }
    }

    /// The corrective message for a `layer` value that is not a writable
    /// layer.
    ///
    /// - Parameters:
    ///   - name: The refused value.
    ///   - absentLayer: The layer of the same call with no `layer`.
    /// - Returns: The message, which names each writable layer and what a
    ///   call with no layer writes.
    private static func invalidLayerMessage(_ name: String, absentLayer: AbsentLayer) -> String {
        let layers = SkillWriteLayer.allCases.map { "`\($0.rawValue)`" }.joined(separator: " or ")
        return "The layer `\(name)` is not valid. Give \(layers), or leave it out for "
            + "\(absentLayer.summary)."
    }
}
