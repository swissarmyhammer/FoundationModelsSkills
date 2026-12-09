import FoundationModelsExtras

/// The fields of one write of a skill, as `add skill` and `edit skill` of the
/// `skills` tool and `addSkill` and `updateSkill` of the endpoint take them
/// (D251).
///
/// A call gives the full text of one file (`content`), or the separate
/// fields, and not the two. `addTags` and `removeTags` come only from
/// `updateSkill` of the endpoint; the tool changes the tags with `tag skill`
/// and `untag skill`.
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

    /// The tags to add, or `nil` when the call does not give them.
    var addTags: [String]?

    /// The tags to remove, or `nil` when the call does not give them.
    var removeTags: [String]?

    /// Whether the call gives no field at all.
    var isEmpty: Bool {
        self == SkillWriteFields()
    }

    /// Whether the call gives a field that is one part of the `SKILL.md`.
    fileprivate var hasSeparateField: Bool {
        description != nil || body != nil || enabled != nil || hasTagField
    }

    /// Whether the call gives `addTags` or `removeTags`.
    private var hasTagField: Bool {
        addTags != nil || removeTags != nil
    }

    /// Whether the call changes only the facts that the facts file of the
    /// user layer can keep for a read-only skill: `enabled` and the tags.
    var changesOnlyFacts: Bool {
        (enabled != nil || hasTagField) && description == nil && body == nil && content == nil && path == nil
    }

    /// The checked change of the tags of the call.
    ///
    /// - Returns: The change, or `nil` when the call gives no tag field.
    /// - Throws: `TagEditError` when `CatalogTags.edit(add:remove:)` refuses
    ///   the change.
    func tagEdit() throws(TagEditError) -> SkillTagEdit? {
        guard hasTagField else { return nil }
        return try SkillTagEdit(add: addTags ?? [], remove: removeTags ?? [])
    }

    /// A combination of fields that is not permitted.
    enum Conflict: Sendable, Equatable {
        /// `content` with `addTags` or `removeTags`.
        case contentWithTags

        /// `content` with a separate field.
        case contentWithSeparateFields

        /// `path` with no `content`.
        case pathWithoutContent

        /// The text for a model: what is wrong, and how to correct the call.
        var correction: String {
            switch self {
            case .contentWithTags:
                "The new content holds the key tags; give the tags there, or change them in a call of their own."
            case .contentWithSeparateFields:
                "`content` is the full text of the file. Give `content`, or give the separate fields "
                    + "(`description`, `body`, `enabled`, the tags), and not the two."
            case .pathWithoutContent:
                "`path` names the file that `content` goes to. Give `content`, or leave `path` out."
            }
        }
    }

    /// Refuses a combination of fields that is not permitted. `add` and
    /// `edit` call it first.
    ///
    /// - Throws: ``SkillRefusal/fieldConflict(_:)`` with the combination.
    fileprivate func checkedConflict() throws(SkillRefusal) {
        if let conflict {
            throw .fieldConflict(conflict)
        }
    }

    /// The combination of the call that is not permitted, or `nil`.
    private var conflict: Conflict? {
        if content != nil, hasTagField {
            return .contentWithTags
        }
        if content != nil, hasSeparateField {
            return .contentWithSeparateFields
        }
        if path != nil, content == nil {
            return .pathWithoutContent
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
    /// - Returns: The file that the write made.
    /// - Throws: `SkillRefusal` for a refused write, or whatever the YAML
    ///   emitter or the file system throws.
    func add(name: String, fields: SkillWriteFields, layer: SkillWriteLayer) throws -> SkillWriteResult {
        try fields.checkedConflict()
        if let content = fields.content {
            return try add(name: name, skillMarkdown: content, layer: layer)
        }
        guard let description = fields.description else {
            throw SkillRefusal.missingDescription
        }
        let text = try SkillFileText.make(
            name: name, description: description, body: fields.body ?? "", enabled: fields.enabled)
        return try add(name: name, skillMarkdown: text, layer: layer)
    }

    /// Changes a skill with `fields`. The tool and the endpoint both write
    /// through this function, thus the two obey the same rules. One case is
    /// different: the endpoint does not call it with no field, and gives the
    /// skill as it is. The tool refuses the call.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - fields: `content` with an optional `path`, or the separate fields.
    ///   - layer: The layer to write.
    /// - Returns: The file that the write changed.
    /// - Throws: `SkillRefusal` or `TagEditError` for a refused write, or
    ///   whatever the YAML emitter or the file system throws.
    func edit(name: String, fields: SkillWriteFields, layer: SkillWriteLayer) throws -> SkillWriteResult {
        try fields.checkedConflict()
        if let content = fields.content {
            return try edit(
                name: name, path: fields.path ?? SkillDiscovery.skillFileName, content: content, layer: layer)
        }
        guard fields.hasSeparateField else {
            throw SkillRefusal.noChange
        }
        return try update(
            name: name, description: fields.description, body: fields.body, enabled: fields.enabled,
            tagEdit: try fields.tagEdit(), layer: layer)
    }
}
