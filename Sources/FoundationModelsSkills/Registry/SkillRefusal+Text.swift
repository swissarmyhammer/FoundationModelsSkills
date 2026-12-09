import FoundationModelsExtras

// The two texts of each `SkillRefusal`. The message is for a PERSON: Apple's
// style, with contractions, a name of a skill in curly quotation marks, and
// no name of an operation, a field or an argument. The correction is for a
// MODEL: what is wrong, and the next step. Each write of a skill is in the
// GraphQL group `skills` only, thus a next step names the field of the group
// and the `graphql` tool, the path that a model can take.

extension SkillRefusal {
    /// The text for a person.
    var message: String {
        switch self {
        case .invalidName(let name):
            "“\(name)” isn’t a valid skill name."
        case .missingLayer(let layer, _):
            "There’s no \(layer.rawValue) layer."
        case .fieldConflict:
            "These changes can’t be made together."
        case .missingDescription:
            "A new skill needs a description."
        case .noChange:
            "There’s nothing to change."
        case .skillExists(let name, let layer):
            "There’s already a skill named “\(name)” in the \(layer.rawValue) layer."
        case .notInLayer(let name, let layer, let holders, _, _):
            holders.isEmpty ? "There’s no skill named “\(name)”." : "“\(name)” isn’t in the \(layer.rawValue) layer."
        case .readOnly(let name, _, .edit):
            "“\(name)” is read-only, so only its tags and whether it’s turned on can change."
        case .readOnly(let name, _, .trash):
            Trash.readOnlyMessage(id: name)
        case .invalidFile(let name, _):
            "“\(name)” wasn’t saved, because its SKILL.md has problems."
        case .deniedPath:
            "This file is outside the folder of the skill."
        case .nestedTag(let tag, _):
            "“\(tag)” can’t be removed, because it’s in a nested list of the SKILL.md."
        case .uneditableFile(let name, _, _):
            "“\(name)” can’t be changed here, because of how its SKILL.md frontmatter is written."
        case .readOnlyTag(let tag, let name):
            "“\(tag)” is in the read-only SKILL.md of “\(name)”, so it can’t be removed."
        case .noFactsFile(_, let change):
            CatalogItemFacts.noFactsFileText(noun: skillOperationNoun, change: change)
        case .notInTrash(let ids):
            "The Trash doesn’t have \(Self.curlyQuotedList(ids)), so nothing was deleted."
        case .missingCopy(let name, let trashID, let trashIDs):
            trashID == nil || trashIDs.isEmpty
                ? "“\(name)” isn’t in the Trash." : "That copy of “\(name)” isn’t in the Trash."
        case .occupiedLayer(let name, let layer):
            "“\(name)” wasn’t restored, because the \(layer.rawValue) layer already has a skill with that name."
        case .noIDs:
            "Nothing was deleted, because no skills were chosen."
        }
    }

    /// The text for a model: what is wrong, and the next step: a field of the
    /// group `skills`, through the `graphql` tool. It is `nil` only for a
    /// trash of a name that no layer holds: the model has no next step.
    var correction: String? {
        switch self {
        case .invalidName(let name):
            "The skill name `\(name)` is not valid. Give one folder name: not empty, with no `/`, and not `.` or `..`."
        case .missingLayer(let layer, let available):
            "This registry has no \(layer.rawValue) layer. "
                + (available.isEmpty
                    ? "This registry has no writable layer."
                    : "Use the layer \(SkillWriter.quotedList(available.map(\.rawValue))).")
        case .fieldConflict(let conflict):
            conflict.correction
        case .missingDescription:
            "A new skill needs a description. Give `description` and `body`, or give `content`: the full text "
                + "of the `\(SkillDiscovery.skillFileName)`."
        case .noChange:
            "The call changes nothing. Give `description` or `body`, or give `content`: the full new text of "
                + "the file."
        case .skillExists(let name, let layer):
            "The skill `\(name)` is already in the \(layer.rawValue) layer. To change it, use "
                + "\(Self.field(Standard.update)), or \(Self.field(Standard.trash)) and then "
                + "\(Self.field(Standard.add)), \(Self.groupPath)."
        case .notInLayer(let name, let layer, let holders, let writableHolder, let operation):
            Self.notInLayerCorrection(
                name: name, layer: layer, holders: holders, writableHolder: writableHolder, operation: operation)
        case .readOnly(let name, let holders, let operation):
            Self.readOnlyCorrection(name: name, holders: holders, operation: operation)
        case .invalidFile(let name, let problems):
            "The `\(SkillDiscovery.skillFileName)` of `\(name)` was not written: "
                + "\(problems.joined(separator: "; ")). Correct the file and write it again."
        case .deniedPath(let path):
            ResourcePathRules.deniedMessage(path: path)
        case .nestedTag(let tag, let filePath):
            "The tag `\(tag)` is only in `metadata.tags`, and that nested key cannot be edited by lines. "
                + "Move the tags of \(filePath) to the top-level key tags."
        case .uneditableFile(let name, let reason, let changesContent):
            "The `\(SkillDiscovery.skillFileName)` of `\(name)` did not change. \(reason) "
                + (changesContent
                    ? "Give the full text of the file with `content`, or change the file by hand."
                    : "Change the file by hand, or give its full text in `content` of \(Self.field(Standard.update)) "
                        + "\(Self.groupPath).")
        case .readOnlyTag(let tag, let name):
            "The tag `\(tag)` is in the read-only file of `\(name)`; it cannot be removed. "
                + "To change its file, copy the skill to a writable layer with \(Self.field(Standard.add)) "
                + "\(Self.groupPath)."
        case .noFactsFile(let name, _):
            "To change the skill, use \(Self.field(Standard.add)) \(Self.groupPath), with the name `\(name)` in a "
                + "writable layer: that copy overrides it."
        case .notInTrash(let ids):
            "No skill with the id or the trash id \(SkillWriter.quotedList(ids)) is in the Trash, thus nothing was "
                + "deleted. " + Self.listTrashAdvice
        case .missingCopy(let name, let trashID, let trashIDs):
            Self.missingCopyCorrection(name: name, trashID: trashID, trashIDs: trashIDs)
        case .occupiedLayer(let name, let layer):
            "The skill `\(name)` is already in the \(layer.rawValue) layer, thus the restore changed nothing. "
                + "Move that skill to the Trash first, or give it another name, and then restore again."
        case .noIDs:
            "The list of ids is empty, thus nothing was deleted. Give one id or more, or leave the ids out "
                + "to delete each skill in the Trash."
        }
    }

    // MARK: - Support

    /// The words that name the path of a next step that is a field of the
    /// group `skills`: the group, through the `graphql` tool.
    private static let groupPath = "in the group `\(SkillsGraph.endpointName)`, through the `graphql` tool"

    /// The standard fields of a group of the catalog contract.
    private typealias Standard = GraphQLCatalogGroup.Standard

    /// Gives the name of a field of the group, as a correction writes it.
    ///
    /// - Parameter name: The name of the field in the group, for example
    ///   `update`.
    /// - Returns: The name in backticks.
    private static func field(_ name: String) -> String {
        "`\(name)`"
    }

    /// The advice that tells how to see the Trash.
    private static let listTrashAdvice =
        "To see the Trash, use `\(Standard.list)(\(PageList.filterArgument): \"is:\(Trash.metadataKey)\")` "
        + "\(groupPath)."

    /// `names`, each in curly quotation marks, joined with `or`.
    ///
    /// - Parameter names: The names to join.
    /// - Returns: The joined text, for example `“a” or “b”`.
    private static func curlyQuotedList(_ names: [String]) -> String {
        names.map { "“\($0)”" }.joined(separator: " or ")
    }

    /// The correction of ``notInLayer(name:layer:holders:writableHolder:operation:)``.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - layer: The layer that the call named.
    ///   - holders: The name of each layer that holds the skill.
    ///   - writableHolder: The writable layer that holds it, or `nil`.
    ///   - operation: The write that needs the folder.
    /// - Returns: The correction: the layer to give, or for an edit the add
    ///   of a new skill. A trash of a name that no layer holds has no next
    ///   step, thus `nil`.
    private static func notInLayerCorrection(
        name: String, layer: SkillWriteLayer, holders: [String], writableHolder: SkillWriteLayer?,
        operation: SkillWriter.FolderOperation
    ) -> String? {
        let start = "The skill `\(name)` is not in the \(layer.rawValue) layer."
        if let writableHolder {
            return start + " It is in the layer \(SkillWriter.quotedList(holders)). "
                + "Give the layer `\(writableHolder.rawValue)`."
        }
        return operation == .edit ? start + " To make it, use \(Self.field(Standard.add)) \(Self.groupPath)." : nil
    }

    /// The correction of ``readOnly(name:holders:operation:)``.
    ///
    /// An edit can override the skill with an add of the same name in a
    /// writable layer; its tags and its `enabled` value go to the facts
    /// file. A trash cannot: only a writable layer has a Trash, thus the
    /// model turns the skill off.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - holders: The name of each read-only layer that holds it.
    ///   - operation: The write that needs the folder.
    /// - Returns: The correction.
    private static func readOnlyCorrection(
        name: String, holders: [String], operation: SkillWriter.FolderOperation
    ) -> String {
        let start = "The skill `\(name)` is only in the read-only layer \(SkillWriter.quotedList(holders)). "
        switch operation {
        case .edit:
            return start + "Only `enabled`, `addTags` and `removeTags` of \(Self.field(Standard.update)) change it, "
                + "in the facts file of the user layer. To change more, use \(Self.field(Standard.add)) with the name "
                + "`\(name)` and the layer \(SkillWriter.quotedList(SkillWriteLayer.allCases.map(\.rawValue))): that "
                + "copy overrides it. Each is \(Self.groupPath)."
        case .trash:
            return start + "\(name) is read-only, so it cannot go to the Trash. To hide it, use `enabled: false` of "
                + "\(Self.field(Standard.update)) \(Self.groupPath)."
        }
    }

    /// The correction of ``missingCopy(name:trashID:trashIDs:)``.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - trashID: The trash id of the call, or `nil`.
    ///   - trashIDs: The trash id of each copy of the name in the Trash.
    /// - Returns: The correction.
    private static func missingCopyCorrection(name: String, trashID: String?, trashIDs: [String]) -> String {
        guard let trashID, !trashIDs.isEmpty else {
            return "The skill `\(name)` is not in the Trash. " + listTrashAdvice
        }
        return "No copy of `\(name)` in the Trash has the trash id `\(trashID)`. "
            + "Give the trash id \(SkillWriter.quotedList(trashIDs)), or leave it out for the newest copy."
    }
}
