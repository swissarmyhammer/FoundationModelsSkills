import FoundationModelsExtras

// The skill mutations of the `skills` endpoint (D190): `addSkill` and
// `updateSkill`. The mutations of the Trash are in `SkillsGraphTrash.swift`.
// Each write goes to `SkillWriter`, the same writer as the `add skill` and
// `edit skill` operations of the `skills` tool. The writer reloads the registry, thus the `changes`
// subscription gives one `SkillChange` for each mutation.

// MARK: - Inputs and payloads

/// The one `input` argument of a mutation (rule 7 of EXTRAS-9).
struct SkillsGraphInputArguments<Input: Decodable & Sendable>: Decodable, Sendable {
    /// The `input` object of the mutation.
    let input: Input
}

/// The `input` object of `addSkill`.
struct AddSkillInput: Codable, Sendable {
    /// The id of the new skill: the name of its folder.
    let id: ToolkitID

    /// The description of the new skill, or `nil` when the input gives
    /// ``content``.
    let description: String?

    /// The Markdown body of the new skill, or `nil` for an empty body.
    let body: String?

    /// The full text of the `SKILL.md`, in place of the separate fields, or
    /// `nil`.
    let content: String?

    /// Whether the new skill is on, or `nil` for on.
    let enabled: Bool?

    /// The layer to write, or `nil` for the user layer.
    let layer: SkillsGraphLayerName?
}

/// The `input` object of `updateSkill`. A field that is `nil` does not
/// change.
struct UpdateSkillInput: Codable, Sendable {
    /// The id of the skill to change.
    let id: ToolkitID

    /// The new description, or `nil` for no change.
    let description: String?

    /// The new Markdown body, or `nil` for no change.
    let body: String?

    /// Whether the skill is on, or `nil` for no change.
    let enabled: Bool?

    /// The full new text of one file, in place of the separate fields, or
    /// `nil`.
    let content: String?

    /// The path of the file that ``content`` goes to, relative to the skill
    /// folder, or `nil` for `SKILL.md`.
    let path: String?

    /// The layer to write, or `nil` for the writable layer of the highest
    /// precedence that holds the skill.
    let layer: SkillsGraphLayerName?

    /// The tags to add, or `nil` for no change.
    let addTags: [String]?

    /// The tags to remove, or `nil` for no change. A tag of the skill that is
    /// the same tag by `TagKey`, in another spelling, goes too.
    let removeTags: [String]?
}

// MARK: - Errors

/// The errors that only the `skills` endpoint gives. A refused write gives
/// the `SkillRefusal` of the writer, the same value that the tool answers
/// with, and an id that no layer holds gives the `NOT_FOUND` of the toolkit
/// or of the writer.
///
/// Each error has two texts (Extras `docs/SHARED-SURFACES.md`, "The two-part
/// error"): ``message`` for a person, with no name of a field or an
/// argument, and ``correction`` for a model.
enum SkillsGraphError: CodedError, Equatable {
    /// `SKILL_READ_ONLY`: the input names a layer that no mutation can write.
    case readOnlyLayer(SkillsGraphLayerName)

    /// `INVALID_SKILL`: the `layer` text of an input names no layer.
    case invalidLayerName(String)

    /// `INVALID_SKILL`: a file of a skill cannot be read. The correction is
    /// the corrective of `read resource`, which tells why.
    case unreadableFile(correction: String)

    /// `INVALID_SKILL`: a script of a skill cannot run: a path outside
    /// `scripts/`, or a file with no execute bit or shebang. The correction
    /// is the corrective of `run script`, which tells why.
    case invalidScript(correction: String)

    /// `SCRIPT_REFUSED`: a gate of `run script` refused the run: the tool
    /// mode or the grant of the skill. The correction tells which.
    case scriptRefused(correction: String)

    /// `INVALID_SKILL`: a restored skill is back in its layer, but it does
    /// not load.
    case unloadedRestore(id: String)

    /// Each code that the endpoint gives with its own errors and with the
    /// coded errors of a write (`SkillRefusal`, `TagEditError`,
    /// `TagWriteError`, `FrontmatterEditError`), for rule 8 of EXTRAS-9. The
    /// endpoint gives also the codes of the toolkit.
    static let codes =
        catalogCodes.all + [
            scriptRefusedCode, invalidTagsCode, fileFailedCode, uneditableFileCode, SkillRefusal.unavailableCode,
        ]

    /// The code of `TagEditError` of Extras, the same for each noun of the
    /// catalog contract.
    static let invalidTagsCode = CatalogTags.Code.invalidTags

    /// The code of `TagWriteError` of Extras: a write of tags could not write
    /// a file.
    static let fileFailedCode = CatalogTags.Code.fileFailed

    /// The code of `FrontmatterEditError` of Extras: the line edit cannot
    /// change the frontmatter of the file.
    static let uneditableFileCode = CatalogTags.Code.uneditableFile

    /// The code of a run that a gate of `run script` refused. No code of the
    /// catalog contract covers a refused run, thus the noun adds it.
    static let scriptRefusedCode = "SCRIPT_REFUSED"

    /// The codes of the catalog contract for the noun `skill`:
    /// `SKILL_EXISTS`, `SKILL_READ_ONLY` and `INVALID_SKILL`.
    private static let catalogCodes = NounAliasTable.skill.errorCodes

    /// The code of the error.
    var code: String {
        switch self {
        case .readOnlyLayer: Self.catalogCodes.readOnly
        case .invalidLayerName, .unreadableFile, .invalidScript, .unloadedRestore: Self.catalogCodes.invalid
        case .scriptRefused: Self.scriptRefusedCode
        }
    }

    /// The text for a person.
    var message: String {
        switch self {
        case .readOnlyLayer(let layer):
            "The \(layer.rawValue.lowercased()) layer is read-only."
        case .invalidLayerName(let text):
            "“\(text)” isn’t a layer."
        case .unreadableFile:
            "This file can’t be read."
        case .invalidScript:
            "This script can’t be run."
        case .scriptRefused:
            "This script isn’t allowed to run."
        case .unloadedRestore(let id):
            "“\(id)” is back, but it can’t be loaded."
        }
    }

    /// The text for a model: what is wrong, and how to correct the call.
    var correction: String? {
        switch self {
        case .readOnlyLayer(let layer):
            "The layer \(layer.rawValue) is read-only. Give the layer USER or PROJECT."
        case .invalidLayerName(let text):
            "The layer \"\(text)\" is not valid. Give one of "
                + "\(SkillsGraphLayerName.allCases.map(\.rawValue).joined(separator: ", "))."
        case .unreadableFile(let correction), .invalidScript(let correction), .scriptRefused(let correction):
            correction
        case .unloadedRestore(let id):
            "The skill \"\(id)\" is back in its layer, but it does not load. Read diagnostics to see why."
        }
    }
}

// MARK: - Resolvers

extension SkillsGraphResolver {
    /// Resolves `Mutation.addSkill`: makes the folder and the `SKILL.md` of
    /// a new skill.
    ///
    /// - Parameter arguments: The new skill.
    /// - Returns: The skill that the registry gives for the id after the
    ///   write. A copy of a layer with a higher precedence wins.
    /// - Throws: ``SkillsGraphError/readOnlyLayer(_:)`` for a read-only
    ///   layer, the `SkillRefusal` of the writer (`SKILL_EXISTS` when the
    ///   layer holds the id, `INVALID_SKILL` when it refuses the skill), or an
    ///   error of the file system.
    func addSkill(
        context: SkillsGraphContext, arguments: SkillsGraphInputArguments<AddSkillInput>
    ) async throws -> SkillsGraphSkill? {
        let input = arguments.input
        let id = input.id.text
        let layer = try input.layer.map(Self.writeLayer(of:)) ?? .default
        let fields = SkillWriteFields(
            description: input.description, body: input.body, enabled: input.enabled, content: input.content)
        _ = try SkillWriter(registry: registry).add(name: id, fields: fields, layer: layer)
        return skill(id: id)
    }

    /// Resolves `Mutation.updateSkill`: writes a new description, a new
    /// body, a new `enabled` value, new tags, or more than one of them, into
    /// the `SKILL.md` of a skill, in one write. With `content`, it writes the
    /// full text of the `SKILL.md` or of the file of `path`. An input with no
    /// field to change writes nothing and gives the skill as it is.
    ///
    /// A read-only skill, which only a `defaults` or a `marketplace` layer
    /// holds, takes only `enabled`, `addTags` and `removeTags` with no
    /// `layer`: they go to the facts file of the user layer
    /// (`SkillWriter.factsEdit(name:fields:namesLayer:)`), as for `enable skill`, `tag
    /// skill` and `untag skill` of the tool.
    ///
    /// - Parameter arguments: The skill and the changes.
    /// - Returns: The skill that the registry gives for the id after the
    ///   write.
    /// - Throws: The coded error of the write (`SkillWriter.codedWriteError(_:)`):
    ///   a `SkillRefusal` (`NOT_FOUND` when no layer, or not the given layer,
    ///   holds the id; `SKILL_READ_ONLY` when only read-only layers hold it
    ///   and the input changes more than the facts; `INVALID_SKILL` when the
    ///   writer refuses the new file; `UNEDITABLE_FILE`; `SKILLS_UNAVAILABLE`),
    ///   `TagEditError` or `TagWriteError`; or an error of the file system.
    func updateSkill(
        context: SkillsGraphContext, arguments: SkillsGraphInputArguments<UpdateSkillInput>
    ) async throws -> SkillsGraphSkill? {
        let input = arguments.input
        let id = input.id.text
        let writer = SkillWriter(registry: registry)
        let fields = SkillWriteFields(
            description: input.description, body: input.body, enabled: input.enabled, content: input.content,
            path: input.path, addTags: input.addTags, removeTags: input.removeTags)
        _ = try fields.tagEdit()
        if try writer.factsEdit(name: id, fields: fields, namesLayer: input.layer != nil) != nil {
            return skill(id: id)
        }
        let layer = try writableLayer(holding: id, requested: input.layer, for: .edit)
        guard !fields.isEmpty else {
            return skill(id: id)
        }
        _ = try writer.edit(name: id, fields: fields, layer: layer)
        return skill(id: id)
    }

    // MARK: - Support

    /// The skill of `id` in the current catalog generation.
    ///
    /// - Parameter id: The id of the skill.
    /// - Returns: The skill, or `nil` when no skill loads for the id.
    func skill(id: String) -> SkillsGraphSkill? {
        registry.skillContents()[id].map(SkillsGraphSkill.init)
    }

    /// The writable layer that a change of `id` writes.
    ///
    /// - Parameters:
    ///   - id: The id of the skill.
    ///   - requested: The layer of the input, or `nil`.
    ///   - operation: The write that needs the skill folder.
    /// - Returns: `requested` when it holds the skill, or else the writable
    ///   layer of the highest precedence that holds it.
    /// - Throws: ``SkillsGraphError/readOnlyLayer(_:)`` when `requested` is
    ///   a read-only layer. Else the refusal of the writer that the tool
    ///   gives too (`SkillWriter.folderRefusal(name:layer:for:)`):
    ///   `NOT_FOUND` when no layer, or not `requested`, holds the id, and
    ///   `SKILL_READ_ONLY` when only read-only layers hold it.
    func writableLayer(
        holding id: String, requested: SkillsGraphLayerName?, for operation: SkillWriter.FolderOperation
    ) throws -> SkillWriteLayer {
        let writer = SkillWriter(registry: registry)
        if let requested {
            let layer = try Self.writeLayer(of: requested)
            guard writer.holders(of: id).contains(layer.source) else {
                throw writer.folderRefusal(name: id, layer: layer, for: operation)
            }
            return layer
        }
        if let layer = writer.writableLayer(holding: id) {
            return layer
        }
        throw writer.folderRefusal(name: id, layer: .default, for: operation)
    }

    /// The layer of `SkillWriter` that an input names.
    ///
    /// - Parameter name: The layer of the input.
    /// - Returns: The writable layer.
    /// - Throws: ``SkillsGraphError/readOnlyLayer(_:)`` for a read-only
    ///   layer.
    static func writeLayer(of name: SkillsGraphLayerName) throws -> SkillWriteLayer {
        guard let layer = name.writeLayer else {
            throw SkillsGraphError.readOnlyLayer(name)
        }
        return layer
    }
}
