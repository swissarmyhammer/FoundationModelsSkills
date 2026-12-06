/// The fields of one write of a skill, as `add skill` and `edit skill` of the
/// `skills` tool and `addSkill` and `updateSkill` of the endpoint take them
/// (D251).
///
/// A call gives the full text of one file (`content`), or the separate
/// fields, and not the two.
struct SkillWriteFields: Sendable, Equatable {
    /// The description, or `nil` when the call does not give it.
    var description: String?

    /// The Markdown body, or `nil` when the call does not give it.
    var body: String?

    /// Whether the skill is on, or `nil` when the call does not give it.
    var enabled: Bool?

    /// The full text of one file, or `nil` when the call does not give it.
    var content: String?

    /// The path of the file that `content` goes to, relative to the skill
    /// folder; `nil` is `SKILL.md`.
    var path: String?

    /// Whether the call gives no field at all.
    var isEmpty: Bool {
        self == SkillWriteFields()
    }

    /// Whether the call gives a field that is one part of the `SKILL.md`.
    fileprivate var hasSeparateField: Bool {
        description != nil || body != nil || enabled != nil
    }

    /// The corrective of a combination that is not permitted, or `nil`.
    fileprivate var conflictMessage: String? {
        if content != nil, hasSeparateField {
            return "`content` is the full text of the file. Give `content`, or give the separate fields "
                + "(`description`, `body`, `enabled`), and not the two."
        }
        if path != nil, content == nil {
            return "`path` names the file that `content` goes to. Give `content`, or leave `path` out."
        }
        return nil
    }
}

extension SkillWriter {
    /// Makes a new skill from `fields`. The tool and the endpoint both write
    /// through this function, thus the two obey the same rules.
    ///
    /// - Parameters:
    ///   - name: The name of the new skill.
    ///   - fields: `content`, or `description` with an optional `body` and an
    ///     optional `enabled`.
    ///   - layer: The layer to write.
    /// - Returns: The file that the write made, or a corrective message.
    /// - Throws: Whatever the YAML emitter or the file system throws.
    func add(name: String, fields: SkillWriteFields, layer: SkillWriteLayer) throws -> SkillWriteOutcome {
        if let message = fields.conflictMessage {
            return .corrective(message)
        }
        if let content = fields.content {
            return try add(name: name, skillMarkdown: content, layer: layer)
        }
        guard let description = fields.description else {
            return .corrective(
                "A new skill needs a description. Give `description` and `body`, or give `content`: the full text "
                    + "of the `\(SkillDiscovery.skillFileName)`.")
        }
        let text = try SkillFileText.make(
            name: name, description: description, body: fields.body ?? "", enabled: fields.enabled)
        return try add(name: name, skillMarkdown: text, layer: layer)
    }

    /// Changes a skill with `fields`. The tool and the endpoint both write
    /// through this function, thus the two obey the same rules. One case is
    /// different: the endpoint does not call it with no field, and gives the
    /// skill as it is. The tool gives the model a corrective.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - fields: `content` with an optional `path`, or the separate fields.
    ///   - layer: The layer to write.
    /// - Returns: The file that the write changed, or a corrective message.
    /// - Throws: Whatever the YAML emitter or the file system throws.
    func edit(name: String, fields: SkillWriteFields, layer: SkillWriteLayer) throws -> SkillWriteOutcome {
        if let message = fields.conflictMessage {
            return .corrective(message)
        }
        if let content = fields.content {
            return try edit(
                name: name, path: fields.path ?? SkillDiscovery.skillFileName, content: content, layer: layer)
        }
        guard fields.hasSeparateField else {
            return .corrective(
                "The call changes nothing. Give `description` or `body`, or give `content`: the full new text of "
                    + "the file.")
        }
        return try update(
            name: name, description: fields.description, body: fields.body, enabled: fields.enabled, layer: layer)
    }
}
