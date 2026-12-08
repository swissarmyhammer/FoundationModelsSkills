import Foundation
import FoundationModelsExtras

// The Trash of a skill (decision of the user, 2026-12-07: "A Trash folder
// inside each layer"). The shared store of Extras (`LayerTrash`) moves a skill
// folder into one folder `<layer root>/.trash/skills/<ULID>/` with one rename,
// puts it back, and deletes it for good. The store names the entry of that
// folder; this file reads only `TrashEntry.originalPath` and `TrashEntry.url`.
// `TrashEntry.url` is the renamed skill folder itself, thus `<url>/SKILL.md`
// is the skill file in the Trash (Extras SHARED-SURFACES, answer (a)). This
// file keeps only the mapping of a skill: which layer holds the id, a trash
// entry to a skill, and the reload of the registry.

/// One skill in the Trash of a writable layer.
public struct TrashedSkill: Sendable, Equatable, Encodable {
    /// The name of the skill: the name of its folder before the trash.
    public var name: String

    /// The writable layer whose Trash holds the skill. A restore puts the skill
    /// back in this layer.
    public var layer: SkillWriteLayer

    /// The trash id: the ULID of the folder of this trash. It keeps two
    /// trashes of one name apart, and it gives the time of the trash.
    public var trashID: String

    /// The time of the trash.
    public var trashedAt: Date

    /// The absolute path of the skill folder in the Trash.
    public var path: String

    /// The absolute path of the root folder of the layer whose Trash holds
    /// the skill.
    public var layerRoot: String

    /// Creates a trashed skill by directly assigning every field.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - layer: The writable layer whose Trash holds the skill.
    ///   - trashID: The trash id.
    ///   - trashedAt: The time of the trash.
    ///   - path: The absolute path of the skill folder in the Trash.
    ///   - layerRoot: The absolute path of the root folder of the layer.
    public init(
        name: String, layer: SkillWriteLayer, trashID: String, trashedAt: Date, path: String, layerRoot: String
    ) {
        self.name = name
        self.layer = layer
        self.trashID = trashID
        self.trashedAt = trashedAt
        self.path = path
        self.layerRoot = layerRoot
    }

    /// The skill of one entry of the Trash of a layer, or `nil` for an entry
    /// whose original path is not one folder name, thus not a skill.
    ///
    /// - Parameters:
    ///   - entry: The entry of the shared store.
    ///   - layer: The writable layer whose Trash holds the entry.
    ///   - root: The root of that layer.
    init?(entry: TrashEntry, layer: SkillWriteLayer, root: URL) {
        let name = entry.originalPath.trimmingCharacters(in: Self.pathSeparators)
        guard SkillWriter.isSinglePathComponent(name) else { return nil }
        self.init(
            name: name, layer: layer, trashID: entry.trashID, trashedAt: entry.trashedAt,
            path: entry.url.path, layerRoot: root.path)
    }

    /// The characters around the original path of an entry that are not part
    /// of the name of the skill.
    private static let pathSeparators = CharacterSet(charactersIn: "/")
}

/// What one successful `trash` of `SkillWriter` changed.
public struct SkillTrashResult: Sendable, Equatable, Encodable {
    /// The skill in the Trash.
    public var trashed: TrashedSkill

    /// The name of the layer whose copy of the skill the registry gives after
    /// the trash, for example `defaults`, or `nil` when no copy of the skill
    /// loads. A copy in a lower layer becomes the live skill.
    public var visibleCopyLayer: String?

    /// Creates a result by directly assigning every field.
    ///
    /// - Parameters:
    ///   - trashed: The skill in the Trash.
    ///   - visibleCopyLayer: The name of the layer of the copy that loads now,
    ///     or `nil`.
    public init(trashed: TrashedSkill, visibleCopyLayer: String?) {
        self.trashed = trashed
        self.visibleCopyLayer = visibleCopyLayer
    }
}

/// The outcome of one `trash` of `SkillWriter`: what the trash changed, or a
/// corrective message for the model when nothing moved.
public typealias SkillTrashOutcome = CorrectiveOutcome<SkillTrashResult>

/// What one successful `restore` of `SkillWriter` changed.
public struct SkillRestoreResult: Sendable, Equatable, Encodable {
    /// The trashed copy that the restore put back.
    public var restored: TrashedSkill

    /// The absolute path of the skill folder in its layer again.
    public var path: String

    /// The trash id of each other copy of the same name that stays in the
    /// Trash, newest first.
    public var otherTrashIDs: [String]

    /// Creates a result by directly assigning every field.
    ///
    /// - Parameters:
    ///   - restored: The trashed copy that the restore put back.
    ///   - path: The absolute path of the skill folder in its layer again.
    ///   - otherTrashIDs: The trash id of each other copy that stays.
    public init(restored: TrashedSkill, path: String, otherTrashIDs: [String]) {
        self.restored = restored
        self.path = path
        self.otherTrashIDs = otherTrashIDs
    }
}

/// The outcome of one `restore` of `SkillWriter`: what the restore changed,
/// or a corrective message for the model when nothing moved.
public typealias SkillRestoreOutcome = CorrectiveOutcome<SkillRestoreResult>

/// What one successful `emptyTrash` of `SkillWriter` deleted.
public struct SkillEmptyTrashResult: Sendable, Equatable, Encodable {
    /// The trashed skills that the empty deleted for good, newest first.
    public var deleted: [TrashedSkill]

    /// The absolute path of each folder of the Trash that was not a readable
    /// entry and that the empty deleted too.
    public var unreadablePaths: [String]

    /// The ids that the call gave and that select no trashed copy.
    public var missingIDs: [String]

    /// The count of the deleted folders: the readable copies and the
    /// unreadable folders together.
    public var count: Int {
        deleted.count + unreadablePaths.count
    }

    /// Creates a result by directly assigning every field.
    ///
    /// - Parameters:
    ///   - deleted: The trashed skills that the empty deleted.
    ///   - unreadablePaths: The folders that were not a readable entry.
    ///   - missingIDs: The ids that select no trashed copy.
    public init(deleted: [TrashedSkill], unreadablePaths: [String], missingIDs: [String]) {
        self.deleted = deleted
        self.unreadablePaths = unreadablePaths
        self.missingIDs = missingIDs
    }
}

/// The outcome of one `emptyTrash` of `SkillWriter`: what the empty deleted,
/// or a corrective message for the model when nothing was deleted.
public typealias SkillEmptyTrashOutcome = CorrectiveOutcome<SkillEmptyTrashResult>

extension SkillWriter {
    /// The noun of the Trash of a skill: the folder `.trash/skills/` of a
    /// layer.
    static let trashNoun = SkillsTool.toolName

    /// One trashed skill with the entry of the shared store and the root of
    /// its layer.
    struct TrashCopy {
        /// The trashed skill.
        let skill: TrashedSkill

        /// The entry of the shared store.
        let entry: TrashEntry

        /// The root of the layer whose Trash holds the entry.
        let root: URL
    }

    /// Moves the folder `<root>/<name>/` of `layer` to the Trash of that
    /// layer, with each of its files, and reloads the registry. The time of
    /// the trash is now.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - layer: The layer to write. The default is ``SkillWriteLayer/default``.
    /// - Returns: The skill in the Trash, or a corrective message.
    /// - Throws: A `TrashError` of the file system.
    public func trash(name: String, layer: SkillWriteLayer = .default) throws -> SkillTrashOutcome {
        try trash(name: name, layer: layer, at: Date())
    }

    /// Moves the folder `<root>/<name>/` of `layer` to the Trash of that
    /// layer, with each of its files, and reloads the registry.
    ///
    /// The move is one rename, thus the files stay byte for byte. A copy of
    /// the skill in another layer stays, and a copy in a lower layer becomes
    /// the live skill: the result names its layer. A live copy in a higher
    /// layer covered the trashed one already, thus the result names no layer
    /// for it.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - layer: The layer to write.
    ///   - date: The time of the trash.
    /// - Returns: The skill in the Trash, or a corrective message: for a bad
    ///   name, a layer that the registry does not have, or a layer that does
    ///   not hold the skill. A skill that only read-only layers hold cannot go
    ///   to the Trash.
    /// - Throws: A `TrashError` of the file system.
    public func trash(name: String, layer: SkillWriteLayer, at date: Date) throws -> SkillTrashOutcome {
        let outcome: SkillTrashOutcome = try write(name: name, layer: layer) { target in
            guard target.holdsFolder else {
                return .corrective(missingFolderMessage(target, for: .trash))
            }
            let entry = try Self.layerTrash(at: target.layer.root).trash(name, at: date)
            guard let trashed = TrashedSkill(entry: entry, layer: target.writeLayer, root: target.layer.root) else {
                throw TrashError.io("The Trash gave no skill folder for `\(name)`.")
            }
            return .success(SkillTrashResult(trashed: trashed, visibleCopyLayer: nil))
        }
        guard case .success(var result) = outcome else { return outcome }
        result.visibleCopyLayer = uncoveredSource(of: name, below: layer.source).map(Self.layerName(of:))
        return .success(result)
    }

    /// The source of the layer of the live skill `name`, when that layer is
    /// lower than the layer of `source`: the copy that a trash in that layer
    /// uncovers.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - source: The source of the layer of the trashed copy.
    /// - Returns: The source, or `nil` when no live copy loads or the live
    ///   copy is not lower.
    func uncoveredSource(of name: String, below source: DotfolderStack.Source) -> DotfolderStack.Source? {
        guard let live = registry.records().first(where: { $0.id == name }),
            let liveIndex = registry.layers.lastIndex(where: { $0.source == live.layer }),
            let trashIndex = registry.layers.lastIndex(where: { $0.source == source }),
            liveIndex < trashIndex
        else { return nil }
        return live.layer
    }

    /// Each skill in the Trash of the writable layers of the registry, newest
    /// first.
    ///
    /// - Parameter layer: The one layer to read, or `nil` for each writable
    ///   layer.
    /// - Returns: The trashed skills.
    /// - Throws: A `TrashError` of the file system.
    public func trashedSkills(in layer: SkillWriteLayer? = nil) throws -> [TrashedSkill] {
        try trashCopies(in: layer).map(\.skill)
    }

    /// Puts the newest trashed copy of the skill `name` back in its layer,
    /// and reloads the registry.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - trashID: The trash id of the copy, or `nil` for the newest copy.
    /// - Returns: The copy that came back, or a corrective message.
    /// - Throws: A `TrashError` of the file system.
    public func restore(name: String, trashID: String? = nil) throws -> SkillRestoreOutcome {
        try restore(name: name, trashID: trashID, layer: nil)
    }

    /// Puts a trashed copy of the skill `name` back in its layer, and reloads
    /// the registry.
    ///
    /// A live skill of the same name in the layer that the restore writes to
    /// refuses the restore, and nothing changes: a restore never merges two
    /// folders. A skill of the same name in another layer does not refuse it.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - trashID: The trash id of the copy, or `nil` for the newest copy.
    ///   - layer: The one layer whose Trash to read, or `nil` for each
    ///     writable layer.
    /// - Returns: The copy that came back, or a corrective message: for a bad
    ///   name, a layer that the registry does not have, a name or a trash id
    ///   that the Trash does not hold, or a live skill of that name in the
    ///   layer of the copy.
    /// - Throws: A `TrashError` of the file system.
    public func restore(name: String, trashID: String?, layer: SkillWriteLayer?) throws -> SkillRestoreOutcome {
        guard Self.isSinglePathComponent(name) else {
            return .corrective(Self.badNameMessage(name))
        }
        if let layer, !registry.layers.contains(where: { $0.source == layer.source }) {
            return .corrective(missingLayerMessage(layer))
        }
        let copies = try trashCopies(in: layer).filter { $0.skill.name == name }
        guard let chosen = Self.copy(in: copies.map(\.skill), trashID: trashID),
            let copy = copies.first(where: { $0.skill == chosen })
        else {
            return .corrective(Self.missingCopyMessage(name: name, trashID: trashID, copies: copies.map(\.skill)))
        }
        if holders(of: name).contains(chosen.layer.source) {
            return .corrective(Self.occupiedLayerMessage(name: name, layer: chosen.layer))
        }
        let restored: URL
        do {
            restored = try Self.layerTrash(at: copy.root).restore(copy.entry)
        } catch TrashError.exists {
            return .corrective(Self.occupiedLayerMessage(name: name, layer: chosen.layer))
        } catch TrashError.notFound {
            return .corrective(Self.missingCopyMessage(name: name, trashID: chosen.trashID, copies: []))
        }
        registry.reload()
        let others = copies.map(\.skill.trashID).filter { $0 != chosen.trashID }
        return .success(SkillRestoreResult(restored: chosen, path: restored.path, otherTrashIDs: others))
    }

    /// Deletes trashed skills for good. It is the only write that deletes a
    /// skill. The catalog does not change, thus no reload follows.
    ///
    /// With no `ids`, the store empties the Trash of the skills of each layer
    /// in scope, also a folder that is not a readable entry: it is the only way
    /// to delete a broken one (Extras SHARED-SURFACES, answer (c)).
    ///
    /// - Parameters:
    ///   - ids: The trashed skills to delete, or `nil` for each trashed skill.
    ///     A skill name selects each trashed copy of that skill, and a trash id
    ///     selects one copy.
    ///   - layer: The one layer whose Trash to empty, or `nil` for each
    ///     writable layer.
    /// - Returns: The deleted skills, or a corrective message: for a layer
    ///   that the registry does not have, an empty list of ids, or ids that no
    ///   Trash holds.
    /// - Throws: A `TrashError` of the file system.
    public func emptyTrash(ids: [String]?, layer: SkillWriteLayer?) throws -> SkillEmptyTrashOutcome {
        if let layer, !registry.layers.contains(where: { $0.source == layer.source }) {
            return .corrective(missingLayerMessage(layer))
        }
        guard let ids else {
            let results = try trashLayers(in: layer).map { root, writeLayer in
                Self.emptied(try Self.layerTrash(at: root).empty(nil)) { entry in
                    TrashedSkill(entry: entry, layer: writeLayer, root: root)
                }
            }
            return .success(Self.merged(results, missingIDs: []))
        }
        guard !ids.isEmpty else {
            return .corrective(Self.noIDsMessage)
        }
        let copies = try trashCopies(in: layer)
        let chosen = copies.filter { copy in ids.contains { Self.selects($0, copy.skill) } }
        let missing = ids.filter { id in !copies.contains { Self.selects(id, $0.skill) } }
        guard !chosen.isEmpty else {
            return .corrective(Self.notInTrashMessage(missing))
        }
        let groups = Dictionary(grouping: chosen) { $0.root }
        let results = try groups.keys.sorted { $0.path < $1.path }.map { root in
            let group = groups[root] ?? []
            return Self.emptied(try Self.layerTrash(at: root).empty(group.map(\.entry))) { entry in
                group.first { $0.entry == entry }?.skill
            }
        }
        return .success(Self.merged(results, missingIDs: missing))
    }

    /// The result of the empty of the Trash of one layer.
    ///
    /// - Parameters:
    ///   - emptied: What the store deleted.
    ///   - skill: Gives the trashed skill of a deleted entry, or `nil` for an
    ///     entry that is not a skill.
    /// - Returns: The result, with no missing id.
    private static func emptied(
        _ emptied: TrashEmptied, skill: (TrashEntry) -> TrashedSkill?
    ) -> SkillEmptyTrashResult {
        SkillEmptyTrashResult(
            deleted: emptied.entries.compactMap(skill), unreadablePaths: emptied.unreadable.map(\.path),
            missingIDs: [])
    }

    /// The results of the empty of the Trash of some layers as one result.
    ///
    /// - Parameters:
    ///   - results: The result of each layer.
    ///   - missingIDs: The ids of the call that select no trashed copy.
    /// - Returns: The result, with the deleted skills newest first.
    private static func merged(_ results: [SkillEmptyTrashResult], missingIDs: [String]) -> SkillEmptyTrashResult {
        SkillEmptyTrashResult(
            deleted: newestFirst(results.flatMap(\.deleted)), unreadablePaths: results.flatMap(\.unreadablePaths),
            missingIDs: missingIDs)
    }

    /// Whether an id of `emptyTrash` selects a trashed copy: the name of the
    /// skill selects each copy, and a trash id, in any case, selects one copy.
    ///
    /// - Parameters:
    ///   - id: The id of the call.
    ///   - skill: A trashed copy.
    /// - Returns: `true` when the id selects the copy.
    static func selects(_ id: String, _ skill: TrashedSkill) -> Bool {
        id == skill.name || Trash.isSameTrashID(id, skill.trashID)
    }

    /// The copy of `copies` that a restore puts back.
    ///
    /// - Parameters:
    ///   - copies: The trashed copies of one name, newest first.
    ///   - trashID: The trash id of the copy, in any case, or `nil` for the
    ///     newest copy.
    /// - Returns: The copy, or `nil` when no copy has the trash id.
    static func copy(in copies: [TrashedSkill], trashID: String?) -> TrashedSkill? {
        guard let trashID else { return copies.first }
        return copies.first { Trash.isSameTrashID($0.trashID, trashID) }
    }

    // MARK: - Support

    /// The trashed copies of the writable layers of the registry, newest
    /// first.
    ///
    /// - Parameter layer: The one layer to read, or `nil` for each writable
    ///   layer.
    /// - Returns: The copies.
    /// - Throws: A `TrashError` of the file system.
    private func trashCopies(in layer: SkillWriteLayer?) throws -> [TrashCopy] {
        // `entries()` gives `[]` for a layer with no Trash folder (Extras
        // SHARED-SURFACES, answer (b)).
        let copies = try trashLayers(in: layer).flatMap { root, writeLayer in
            try Self.layerTrash(at: root).entries().compactMap { entry in
                TrashedSkill(entry: entry, layer: writeLayer, root: root).map { skill in
                    TrashCopy(skill: skill, entry: entry, root: root)
                }
            }
        }
        return copies.sorted { Self.isNewer($0.skill, than: $1.skill) }
    }

    /// The root and the writable layer of each layer of the registry that has
    /// a Trash, in the order of the registry.
    ///
    /// - Parameter layer: The one layer, or `nil` for each writable layer.
    /// - Returns: The roots and the layers.
    private func trashLayers(in layer: SkillWriteLayer?) -> [(root: URL, layer: SkillWriteLayer)] {
        registry.layers.compactMap { registryLayer in
            guard let writeLayer = SkillWriteLayer(source: registryLayer.source), layer.map({ $0 == writeLayer }) ?? true
            else { return nil }
            return (registryLayer.root, writeLayer)
        }
    }

    /// The trashed skills of `skills`, newest first.
    ///
    /// - Parameter skills: The trashed skills.
    /// - Returns: The same skills, newest first.
    private static func newestFirst(_ skills: [TrashedSkill]) -> [TrashedSkill] {
        skills.sorted { isNewer($0, than: $1) }
    }

    /// Whether `skill` went to the Trash after `other`: the one order of the
    /// Trash, the trash id descending (`Trash.isNewer(_:than:)`).
    ///
    /// - Parameters:
    ///   - skill: A trashed skill.
    ///   - other: Another trashed skill.
    /// - Returns: `true` when `skill` is the newer one.
    static func isNewer(_ skill: TrashedSkill, than other: TrashedSkill) -> Bool {
        Trash.isNewer(skill.trashID, than: other.trashID)
    }

    /// The shared store of the Trash of the skills of one layer.
    ///
    /// - Parameter root: The root of the layer.
    /// - Returns: The store.
    private static func layerTrash(at root: URL) -> LayerTrash {
        LayerTrash(root: root, noun: trashNoun)
    }

    // MARK: - Corrective messages

    /// The corrective message for an `emptyTrash` with an empty list of ids.
    private static let noIDsMessage =
        "The list of ids is empty, thus nothing was deleted. Give one id or more, or leave the ids out "
        + "to delete each skill in the Trash."

    /// The corrective message for an `emptyTrash` of ids that select no
    /// trashed copy.
    ///
    /// - Parameter ids: The ids of the call.
    /// - Returns: The corrective message.
    private static func notInTrashMessage(_ ids: [String]) -> String {
        "No skill with the id or the trash id \(quotedList(ids)) is in the Trash, thus nothing was deleted. "
            + listTrashAdvice
    }

    /// The corrective message for a restore that finds no copy.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - trashID: The trash id of the call, or `nil`.
    ///   - copies: The copies of the name in the Trash.
    /// - Returns: The corrective message.
    private static func missingCopyMessage(name: String, trashID: String?, copies: [TrashedSkill]) -> String {
        guard let trashID, !copies.isEmpty else {
            return "The skill `\(name)` is not in the Trash. " + listTrashAdvice
        }
        return "No copy of `\(name)` in the Trash has the trash id `\(trashID)`. "
            + "Give the trash id \(quotedList(copies.map(\.trashID))), or leave it out for the newest copy."
    }

    /// The corrective message for a restore of a name that a writable layer
    /// holds live. Nothing changed.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - layer: The writable layer that holds the live skill.
    /// - Returns: The corrective message.
    private static func occupiedLayerMessage(name: String, layer: SkillWriteLayer) -> String {
        "The skill `\(name)` is already in the \(layer.rawValue) layer, thus the restore changed nothing. "
            + "Move that skill to the Trash first, or give it another name, and then restore again."
    }

    /// The advice that tells how to see the Trash.
    private static let listTrashAdvice =
        "Call `\(ListSkill.opString)` with the filter `is:\(Trash.metadataKey)` to see the Trash."
}
