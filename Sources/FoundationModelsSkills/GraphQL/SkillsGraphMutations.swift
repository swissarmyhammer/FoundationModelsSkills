import FoundationModelsExtras

// The skill mutations of the `skills` endpoint (D190): `addSkill`,
// `updateSkill` and `removeSkill`. Each write goes to `SkillWriter`, the same
// writer as the `add skill`, `edit skill` and `remove skill` operations of the
// `skills` tool. The writer reloads the registry, thus the `changes`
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

/// The `input` object of `removeSkill`.
struct RemoveSkillInput: Codable, Sendable {
    /// The id of the skill to delete.
    let id: ToolkitID

    /// The layer to delete from, or `nil` for the writable layer of the
    /// highest precedence that holds the skill.
    let layer: SkillsGraphLayerName?
}

/// The `RemoveSkillPayload` object: what `removeSkill` deleted.
struct RemoveSkillPayload: Sendable {
    /// The id of the deleted skill.
    let id: ToolkitID

    /// The layer that the mutation deleted the skill from.
    let layer: SkillsGraphLayerName

    /// The copy of the skill in another layer that stays, or `nil` when no
    /// copy stays.
    let skill: SkillsGraphSkill?
}

// MARK: - Errors

/// The errors of the skill mutations of the `skills` endpoint. A mutation
/// for an id that no layer holds gives the `NOT_FOUND` of the toolkit.
enum SkillsGraphError: CodedError, Equatable {
    /// `SKILL_EXISTS`: `addSkill` of an id that the layer already holds.
    case skillExists(id: String, layer: SkillWriteLayer)

    /// `SKILL_READ_ONLY`: a change of a skill that only read-only layers
    /// hold.
    case skillReadOnly(id: String)

    /// `SKILL_READ_ONLY`: the input names a layer that no mutation can write.
    case readOnlyLayer(SkillsGraphLayerName)

    /// `INVALID_SKILL`: the writer refused the skill. The message tells why.
    case invalidSkill(message: String)

    /// `SCRIPT_REFUSED`: a gate of `run script` refused the run: the tool
    /// mode or the grant of the skill. The message tells which.
    case scriptRefused(message: String)

    /// The code and the message of a coded error of a write:
    /// `UNEDITABLE_FILE` (a frontmatter that the line edit cannot change),
    /// `INVALID_TAGS` (`TagEditError`: a tag in `addTags` and in
    /// `removeTags`, or an empty tag) or `FILE_FAILED` (`TagWriteError` of
    /// `CatalogTags.write(id:itemFile:changes:body:tags:facts:check:)`).
    case coded(code: String, message: String)

    /// Each code of this type, for rule 8 of EXTRAS-9. The endpoint gives
    /// also ``toolkitCodes``.
    static let codes = catalogCodes.all + [scriptRefusedCode, invalidTagsCode, fileFailedCode, uneditableFileCode]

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

    /// The code of the toolkit that each mutation of the endpoint gives to
    /// an external client: `EXTERNAL_CLIENT_READ_ONLY`.
    static let toolkitCodes = [GraphQLToolkitError.externalClientReadOnly.code]

    /// The code of the error.
    var code: String {
        switch self {
        case .skillExists: Self.catalogCodes.exists
        case .skillReadOnly, .readOnlyLayer: Self.catalogCodes.readOnly
        case .invalidSkill: Self.catalogCodes.invalid
        case .scriptRefused: Self.scriptRefusedCode
        case .coded(let code, _): code
        }
    }

    /// The message of the error: what is wrong, and how to correct the call.
    var message: String {
        switch self {
        case .skillExists(let id, let layer):
            "The skill \"\(id)\" is already in the \(SkillsGraphLayerName(layer.source).rawValue) layer. "
                + "Use updateSkill to change it, or give another id."
        case .skillReadOnly(let id):
            "The skill \"\(id)\" is only in a read-only layer. Only enabled, addTags and removeTags change it, in "
                + "the facts file of the user layer. To change more, use addSkill with the id \"\(id)\" "
                + "and the layer USER or PROJECT: that copy overrides it."
        case .readOnlyLayer(let layer):
            "The layer \(layer.rawValue) is read-only. Give the layer USER or PROJECT."
        case .invalidSkill(let message), .scriptRefused(let message), .coded(_, let message):
            message
        }
    }
}

// MARK: - Resolvers

extension SkillsGraphResolver {
    /// The kind of the id in a `NOT_FOUND` error.
    private static let notFoundKind = "skill"

    /// Resolves `Mutation.addSkill`: makes the folder and the `SKILL.md` of
    /// a new skill.
    ///
    /// - Parameter arguments: The new skill.
    /// - Returns: The skill that the registry gives for the id after the
    ///   write. A copy of a layer with a higher precedence wins.
    /// - Throws: `EXTERNAL_CLIENT_READ_ONLY` for an external client,
    ///   ``SkillsGraphError/skillExists(id:layer:)`` when the layer
    ///   holds the id, ``SkillsGraphError/readOnlyLayer(_:)`` for a read-only
    ///   layer, ``SkillsGraphError/invalidSkill(message:)`` when the writer
    ///   refuses the skill, ``SkillsGraphError/coded(code:message:)`` with
    ///   `UNEDITABLE_FILE` when a field cannot be written by lines, or an
    ///   error of the file system.
    func addSkill(
        context: SkillsGraphContext, arguments: SkillsGraphInputArguments<AddSkillInput>
    ) async throws -> SkillsGraphSkill? {
        try context.refuseExternalClient()
        let input = arguments.input
        let id = input.id.text
        let layer = try input.layer.map(Self.writeLayer(of:)) ?? .default
        let writer = SkillWriter(registry: registry)
        if writer.holders(of: id).contains(layer.source) {
            throw SkillsGraphError.skillExists(id: id, layer: layer)
        }
        let fields = SkillWriteFields(
            description: input.description, body: input.body, enabled: input.enabled, content: input.content)
        try Self.codingWriteErrors {
            try Self.check(try writer.add(name: id, fields: fields, layer: layer))
        }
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
    /// (`SkillWriter.factsEdit(name:fields:)`), as for `enable skill`, `tag
    /// skill` and `untag skill` of the tool.
    ///
    /// - Parameter arguments: The skill and the changes.
    /// - Returns: The skill that the registry gives for the id after the
    ///   write.
    /// - Throws: `EXTERNAL_CLIENT_READ_ONLY` for an external client,
    ///   `NOT_FOUND` when no layer, or not the given layer, holds
    ///   the id, ``SkillsGraphError/skillReadOnly(id:)`` when only read-only
    ///   layers hold it and the input changes more than the facts,
    ///   ``SkillsGraphError/invalidSkill(message:)`` when the writer refuses
    ///   the new file or the removal of a tag of a read-only file,
    ///   ``SkillsGraphError/coded(code:message:)`` with the code of a
    ///   frontmatter that the line edit cannot change (`UNEDITABLE_FILE`), of
    ///   `TagEditError` or of `TagWriteError`, or an error of the file system.
    func updateSkill(
        context: SkillsGraphContext, arguments: SkillsGraphInputArguments<UpdateSkillInput>
    ) async throws -> SkillsGraphSkill? {
        try context.refuseExternalClient()
        let input = arguments.input
        let id = input.id.text
        let writer = SkillWriter(registry: registry)
        let fields = SkillWriteFields(
            description: input.description, body: input.body, enabled: input.enabled, content: input.content,
            path: input.path, addTags: input.addTags, removeTags: input.removeTags)
        do throws(TagEditError) {
            _ = try fields.tagEdit()
        } catch {
            throw SkillsGraphError.coded(code: error.code, message: error.message)
        }
        return try Self.codingWriteErrors {
            if input.layer == nil, let outcome = try writer.factsEdit(name: id, fields: fields) {
                try Self.check(outcome)
                return skill(id: id)
            }
            let layer = try writableLayer(holding: id, requested: input.layer)
            guard !fields.isEmpty else {
                return skill(id: id)
            }
            try Self.check(try writer.edit(name: id, fields: fields, layer: layer))
            return skill(id: id)
        }
    }

    /// Runs a write of a mutation, and throws each coded error of the write
    /// (`SkillWriter.codedWriteError(_:)`) as ``SkillsGraphError/coded(code:message:)``
    /// with its own code.
    ///
    /// - Parameter write: The write.
    /// - Returns: The value of `write`.
    /// - Throws: ``SkillsGraphError/coded(code:message:)`` for a coded error
    ///   of the write, and each other error of `write` as it is.
    private static func codingWriteErrors<Value>(_ write: () throws -> Value) throws -> Value {
        do {
            return try write()
        } catch {
            guard let coded = SkillWriter.codedWriteError(error) else { throw error }
            throw SkillsGraphError.coded(code: coded.code, message: coded.message)
        }
    }

    /// Resolves `Mutation.removeSkill`: deletes the folder of a skill from
    /// one layer.
    ///
    /// - Parameter arguments: The skill and the layer.
    /// - Returns: The id, the layer, and the copy of the skill that stays.
    /// - Throws: `EXTERNAL_CLIENT_READ_ONLY` for an external client,
    ///   `NOT_FOUND` when no layer, or not the given layer, holds
    ///   the id, ``SkillsGraphError/skillReadOnly(id:)`` when only read-only
    ///   layers hold it, or an error of the file system.
    func removeSkill(
        context: SkillsGraphContext, arguments: SkillsGraphInputArguments<RemoveSkillInput>
    ) async throws -> RemoveSkillPayload? {
        try context.refuseExternalClient()
        let input = arguments.input
        let id = input.id.text
        let layer = try writableLayer(holding: id, requested: input.layer)
        try Self.check(try SkillWriter(registry: registry).remove(name: id, layer: layer))
        return RemoveSkillPayload(id: input.id, layer: SkillsGraphLayerName(layer.source), skill: skill(id: id))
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
    /// - Returns: `requested` when it holds the skill, or else the writable
    ///   layer of the highest precedence that holds it.
    /// - Throws: `NOT_FOUND` when no layer, or not `requested`, holds the
    ///   id. ``SkillsGraphError/readOnlyLayer(_:)`` when `requested` is a
    ///   read-only layer. ``SkillsGraphError/skillReadOnly(id:)`` when only
    ///   read-only layers hold the id.
    private func writableLayer(holding id: String, requested: SkillsGraphLayerName?) throws -> SkillWriteLayer {
        let writer = SkillWriter(registry: registry)
        if let requested {
            let layer = try Self.writeLayer(of: requested)
            guard writer.holders(of: id).contains(layer.source) else {
                throw GraphQLToolkitError.notFound(
                    kind: "\(Self.notFoundKind) in the \(requested.rawValue) layer", id: id)
            }
            return layer
        }
        if let layer = writer.writableLayer(holding: id) {
            return layer
        }
        guard writer.holders(of: id).isEmpty else {
            throw SkillsGraphError.skillReadOnly(id: id)
        }
        throw GraphQLToolkitError.notFound(kind: Self.notFoundKind, id: id)
    }

    /// The layer of `SkillWriter` that an input names.
    ///
    /// - Parameter name: The layer of the input.
    /// - Returns: The writable layer.
    /// - Throws: ``SkillsGraphError/readOnlyLayer(_:)`` for a read-only
    ///   layer.
    private static func writeLayer(of name: SkillsGraphLayerName) throws -> SkillWriteLayer {
        guard let layer = name.writeLayer else {
            throw SkillsGraphError.readOnlyLayer(name)
        }
        return layer
    }

    /// Throws the corrective of a refused write.
    ///
    /// - Parameter outcome: The outcome of a write of `SkillWriter`.
    /// - Throws: ``SkillsGraphError/invalidSkill(message:)`` with the
    ///   corrective message.
    private static func check(_ outcome: SkillWriteOutcome) throws {
        if case .corrective(let message) = outcome {
            throw SkillsGraphError.invalidSkill(message: message)
        }
    }
}
