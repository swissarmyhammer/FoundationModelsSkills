import FoundationModelsExtras

/// One change of the tags of a skill: the tags to add and the tags to
/// remove, checked by `CatalogTags.edit(add:remove:)` of
/// FoundationModelsExtras.
///
/// `tag skill` gives only tags to add, `untag skill` gives only tags to
/// remove, and `updateSkill` of the endpoint gives `addTags`, `removeTags` or
/// the two. One check serves the tool and the endpoint, thus the two refuse
/// the same changes: for example a tag that is in the two lists, by the tag
/// rule (`TagKey`).
struct SkillTagEdit: Sendable {
    /// The tags to add, as the call writes them.
    let add: [String]

    /// The tags to remove, as the call writes them. A tag of the skill that
    /// is the same tag by `TagKey`, in another spelling, goes too.
    let remove: [String]

    /// The checked change of Extras, which `CatalogTags.write(id:itemFile:changes:tags:facts:)`
    /// takes.
    let edit: TagEdit

    /// Makes a checked change.
    ///
    /// - Parameters:
    ///   - add: The tags to add.
    ///   - remove: The tags to remove.
    /// - Throws: `TagEditError` when `CatalogTags.edit(add:remove:)` refuses
    ///   the change, for example for a tag that is in the two lists.
    init(add: [String], remove: [String]) throws(TagEditError) {
        edit = try CatalogTags.edit(add: add, remove: remove)
        self.add = add
        self.remove = remove
    }

    /// The tags of a list after this change (`TagEdit.applied(to:)`).
    ///
    /// - Parameter tags: The tags of the list now, in their order.
    /// - Returns: The new tags, in their order.
    func applied(to tags: [String]) -> [String] {
        edit.applied(to: tags)
    }

    /// The corrective of a change that `CatalogTags.edit(add:remove:)`
    /// refused. No file changes. The endpoint gives it as `INVALID_SKILL`.
    ///
    /// - Parameter error: Why the change was refused.
    /// - Returns: The message: the message of Extras, which names the tag.
    static func refusalMessage(_ error: TagEditError) -> String {
        "The tags did not change. \(error.message)"
    }
}
