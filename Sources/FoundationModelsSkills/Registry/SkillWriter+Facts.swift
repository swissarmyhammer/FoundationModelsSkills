import FoundationModelsExtras

// The rule of storage of the tags and of `enabled` (the tags design of
// FoundationModelsExtras):
//
// - A WRITABLE skill, which the user layer or the project layer holds, keeps
//   its tags and its `enabled` key in its own `SKILL.md`. The writer changes
//   that file by lines (`FrontmatterLineEdit`), and each other byte stays.
// - A READ-ONLY skill, which only a `defaults` or a `marketplace` layer
//   holds, keeps its tags and its `enabled` value in the facts file of the
//   user layer (`SkillFactsFile`). `CatalogItemFacts` of Extras edits that
//   file by lines, and makes it when it is absent.
//
// The tool (`enable skill`, `disable skill`, `tag skill`, `untag skill`,
// `edit skill`) and the endpoint (`updateSkill`) write through the functions
// of this extension, thus the two obey the same rule.

extension SkillWriter {
    /// Whether only read-only layers hold the skill folder of `name`.
    ///
    /// - Parameter name: The name of the skill.
    /// - Returns: `true` when a layer holds the folder and no writable layer
    ///   holds it.
    func isReadOnly(_ name: String) -> Bool {
        !holders(of: name).isEmpty && writableLayer(holding: name) == nil
    }

    /// Turns the skill `name` on or off.
    ///
    /// A writable skill gets the `enabled` key in its `SKILL.md`, in the
    /// writable layer of the highest precedence that holds it. A read-only
    /// skill gets the `enabled` value in the facts file. A name that no layer
    /// holds gets the corrective of the writer for the default layer.
    ///
    /// - Parameters:
    ///   - isEnabled: The value to write.
    ///   - name: The name of the skill.
    /// - Returns: The file that the write changed, or a corrective message.
    /// - Throws: Whatever the YAML emitter or the file system throws.
    func setEnabled(_ isEnabled: Bool, name: String) throws -> SkillWriteOutcome {
        guard isReadOnly(name) else {
            return try update(
                name: name, description: nil, body: nil, enabled: isEnabled,
                layer: writableLayer(holding: name) ?? .default)
        }
        return try writeFacts(name: name, enabled: isEnabled, tagEdit: nil)
    }

    /// Adds tags to the skill `name`, removes tags from it, or the two.
    ///
    /// A writable skill gets the change in the top-level `tags` key of its
    /// `SKILL.md`, in the writable layer of the highest precedence that holds
    /// it. A read-only skill gets the change in the facts file.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - add: The tags to add.
    ///   - remove: The tags to remove. A tag of the skill that is the same
    ///     tag by `TagKey`, in another spelling, goes too.
    /// - Returns: The file that the write changed, or a corrective message:
    ///   also for a change that `CatalogTags.edit(add:remove:)` refuses.
    /// - Throws: Whatever the YAML emitter or the file system throws.
    func changeTags(name: String, add: [String], remove: [String]) throws -> SkillWriteOutcome {
        let tagEdit: SkillTagEdit
        do throws(TagEditError) {
            tagEdit = try SkillTagEdit(add: add, remove: remove)
        } catch {
            return .corrective(SkillTagEdit.refusalMessage(error))
        }
        guard isReadOnly(name) else {
            return try update(
                name: name, description: nil, body: nil, enabled: nil, tagEdit: tagEdit,
                layer: writableLayer(holding: name) ?? .default)
        }
        return try writeFacts(name: name, enabled: nil, tagEdit: tagEdit)
    }

    /// The write of `fields` to the facts file, for a read-only skill whose
    /// change the facts file can keep.
    ///
    /// `edit skill` and `updateSkill` call it first when the call names no
    /// layer. A call that changes the description, the body or a file of a
    /// read-only skill is not a facts change: it gets the refusal of a
    /// read-only skill, as before.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - fields: The fields of the call.
    /// - Returns: The outcome of the facts write, or `nil` when the write
    ///   does not go to the facts file: `fields` changes more than `enabled`
    ///   and the tags, or a writable layer holds the skill.
    /// - Throws: Whatever the file system throws.
    func factsEdit(name: String, fields: SkillWriteFields) throws -> SkillWriteOutcome? {
        guard fields.changesOnlyFacts, isReadOnly(name) else { return nil }
        let tagEdit: SkillTagEdit?
        do throws(TagEditError) {
            tagEdit = try fields.tagEdit()
        } catch {
            return .corrective(SkillTagEdit.refusalMessage(error))
        }
        return try writeFacts(name: name, enabled: fields.enabled, tagEdit: tagEdit)
    }

    /// Writes the facts of the read-only skill `name` into the facts file,
    /// and then reloads the registry.
    ///
    /// - Parameters:
    ///   - name: The name of the skill: its key in the facts file.
    ///   - enabled: The `enabled` value, or `nil` for no change.
    ///   - tagEdit: The tags to add and to remove, or `nil` for no change.
    /// - Returns: The facts file, in the user layer, or a corrective message
    ///   when the registry has no user layer.
    /// - Throws: Whatever `CatalogItemFacts` throws when it reads or writes
    ///   the file.
    private func writeFacts(name: String, enabled: Bool?, tagEdit: SkillTagEdit?) throws -> SkillWriteOutcome {
        guard let fileURL = SkillFactsFile.url(in: registry.layers) else {
            return .corrective(Self.missingFactsFileMessage(name))
        }
        let facts = CatalogItemFacts(fileURL: fileURL)
        if let enabled {
            try facts.setEnabled(enabled, of: name)
        }
        if let tagEdit, !tagEdit.add.isEmpty {
            try facts.addTags(tagEdit.add, to: name)
        }
        if let tagEdit, !tagEdit.remove.isEmpty {
            try facts.removeTags(tagEdit.remove, from: name)
        }
        registry.reload()
        return .success(SkillWriteResult(name: name, layer: .user, path: fileURL.path))
    }

    /// The corrective of a facts write in a registry with no user layer. No
    /// file changes.
    ///
    /// - Parameter name: The name of the skill.
    /// - Returns: The message: what is wrong, and what the person can do.
    private static func missingFactsFileMessage(_ name: String) -> String {
        "The skill `\(name)` is only in a read-only layer, and this registry has no \(SkillWriteLayer.user.rawValue) "
            + "layer for the facts file `\(SkillFactsFile.fileName)`. To change the skill, use `add` with the name "
            + "`\(name)` in a writable layer: that copy overrides it."
    }
}
