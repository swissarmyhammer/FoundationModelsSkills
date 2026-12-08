import FoundationModelsExtras
import Operations

/// The outcome of a write operation of the `skills` tool (`add skill`,
/// `edit skill`, `trash skill`, `restore skill`, `empty trash`, `enable skill`,
/// `disable skill`, `tag skill`, `untag skill`): one plain-text sentence that
/// names the skill, the layer and the path, or a corrective message.
///
/// Both cases encode as one JSON string, and `SkillsCatalogTool` gives the
/// model that string as plain text (`PlainTextOperations`).
public typealias SkillWriteAnswer = CorrectiveOutcome<String>

/// The parts that `AddSkill`, `EditSkill`, `TrashSkill`, `RestoreSkill` and
/// `EmptyTrash` share: the `layer` parameter, the field parameters, the check
/// of the layer name, and the sentence of a successful write.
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
    /// thus the text gives the rule of the catalog contract for an add, for
    /// a restore and an empty of the Trash, and for each other write (D251).
    /// The `agents` tool obeys the same rule.
    internal static let layerGuide =
        "Optional. Where to write: user (the user folder, for all projects) or project "
        + "(the .skills folder of this project). With no layer, `\(AddSkill.modelOp)` writes user, "
        + "`\(RestoreSkill.modelOp)` and `\(EmptyTrash.modelOp)` read the Trash of each layer, and each other "
        + "operation writes the highest of these layers that holds the skill."

    /// The `GeneratedContent` property name for `enabled`.
    internal static let enabledKey = "enabled"

    /// The optional `enabled` parameter of `add skill` and `edit skill`, with
    /// one text that is true for the two.
    ///
    /// The text says the effect of `false`, as the first sentence of `disable
    /// skill` does.
    internal static let enabledParameter = ParamMeta(
        name: enabledKey, type: .boolean, required: false,
        description: "Whether the skill is on. False turns it off, thus no session can load it, and its files stay. "
            + "A new skill is on.")

    /// The optional `layer` parameter of each write operation.
    internal static let layerParameter = ParamMeta(
        name: layerKey, type: .string, required: false, description: layerGuide)

    /// The `GeneratedContent` property name for `description`.
    internal static let descriptionKey = "description"

    /// The `GeneratedContent` property name for `body`.
    internal static let bodyKey = "body"

    /// The optional `description` parameter of `add skill` and `edit skill`.
    internal static let descriptionParameter = ParamMeta(
        name: descriptionKey, type: .string, required: false,
        description: "The description of the skill. A new skill needs it, unless you give `content`.")

    /// The optional `body` parameter of `add skill` and `edit skill`.
    internal static let bodyParameter = ParamMeta(
        name: bodyKey, type: .string, required: false,
        description: "The Markdown body of the `SKILL.md`, with no frontmatter.")

    /// The optional `content` parameter of `add skill` and `edit skill`.
    ///
    /// `add skill` declares `content` first, thus this text is the text of
    /// the fused `content` field. The text is correct for the two
    /// operations.
    internal static let contentParameter = ParamMeta(
        name: contentKey, type: .string, required: false,
        description: "The full new text of the file. For `\(AddSkill.modelOp)`, the whole `SKILL.md`. "
            + "Give it in place of `description` and `body`.")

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
    /// - Throws: Whatever `write` throws: a failure of the file system. A
    ///   coded error of a write is a corrective (``answeringCodedErrors(_:)``).
    internal static func answer(
        layerName: String?, absentLayer: AbsentLayer, context: SkillsToolContext, sentence: Sentence,
        write: (SkillWriter, SkillWriteLayer) throws -> SkillWriteOutcome
    ) throws -> SkillWriteAnswer {
        try answer(layerName: layerName, absentLayer: absentLayer, context: context, write: write) { result in
            sentence.text(for: result)
        }
    }

    /// Reads `layerName`, runs `write` with a writer of the registry of
    /// `context`, and gives the text of its result as the answer of the tool.
    ///
    /// - Parameters:
    ///   - layerName: The `layer` value of the call, in any case, or `nil`
    ///     when the call names no layer.
    ///   - absentLayer: The layer to write when `layerName` is `nil`.
    ///   - context: The shared context that gives the registry.
    ///   - write: The write, with the writer and the layer to write.
    ///   - text: Gives the answer of a successful write.
    /// - Returns: `.success(_:)` with the text of the result; `.corrective(_:)`
    ///   for a layer name that is not a writable layer, or with the
    ///   corrective of the writer.
    /// - Throws: Whatever `write` throws: a failure of the file system. A
    ///   coded error of a write is a corrective (``answeringCodedErrors(_:)``).
    internal static func answer<Success>(
        layerName: String?, absentLayer: AbsentLayer, context: SkillsToolContext,
        write: (SkillWriter, SkillWriteLayer) throws -> CorrectiveOutcome<Success>,
        text: (Success) -> String
    ) throws -> SkillWriteAnswer {
        let writer = SkillWriter(registry: context.registry)
        let layer: SkillWriteLayer
        if let layerName {
            guard let named = writeLayer(named: layerName) else {
                return .corrective(invalidLayerMessage(layerName, absentSummary: absentLayer.summary))
            }
            layer = named
        } else {
            layer = absentLayer.layer(with: writer)
        }
        return try answeringCodedErrors {
            switch try write(writer, layer) {
            case .success(let result):
                .success(text(result))
            case .corrective(let message):
                .corrective(message)
            }
        }
    }

    /// Runs a write of the tool, and gives its answer: the sentence of a
    /// success, the corrective of the writer, or the corrective of a coded
    /// error of the write (``answeringCodedErrors(_:)``).
    ///
    /// - Parameters:
    ///   - sentence: The sentence of a successful write.
    ///   - write: The write.
    /// - Returns: The answer of the tool.
    /// - Throws: Each error of `write` that is not a coded error: a failure
    ///   of the file system.
    internal static func answer(sentence: Sentence, write: () throws -> SkillWriteOutcome) throws -> SkillWriteAnswer {
        try answeringCodedErrors { answer(sentence: sentence, outcome: try write()) }
    }

    /// Runs a write of the tool, and gives each coded error of a write
    /// (`SkillWriter.codedWriteError(_:)`) as a corrective, with the one text
    /// of a coded error (`correctiveText`).
    ///
    /// - Parameter write: The write, which gives the answer of the tool.
    /// - Returns: The answer of `write`, or the corrective of its coded error.
    /// - Throws: Each other error of `write`: a failure of the file system.
    internal static func answeringCodedErrors(_ write: () throws -> SkillWriteAnswer) throws -> SkillWriteAnswer {
        do {
            return try write()
        } catch {
            guard let coded = SkillWriter.codedWriteError(error) else { throw error }
            return .corrective(coded.correctiveText)
        }
    }

    /// The answer of the tool for the outcome of a write.
    ///
    /// - Parameters:
    ///   - sentence: The sentence of a successful write.
    ///   - outcome: The outcome of the writer.
    /// - Returns: `.success(_:)` with the sentence, or `.corrective(_:)` with
    ///   the corrective of the writer.
    internal static func answer(sentence: Sentence, outcome: SkillWriteOutcome) -> SkillWriteAnswer {
        switch outcome {
        case .success(let result):
            .success(sentence.text(for: result))
        case .corrective(let message):
            .corrective(message)
        }
    }

    /// The other name of the user layer. The tool reads it for each noun of
    /// the catalog contract (D251).
    private static let userLayerAlias = "everywhere"

    /// The writable layer that a `layer` value names, in any case.
    ///
    /// - Parameter name: The `layer` value of a call.
    /// - Returns: The layer, or `nil` when the value names no writable layer.
    internal static func writeLayer(named name: String) -> SkillWriteLayer? {
        let key = name.lowercased()
        return key == userLayerAlias ? .user : SkillWriteLayer(rawValue: key)
    }

    /// The corrective message for a `layer` value that is not a writable
    /// layer.
    ///
    /// - Parameters:
    ///   - name: The refused value.
    ///   - absentSummary: What the same call with no `layer` writes.
    /// - Returns: The message, which names each writable layer and what a
    ///   call with no layer writes.
    internal static func invalidLayerMessage(_ name: String, absentSummary: String) -> String {
        let layers = SkillWriteLayer.allCases.map { "`\($0.rawValue)`" }.joined(separator: " or ")
        return "The layer `\(name)` is not valid. Give \(layers), or leave it out for \(absentSummary)."
    }
}
