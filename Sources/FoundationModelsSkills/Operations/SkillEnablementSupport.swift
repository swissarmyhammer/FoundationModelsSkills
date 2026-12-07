import FoundationModels
import Operations

/// The parts that `EnableSkill` and `DisableSkill` share: the `id` payload
/// and the write of `enabled`.
internal enum SkillEnablementSupport {
    /// The payload of an operation that has only an `id`.
    ///
    /// - Parameter id: The id of the skill.
    /// - Returns: The payload.
    internal static func content(id: String) -> GeneratedContent {
        GeneratedContent(properties: [SkillWriteSupport.idKey: id])
    }

    /// Turns the skill `id` on or off through
    /// `SkillWriter.setEnabled(_:name:)`.
    ///
    /// A writable skill gets the `enabled` key in its `SKILL.md`, in the
    /// writable layer of the highest precedence that holds the skill. A
    /// read-only skill, which only a `defaults` or a `marketplace` layer
    /// holds, gets the `enabled` value in the facts file of the user layer.
    /// When no layer holds the skill, the corrective of the writer tells the
    /// model what to do.
    ///
    /// - Parameters:
    ///   - isEnabled: The value to write.
    ///   - id: The id of the skill.
    ///   - context: The shared context that gives the registry.
    ///   - sentence: The sentence of a successful write.
    /// - Returns: `.success(_:)` with the sentence, or `.corrective(_:)` with
    ///   the corrective of the writer, or with the code and the message of a
    ///   coded error of the write, for example `UNEDITABLE_FILE`.
    /// - Throws: Whatever the YAML emitter or the file system throws.
    internal static func write(
        _ isEnabled: Bool, id: String, context: SkillsToolContext, sentence: SkillWriteSupport.Sentence
    ) throws -> SkillWriteAnswer {
        let writer = SkillWriter(registry: context.registry)
        return try SkillWriteSupport.answeringCodedErrors {
            SkillWriteSupport.answer(sentence: sentence, outcome: try writer.setEnabled(isEnabled, name: id))
        }
    }
}
