import FoundationModels
import Operations

/// The parts that `TagSkill` and `UntagSkill` share: the `tags` parameter,
/// the payload, and the write of the tags.
internal enum SkillTaggingSupport {
    /// The `GeneratedContent` property name for `tags`.
    internal static let tagsKey = "tags"

    /// The required `tags` parameter of `tag skill` and `untag skill`.
    ///
    /// One `tags` field of the fused schema serves the two operations, thus
    /// the text is true for the two.
    internal static let tagsParameter = ParamMeta(
        name: tagsKey, type: .array(of: .string), required: true,
        description: "The tags, for example `bug fix`. Letter case does not count, and a space, a hyphen and an "
            + "underscore are the same separator, thus `Bug-Fix` is the same tag as `bug fix`.")

    /// The `GeneratedContent` property name for `addTags` of `edit skill`:
    /// the name of the field of the `input` of `updateSkill`.
    internal static let addTagsKey = "addTags"

    /// The `GeneratedContent` property name for `removeTags` of `edit skill`.
    internal static let removeTagsKey = "removeTags"

    /// The optional `addTags` parameter of `edit skill`.
    internal static let addTagsParameter = ParamMeta(
        name: addTagsKey, type: .array(of: .string), required: false,
        description: "Tags to add, in the same write as the other fields. `tag skill` does the same alone.")

    /// The optional `removeTags` parameter of `edit skill`.
    internal static let removeTagsParameter = ParamMeta(
        name: removeTagsKey, type: .array(of: .string), required: false,
        description: "Tags to remove, also in another spelling, in the same write as the other fields. "
            + "`untag skill` does the same alone.")

    /// The corrective of a call with an empty `tags` list. No file changes.
    private static let noTagMessage = "The call changes nothing. Give one tag or more in `tags`."

    /// The payload of an operation with an `id` and `tags`.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - tags: The tags.
    /// - Returns: The payload.
    internal static func content(id: String, tags: [String]) -> GeneratedContent {
        GeneratedContentBuilder.make(required: [(SkillWriteSupport.idKey, id), (tagsKey, tags)], optional: [])
    }

    /// Adds tags to the skill `id`, or removes tags from it, through
    /// `SkillWriter.changeTags(name:add:remove:)`.
    ///
    /// A writable skill gets the change in the `tags` key of its `SKILL.md`,
    /// in the writable layer of the highest precedence that holds the skill.
    /// A read-only skill, which only a `defaults` or a `marketplace` layer
    /// holds, gets the change in the facts file of the user layer.
    ///
    /// - Parameters:
    ///   - add: The tags to add.
    ///   - remove: The tags to remove.
    ///   - id: The id of the skill.
    ///   - context: The shared context that gives the registry.
    ///   - sentence: The sentence of a successful write.
    /// - Returns: `.success(_:)` with the sentence, or `.corrective(_:)` for
    ///   a call with no tag, with the corrective of the writer, or with the
    ///   code and the message of a coded error of the write
    ///   (`SkillWriteSupport.answeringCodedErrors(_:)`).
    /// - Throws: Whatever the YAML emitter or the file system throws.
    internal static func write(
        add: [String], remove: [String], id: String, context: SkillsToolContext,
        sentence: SkillWriteSupport.Sentence
    ) throws -> SkillWriteAnswer {
        guard !add.isEmpty || !remove.isEmpty else {
            return .corrective(noTagMessage)
        }
        return try SkillWriteSupport.answeringCodedErrors {
            SkillWriteSupport.answer(
                sentence: sentence,
                outcome: try SkillWriter(registry: context.registry).changeTags(name: id, add: add, remove: remove))
        }
    }
}
