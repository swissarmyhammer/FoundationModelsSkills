import Foundation
import FoundationModelsExtras
import Graphiti

// The Trash of the `skills` endpoint (decision of the user, 2026-12-07), in
// the shapes of the column `trash` of the catalog contract: the mutations
// `trashSkill`, `restoreSkill` and `emptyTrash`, each with one `input`, the
// item fields `trashID`, `trashedAt` and `uncovered`, and the Trash in
// `skills(filter: "is:trashed")`. Each write goes to `SkillWriter`, the same
// writer as the `trash skill`, `restore skill` and `empty trash` operations of
// the `skills` tool. `removeSkill` and `deleteSkill` are aliases of
// `trashSkill`: a removal is a trash.

// MARK: - Inputs and payloads

/// The `input` object of `trashSkill`.
struct TrashSkillInput: Codable, Sendable {
    /// The id of the skill to move to the Trash.
    let id: ToolkitID

    /// The name of the layer to move it from, or `nil` for the writable layer
    /// of the highest precedence that holds the skill.
    let layer: String?
}

/// The `input` object of `restoreSkill`.
struct RestoreSkillInput: Codable, Sendable {
    /// The id of the skill to put back.
    let id: ToolkitID

    /// The trash id of one trashed copy, or `nil` for the newest copy.
    let trashID: ToolkitID?

    /// The name of the layer whose Trash to read, or `nil` for each writable
    /// layer.
    let layer: String?
}

/// The `input` object of `emptyTrash`: `EmptyTrashSkillsInput`.
///
/// Its fields depend on the noun (a noun with layers has `layer`), thus its
/// name has the noun (Extras `docs/SHARED-SURFACES.md`, "The unified
/// namespace", part 6). The payload `EmptyTrashPayload` is the same for each
/// noun, thus it keeps its name.
struct EmptyTrashSkillsInput: Codable, Sendable {
    /// The trashed skills to delete, or `nil` for each trashed skill. The id
    /// of a skill selects each trashed copy of it, and a trash id selects one
    /// copy.
    let ids: [ToolkitID]?

    /// The name of the layer whose Trash to empty, or `nil` for each writable
    /// layer.
    let layer: String?
}

/// The `EmptyTrashPayload` object: what `emptyTrash` deleted for good.
struct EmptyTrashPayload: Sendable {
    /// The count of the deleted folders of the Trash: the trashed copies and
    /// the folders that were not a readable entry.
    let count: Int

    /// The id of the skill of each deleted trashed copy, newest first. An id
    /// with two copies is in the list two times.
    let ids: [ToolkitID]

    /// Each id of the input that selects no trashed copy, thus deleted
    /// nothing. The answer of the tool names the same ids.
    let missingIDs: [ToolkitID]
}

/// The box of the `uncovered` skill of a trashed copy. A struct cannot hold a
/// value of its own type, thus the field holds this box.
final class SkillsGraphSkillBox: Sendable {
    /// The skill in the box.
    let skill: SkillsGraphSkill

    /// Puts a skill in a box.
    ///
    /// - Parameter skill: The skill.
    init(_ skill: SkillsGraphSkill) {
        self.skill = skill
    }
}

// MARK: - A trashed skill as an item

extension SkillsGraphSkill {
    /// Makes the object of one trashed copy of a skill, from the `SKILL.md`
    /// in the Trash as it is, not rendered.
    ///
    /// - Parameters:
    ///   - trashed: The trashed copy.
    ///   - uncovered: The live skill of the same id that the trash uncovered
    ///     in a lower layer, or `nil`.
    init(trashed: TrashedSkill, uncovered: SkillsGraphSkill?) {
        let file = SkillTrashListing.file(of: trashed)
        let metadata = file.metadata
        id = ToolkitID(trashed.name)
        name = trashed.name
        description = metadata.description
        parameters = []
        layer = SkillsGraphLayer(name: SkillsGraphLayerName(trashed.layer.source), root: trashed.layerRoot)
        marketplace = nil
        marketplaceId = nil
        enabled = file.isEnabled
        tags = file.tags
        rawDescription = metadata.description
        body = metadata.body ?? ""
        path = file.fileURL.path
        diagnostics = []
        trashID = ToolkitID(trashed.trashID)
        trashedAt = trashed.trashedAt.formatted(.iso8601)
        uncoveredBox = uncovered.map(SkillsGraphSkillBox.init)
    }

    /// The live skill of the same id that a trash uncovered in a lower layer,
    /// or `nil` for a live skill and when no such copy loads.
    var uncovered: SkillsGraphSkill? {
        uncoveredBox?.skill
    }
}

// MARK: - Errors

/// The errors of the mutations of the Trash that have a message of their own.
/// Their codes are codes of the catalog contract, which `SkillsGraphError`
/// already gives.
enum SkillsGraphTrashError: CodedError, Equatable {
    /// `SKILL_EXISTS`: `restoreSkill` of an id that the layer of the copy
    /// holds live. Nothing changed.
    case skillExists(id: String, layer: SkillWriteLayer)

    /// `SKILL_READ_ONLY`: `trashSkill` of a skill that only read-only layers
    /// hold. Only a writable layer has a Trash.
    case skillReadOnly(id: String)

    /// The codes of the catalog contract for the noun `skill`.
    private static let catalogCodes = NounAliasTable.skill.errorCodes

    /// The code of the error.
    var code: String {
        switch self {
        case .skillExists: Self.catalogCodes.exists
        case .skillReadOnly: Self.catalogCodes.readOnly
        }
    }

    /// The message of the error: what is wrong, and how to correct the call.
    var message: String {
        switch self {
        case .skillExists(let id, let layer):
            "The skill \"\(id)\" is already in the \(SkillsGraphLayerName(layer.source).rawValue) layer, thus the "
                + "restore changed nothing. Move that skill to the Trash first, or give it another id, and then "
                + "restore again."
        case .skillReadOnly(let id):
            Trash.readOnlyCorrective(id: id, noun: skillOperationNoun)
        }
    }
}

// MARK: - Resolvers

extension SkillsGraphResolver {
    /// The kind of the id in a `NOT_FOUND` error of the Trash.
    private static let trashNotFoundKind = "skill in the Trash"

    /// Resolves `Mutation.trashSkill`: moves the folder of a skill from one
    /// layer to the Trash of that layer.
    ///
    /// - Parameter arguments: The skill and the layer.
    /// - Returns: The trashed copy, with its trash id, the time of the trash,
    ///   and the copy of a lower layer that applies now.
    /// - Throws: `INVALID_SKILL` for an unknown layer name or a refused move,
    ///   `NOT_FOUND` when no layer, or not the given layer, holds the id,
    ///   `SKILL_READ_ONLY` when only read-only layers hold it, or a
    ///   `TrashError` of the file system.
    func trashSkill(
        context: SkillsGraphContext, arguments: SkillsGraphInputArguments<TrashSkillInput>
    ) async throws -> SkillsGraphSkill {
        let input = arguments.input
        let id = input.id.text
        let layer: SkillWriteLayer
        do {
            layer = try writableLayer(holding: id, requested: try input.layer.map(Self.layerName(of:)))
        } catch SkillsGraphError.skillReadOnly(let readOnlyID) {
            throw SkillsGraphTrashError.skillReadOnly(id: readOnlyID)
        }
        switch try SkillWriter(registry: registry).trash(name: id, layer: layer) {
        case .success(let result):
            return trashedItem(result.trashed)
        case .corrective(let message):
            throw SkillsGraphError.invalidSkill(message: message)
        }
    }

    /// Resolves `Mutation.restoreSkill`: puts a trashed copy of a skill back
    /// in its layer.
    ///
    /// - Parameter arguments: The skill, the trash id and the layer.
    /// - Returns: The skill that the registry gives for the id after the
    ///   restore.
    /// - Throws: `INVALID_SKILL` for an unknown layer name or a restored skill that
    ///   does not load, `SKILL_READ_ONLY` for a read-only layer, `NOT_FOUND`
    ///   when the Trash holds no copy of the id, or no copy with the trash id,
    ///   `SKILL_EXISTS` when the layer of the copy holds the id live, or a
    ///   `TrashError` of the file system.
    func restoreSkill(
        context: SkillsGraphContext, arguments: SkillsGraphInputArguments<RestoreSkillInput>
    ) async throws -> SkillsGraphSkill {
        let input = arguments.input
        let id = input.id.text
        let layer = try input.layer.map { try Self.writeLayer(of: try Self.layerName(of: $0)) }
        let writer = SkillWriter(registry: registry)
        let copies = try writer.trashedSkills(in: layer).filter { $0.name == id }
        guard let copy = SkillWriter.copy(in: copies, trashID: input.trashID?.text) else {
            throw GraphQLToolkitError.notFound(kind: Self.trashNotFoundKind, id: input.trashID?.text ?? id)
        }
        if writer.holders(of: id).contains(copy.layer.source) {
            throw SkillsGraphTrashError.skillExists(id: id, layer: copy.layer)
        }
        try Self.check(try writer.restore(name: id, trashID: copy.trashID, layer: copy.layer))
        guard let restored = skill(id: id) else {
            throw SkillsGraphError.invalidSkill(message: Self.unloadedRestoreMessage(id: id))
        }
        return restored
    }

    /// The message of a restore whose skill is back in its layer and does not
    /// load.
    ///
    /// - Parameter id: The id of the skill.
    /// - Returns: The message.
    private static func unloadedRestoreMessage(id: String) -> String {
        "The skill \"\(id)\" is back in its layer, but it does not load. Read diagnostics to see why."
    }

    /// Resolves `Mutation.emptyTrash`: deletes trashed skills for good. It is
    /// the only mutation that deletes a skill.
    ///
    /// - Parameter arguments: The ids and the layer, each one optional. The
    ///   input `{}` deletes each trashed skill of each writable layer. Rule 7
    ///   of EXTRAS-9 asks for the form `emptyTrash(input: EmptyTrashSkillsInput!)`,
    ///   thus the input itself is required.
    /// - Returns: The count and the ids of the deleted copies.
    /// - Throws: `INVALID_SKILL` for an unknown layer name or an empty list of ids,
    ///   `SKILL_READ_ONLY` for a read-only layer, `NOT_FOUND` when the ids
    ///   select no trashed copy, or a `TrashError` of the file system.
    func emptyTrash(
        context: SkillsGraphContext, arguments: SkillsGraphInputArguments<EmptyTrashSkillsInput>
    ) async throws -> EmptyTrashPayload {
        let input = arguments.input
        let layer = try input.layer.map { try Self.writeLayer(of: try Self.layerName(of: $0)) }
        let ids = input.ids?.map(\.text)
        let writer = SkillWriter(registry: registry)
        if let ids, let first = ids.first {
            let trashed = try writer.trashedSkills(in: layer)
            if !ids.contains(where: { id in trashed.contains { SkillWriter.selects(id, $0) } }) {
                throw GraphQLToolkitError.notFound(kind: Self.trashNotFoundKind, id: first)
            }
        }
        switch try writer.emptyTrash(ids: ids, layer: layer) {
        case .success(let result):
            return EmptyTrashPayload(
                count: result.count, ids: result.deleted.map { ToolkitID($0.name) },
                missingIDs: result.missingIDs.map { ToolkitID($0) })
        case .corrective(let message):
            throw SkillsGraphError.invalidSkill(message: message)
        }
    }

    /// One page of `Query.skills`: the live skills and the trashed copies that
    /// pass the one list with a filter of the registry (`SearchQuery.listPage`),
    /// in the order of `SkillTrashListing.items(live:registry:)`. It is the
    /// shared `Page` of Extras, thus it has `unknownKeys` too: the filter keys
    /// that no skill has, on an empty first page.
    ///
    /// - Parameters:
    ///   - filter: The text of the filter, or `nil`.
    ///   - request: The size and the cursor of the page.
    /// - Returns: The page.
    /// - Throws: `SearchQueryError` for a filter that is not a query,
    ///   `PageError` for a wrong cursor, or a `TrashError` of the file system.
    ///   `NOT_FOUND` cannot come: the list holds only the live skills of the
    ///   same snapshot of the contents.
    func listPage(filter: String?, request: PageRequest) throws -> Page<SkillsGraphSkill> {
        let contents = registry.skillContents()
        let items = try SkillTrashListing.items(live: registry.searchItems(), registry: registry)
            .filter { $0.trashed != nil || contents[$0.metadata.id] != nil }
        let page = try SearchQuery.listPage(
            of: items, filter: filter, order: nil, request: request, list: SkillPageList.skillsName)
        return try page.map { item in
            if let trashed = item.trashed {
                return trashedItem(trashed)
            }
            guard let content = contents[item.metadata.id] else {
                throw GraphQLToolkitError.notFound(kind: skillOperationNoun, id: item.metadata.id)
            }
            return SkillsGraphSkill(content)
        }
    }

    /// The object of a trashed copy, with the live skill of the same id that
    /// the trash uncovered in a lower layer.
    ///
    /// - Parameter trashed: The trashed copy.
    /// - Returns: The object.
    private func trashedItem(_ trashed: TrashedSkill) -> SkillsGraphSkill {
        let writer = SkillWriter(registry: registry)
        let uncovered = writer.uncoveredSource(of: trashed.name, below: trashed.layer.source) == nil
            ? nil : skill(id: trashed.name)
        return SkillsGraphSkill(trashed: trashed, uncovered: uncovered)
    }

    /// The layer that a `layer` text of an input names, in any case.
    ///
    /// - Parameter text: The `layer` text of the input.
    /// - Returns: The layer.
    /// - Throws: ``SkillsGraphError/invalidSkill(message:)`` for a text that
    ///   names no layer.
    private static func layerName(of text: String) throws -> SkillsGraphLayerName {
        guard let name = SkillsGraphLayerName(rawValue: text.uppercased()) else {
            let names = SkillsGraphLayerName.allCases.map(\.rawValue).joined(separator: ", ")
            throw SkillsGraphError.invalidSkill(message: "The layer \"\(text)\" is not valid. Give one of \(names).")
        }
        return name
    }
}

// MARK: - The schema

extension SkillsGraphAPI {
    /// Adds the mutations of the Trash and their types.
    ///
    /// - Parameter builder: The builder of the schema.
    static func addTrash(to builder: SchemaBuilder<SkillsGraphResolver, SkillsGraphContext>) {
        builder
            .add {
                Type(EmptyTrashPayload.self) {
                    Field("count", at: \.count)
                        .description("The count of the deleted folders of the Trash, also the ones that were not readable.")
                    Field("ids", at: \.ids).description("The id of the skill of each deleted trashed copy, newest first.")
                    Field("missingIDs", at: \.missingIDs)
                        .description("Each id of the input that selects no trashed copy, thus deleted nothing.")
                }
                .description("What emptyTrash deleted for good.")
                Input(TrashSkillInput.self) {
                    InputField("id", at: \.id).description("The id of the skill to move to the Trash.")
                    InputField("layer", at: \.layer)
                        .description(
                            "The layer to move it from, USER or PROJECT, which must hold the skill. "
                                + "Omit it for the writable layer of the highest precedence that holds the skill.")
                }
                .description("The fields of trashSkill.")
                Input(RestoreSkillInput.self) {
                    InputField("id", at: \.id).description("The id of the skill to put back.")
                    InputField("trashID", at: \.trashID)
                        .description("The trash id of one trashed copy. Omit it for the newest copy.")
                    InputField("layer", at: \.layer)
                        .description("The layer whose Trash to read, USER or PROJECT. Omit it for each writable layer.")
                }
                .description("The fields of restoreSkill.")
                Input(EmptyTrashSkillsInput.self, as: GraphQLCatalogGroupConformance.emptyTrashInputName(of: .skill)) {
                    InputField("ids", at: \.ids)
                        .description(
                            "The skills to delete: the id of a skill deletes each of its trashed copies, and a trash id "
                                + "deletes one copy. Omit them to delete each trashed skill.")
                    InputField("layer", at: \.layer)
                        .description("The layer whose Trash to empty, USER or PROJECT. Omit it for each writable layer.")
                }
                .description("The fields of emptyTrash.")
            }
            .addMutation {
                Field(TrashSkill.mutation, at: SkillsGraphResolver.trashSkill) {
                    Argument("input", at: \.input).description("The skill to move to the Trash.")
                }
                .description(
                    "Moves a skill and all its files to the Trash of its layer, and gives the trashed copy, with the "
                        + "copy of a lower layer that applies now in uncovered. Gives NOT_FOUND or SKILL_READ_ONLY for "
                        + "a skill that cannot go to the Trash.")
                Field(RestoreSkill.mutation, at: SkillsGraphResolver.restoreSkill) {
                    Argument("input", at: \.input).description("The skill to put back.")
                }
                .description(
                    "Puts a skill from the Trash back in its layer, and gives the skill that wins for the id. "
                        + "Gives NOT_FOUND for a copy that the Trash does not hold, and SKILL_EXISTS when the layer "
                        + "of the copy holds the id.")
                Field(EmptyTrash.mutation, at: SkillsGraphResolver.emptyTrash) {
                    Argument("input", at: \.input)
                        .description("The trashed skills to delete. The input {} deletes each trashed skill.")
                }
                .description(
                    "Deletes skills in the Trash for good, with no way to restore them. "
                        + "Gives NOT_FOUND when the ids select no trashed copy.")
            }
    }
}
