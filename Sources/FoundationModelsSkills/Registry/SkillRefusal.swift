import Foundation
import FoundationModelsExtras

/// A refused call on a skill: a write of `SkillWriter`, or a path that a read
/// of a file of a skill cannot reach. A refused call changes no file.
///
/// Each refusal is one value with two texts (Extras `docs/SHARED-SURFACES.md`,
/// "The two-part error"): ``message`` for a PERSON, in Apple's style, with no
/// name of an operation, a field or an argument; and ``correction`` for a
/// MODEL, which names the operation of the tool to use next. The tool answers
/// with `toolAnswer` of the value (`SkillWriteSupport.answeringCodedErrors(_:)`),
/// and the endpoint gives the value as its error. Thus the two give the same
/// code and the same two texts.
enum SkillRefusal: CodedError, Equatable {
    /// `INVALID_SKILL`: the name is not one folder name.
    case invalidName(String)

    /// `INVALID_SKILL`: the registry has no layer of the source of the
    /// layer. `available` holds the writable layers that it has.
    case missingLayer(SkillWriteLayer, available: [SkillWriteLayer])

    /// `INVALID_SKILL`: the fields of the call do not go together.
    case fieldConflict(SkillWriteFields.Conflict)

    /// `INVALID_SKILL`: an add with no description and no content.
    case missingDescription

    /// `INVALID_SKILL`: an edit with no field to change.
    case noChange

    /// `SKILL_EXISTS`: an add of a name that the layer holds.
    case skillExists(name: String, layer: SkillWriteLayer)

    /// `NOT_FOUND`: a change of a name that the layer does not hold.
    /// `holders` names each layer that holds it, and `writableHolder` is the
    /// writable layer of the highest precedence among them, or `nil` when no
    /// layer holds it.
    case notInLayer(
        name: String, layer: SkillWriteLayer, holders: [String], writableHolder: SkillWriteLayer?,
        operation: SkillWriter.FolderOperation)

    /// `SKILL_READ_ONLY`: only read-only layers hold the name. `holders`
    /// names these layers.
    case readOnly(name: String, holders: [String], operation: SkillWriter.FolderOperation)

    /// `INVALID_SKILL`: the `SKILL.md` would load with a warning or a skip,
    /// or a template of it has a wrong syntax. `problems` tells each one.
    case invalidFile(name: String, problems: [String])

    /// `INVALID_SKILL`: the path leaves the skill folder.
    case deniedPath(String)

    /// `INVALID_SKILL`: a removal of a tag that only `metadata.tags` of a
    /// writable `SKILL.md` has (rule d2 of the tags design).
    case nestedTag(tag: String, filePath: String)

    /// `UNEDITABLE_FILE`: the line edit cannot change the frontmatter.
    /// `reason` is the message of `FrontmatterEditError`, and
    /// `changesContent` is `true` when the edit changes the description or
    /// the body.
    case uneditableFile(name: String, reason: String, changesContent: Bool)

    /// `INVALID_SKILL`: a removal of a tag that the read-only `SKILL.md` has.
    case readOnlyTag(tag: String, name: String)

    /// `SKILLS_UNAVAILABLE`: a facts change of a read-only skill in a
    /// registry with no user layer, thus with no facts file (rule (s2) of
    /// the shared surfaces of Extras).
    case noFactsFile(name: String, change: ItemFactsChange)

    /// `NOT_FOUND`: no id of an empty of the Trash selects a trashed copy.
    case notInTrash(ids: [String])

    /// `NOT_FOUND`: a restore finds no copy. `trashIDs` holds the trash id
    /// of each copy of the name in the Trash.
    case missingCopy(name: String, trashID: String?, trashIDs: [String])

    /// `SKILL_EXISTS`: a restore into a layer that holds the name live.
    case occupiedLayer(name: String, layer: SkillWriteLayer)

    /// `INVALID_SKILL`: an empty of the Trash with an empty list of ids.
    case noIDs

    // MARK: - Codes

    /// The codes of the catalog contract for the noun `skill`.
    private static let catalogCodes = NounAliasTable.skill.errorCodes

    /// The code of an id that no layer, or no Trash, holds.
    static let notFoundCode = GraphQLToolkitError.notFound(kind: skillOperationNoun, id: "").code

    /// The code of a facts change in a registry with no facts file.
    static let unavailableCode = Trash.unavailableCode(nouns: ListSkill.noun)

    /// The code of the refusal.
    var code: String {
        switch self {
        case .invalidName, .missingLayer, .fieldConflict, .missingDescription, .noChange, .invalidFile,
            .deniedPath, .nestedTag, .readOnlyTag, .noIDs:
            Self.catalogCodes.invalid
        case .skillExists, .occupiedLayer: Self.catalogCodes.exists
        case .readOnly: Self.catalogCodes.readOnly
        case .notInLayer, .notInTrash, .missingCopy: Self.notFoundCode
        case .uneditableFile: CatalogTags.Code.uneditableFile
        case .noFactsFile: Self.unavailableCode
        }
    }
}
