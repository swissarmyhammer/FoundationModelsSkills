import Foundation
import FoundationModelsExtras

// The rule of storage of the tags and of `enabled` (`docs/SHARED-SURFACES.md`
// of FoundationModelsExtras, section "Tags"):
//
// - A WRITABLE skill, which the user layer or the project layer holds, keeps
//   its tags and its `enabled` key in its own `SKILL.md`. The writer changes
//   that file by lines (`FrontmatterLineEdit`), and each other byte stays. A
//   write with tags is ONE call of `CatalogTags.write(id:itemFile:changes:tags:facts:)`
//   of Extras (`SkillWriter.update`): the field changes and the tags in one
//   line edit of the file, and a removed tag also from the facts entry.
//   Extras orders the two writes; this package orders none. `untag` of a tag
//   that only the `metadata` map of the file has refuses the call.
// - A READ-ONLY skill, which only a `defaults` or a `marketplace` layer
//   holds, takes no write to its file. Its tags and its `enabled` value go to
//   the facts file of the highest user layer (`SkillFactsFile`), through
//   `CatalogItemFacts`. `untag` of a tag that the read-only FILE has refuses
//   the whole call, also when the facts entry has the same tag, and nothing
//   changes.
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
    /// holds gets the refusal of the writer for the default layer.
    ///
    /// - Parameters:
    ///   - isEnabled: The value to write.
    ///   - name: The name of the skill.
    /// - Returns: The file that the write changed.
    /// - Throws: `SkillRefusal` for a refused write, or whatever the YAML
    ///   emitter or the file system throws.
    func setEnabled(_ isEnabled: Bool, name: String) throws -> SkillWriteResult {
        try routeWrite(name: name, enabled: isEnabled, tagEdit: nil)
    }

    /// Adds tags to the skill `name`, removes tags from it, or the two.
    ///
    /// A writable skill gets the change in the top-level `tags` key of its
    /// `SKILL.md`, in the writable layer of the highest precedence that holds
    /// it, and a removed tag also leaves its facts entry. A read-only skill
    /// gets the change in the facts file.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - add: The tags to add.
    ///   - remove: The tags to remove. A tag of the skill that is the same
    ///     tag by `TagKey`, in another spelling, goes too.
    /// - Returns: The file that the write changed.
    /// - Throws: `TagEditError` for a change that `CatalogTags.edit(add:remove:)`
    ///   refuses, `SkillRefusal` for another refused write (also a removal of
    ///   a tag of a read-only file), or whatever the YAML emitter or the file
    ///   system throws.
    func changeTags(name: String, add: [String], remove: [String]) throws -> SkillWriteResult {
        try routeWrite(name: name, enabled: nil, tagEdit: try SkillTagEdit(add: add, remove: remove))
    }

    /// Writes `enabled`, a tag change, or the two, by the rule of storage:
    /// into the `SKILL.md` of a writable skill, in the writable layer of the
    /// highest precedence that holds it, or into the facts file for a
    /// read-only skill.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - enabled: The `enabled` value, or `nil` for no change.
    ///   - tagEdit: The tags to add and to remove, or `nil` for no change.
    /// - Returns: The file that the write changed.
    /// - Throws: `SkillRefusal` for a refused write, or whatever the YAML
    ///   emitter, the file system or the shared write throws.
    private func routeWrite(name: String, enabled: Bool?, tagEdit: SkillTagEdit?) throws -> SkillWriteResult {
        guard isReadOnly(name) else {
            return try update(
                name: name, description: nil, body: nil, enabled: enabled, tagEdit: tagEdit,
                layer: writableLayer(holding: name) ?? .default)
        }
        return try writeFacts(name: name, enabled: enabled, tagEdit: tagEdit)
    }

    /// The write of `fields` to the facts file, for a read-only skill whose
    /// change the facts file can keep.
    ///
    /// `edit skill` and `updateSkill` call it first, thus the two route an
    /// edit to the facts file by one rule: only a call that names no layer
    /// goes there. A call that changes the description, the body or a file
    /// of a read-only skill is not a facts change: it gets the refusal of a
    /// read-only skill, as before.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - fields: The fields of the call.
    ///   - namesLayer: Whether the call names a layer.
    /// - Returns: The outcome of the facts write, or `nil` when the write
    ///   does not go to the facts file: the call names a layer, `fields`
    ///   changes more than `enabled` and the tags, or a writable layer holds
    ///   the skill.
    /// - Throws: `TagEditError` or `SkillRefusal` for a refused write, or
    ///   whatever the file system throws.
    func factsEdit(name: String, fields: SkillWriteFields, namesLayer: Bool) throws -> SkillWriteResult? {
        guard !namesLayer, fields.changesOnlyFacts, isReadOnly(name) else { return nil }
        return try writeFacts(name: name, enabled: fields.enabled, tagEdit: try fields.tagEdit())
    }

    /// Writes the facts of the read-only skill `name` into the facts file,
    /// and then reloads the registry.
    ///
    /// A removal of a tag that the read-only `SKILL.md` has refuses the whole
    /// call before any write.
    ///
    /// - Parameters:
    ///   - name: The name of the skill: its key in the facts file.
    ///   - enabled: The `enabled` value, or `nil` for no change.
    ///   - tagEdit: The tags to add and to remove, or `nil` for no change.
    /// - Returns: The facts file, in the user layer.
    /// - Throws: ``SkillRefusal/noFactsFile(name:change:)`` when the registry
    ///   has no user layer, ``SkillRefusal/readOnlyTag(tag:name:)`` when the
    ///   read-only file has a tag to remove, or whatever `CatalogItemFacts`
    ///   throws when it writes the file.
    private func writeFacts(name: String, enabled: Bool?, tagEdit: SkillTagEdit?) throws -> SkillWriteResult {
        guard let fileURL = SkillFactsFile.url(in: registry.layers),
            let facts = SkillFactsFile.facts(in: registry.layers)
        else {
            // A call that changes the tags gives `.tags`, also when it
            // changes `enabled` too.
            throw SkillRefusal.noFactsFile(name: name, change: tagEdit == nil ? .enabled : .tags)
        }
        if let tagEdit, let fileTag = readOnlyFileTag(in: tagEdit.remove, of: name) {
            throw SkillRefusal.readOnlyTag(tag: fileTag, name: name)
        }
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
        return SkillWriteResult(name: name, layer: .user, path: fileURL.path)
    }

    /// The first tag of `tags` that the winning `SKILL.md` of a read-only
    /// skill has, by `TagKey`.
    ///
    /// - Parameters:
    ///   - tags: The tags to remove.
    ///   - name: The name of the skill.
    /// - Returns: The tag as the call writes it, or `nil` when the file has
    ///   none of the tags.
    private func readOnlyFileTag(in tags: [String], of name: String) -> String? {
        let relativePath = "\(name)/\(SkillDiscovery.skillFileName)"
        let fileTags = DotfolderStack(layers: registry.layers).content(relativePath).map(SkillFileText.fileTags(in:))
        return tags.first { tag in (fileTags ?? []).contains { TagKey.isSame($0, as: tag) } }
    }
}
