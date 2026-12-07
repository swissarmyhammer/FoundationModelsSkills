import FoundationModelsExtras

/// One change of the tags of a skill: the tags to add and the tags to
/// remove.
///
/// `tag skill` gives only tags to add, `untag skill` gives only tags to
/// remove, and `updateSkill` of the endpoint gives `addTags`, `removeTags` or
/// the two. `CatalogTags.edit(add:remove:)` of FoundationModelsExtras checks
/// each change, thus the tool and the endpoint refuse the same changes: for
/// example a tag that is in the two lists, by the tag rule (`TagKey`).
struct SkillTagEdit: Sendable, Equatable {
    /// The tags to add, as the call writes them.
    let add: [String]

    /// The tags to remove, as the call writes them. A tag of the skill that
    /// is the same tag by `TagKey`, in another spelling, goes too.
    let remove: [String]

    /// Makes a checked change.
    ///
    /// - Parameters:
    ///   - add: The tags to add.
    ///   - remove: The tags to remove.
    /// - Throws: `TagEditError` when `CatalogTags.edit(add:remove:)` refuses
    ///   the change, for example for a tag that is in the two lists.
    init(add: [String], remove: [String]) throws(TagEditError) {
        _ = try CatalogTags.edit(add: add, remove: remove)
        self.add = add
        self.remove = remove
    }

    /// The tags of a list after this change: each tag to add that the list
    /// does not have by `TagKey` goes at the end, and each tag of the list
    /// that is the same tag as a tag to remove goes away.
    ///
    /// - Parameter tags: The tags of the list now, in their order.
    /// - Returns: The new tags, in their order.
    func applied(to tags: [String]) -> [String] {
        CatalogTags.edited(tags, add: add, remove: remove)
    }

    /// The corrective of a change that `CatalogTags.edit(add:remove:)`
    /// refused. No file changes.
    ///
    /// - Parameter error: Why the change was refused.
    /// - Returns: The message: the reason of Extras, and what to do.
    static func refusalMessage(_ error: TagEditError) -> String {
        "The tags did not change. \(error.localizedDescription) Give each tag one time, in one list only."
    }
}
