import FoundationModels
import Operations

/// The parts that `EnableSkill` and `DisableSkill` share: the `id` payload
/// and the write of the `enabled` key.
internal enum SkillEnablementSupport {
    /// The payload of an operation that has only an `id`.
    ///
    /// - Parameter id: The id of the skill.
    /// - Returns: The payload.
    internal static func content(id: String) -> GeneratedContent {
        GeneratedContent(properties: [SkillWriteSupport.idKey: id])
    }

    /// Writes the `enabled` key of the `SKILL.md` of `id`, in the writable
    /// layer of the highest precedence that holds the skill.
    ///
    /// When no writable layer holds the skill, the writer gets the default
    /// layer, and its corrective tells the model what to do: a skill that
    /// only a read-only layer holds needs a copy from `add`.
    ///
    /// - Parameters:
    ///   - isEnabled: The value to write.
    ///   - id: The id of the skill.
    ///   - context: The shared context that gives the registry.
    ///   - sentence: The sentence of a successful write.
    /// - Returns: `.success(_:)` with the sentence, or `.corrective(_:)` with
    ///   the corrective of the writer.
    /// - Throws: Whatever the YAML emitter or the file system throws.
    internal static func write(
        _ isEnabled: Bool, id: String, context: SkillsToolContext, sentence: SkillWriteSupport.Sentence
    ) throws -> SkillWriteAnswer {
        let writer = SkillWriter(registry: context.registry)
        let outcome = try writer.update(
            name: id, description: nil, body: nil, enabled: isEnabled,
            layer: writer.writableLayer(holding: id) ?? .default)
        switch outcome {
        case .success(let result):
            return .success(sentence.text(for: result))
        case .corrective(let message):
            return .corrective(message)
        }
    }
}
