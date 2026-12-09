import Foundation
import FoundationModelsExtras

/// The layer of a registry that `SkillWriter` can write: the user layer or
/// the project layer.
///
/// The name of the option and its values are the same as the `layer` option
/// of the `agents` tool (AG-9, FoundationModelsAgents), thus a model gives the
/// same words to the two tools. ``default`` is `user` (D175).
///
/// The `.defaults` and `.marketplace` layers of a `DotfolderStack` are
/// read-only, thus this type has no case for them.
public enum SkillWriteLayer: String, CaseIterable, Sendable, Encodable {
    /// The user layer, for all projects. In the app its root is
    /// `<iCloud container>/Documents/Agents/_skills/`.
    case user

    /// The project layer, for this project only. In the app its root is
    /// `<cwd>/.skills/`.
    case project

    /// The layer of an add that names no layer. The tool and the endpoint
    /// give each other write with no layer to
    /// `SkillWriter.writableLayer(holding:)` (D251).
    public static let `default`: SkillWriteLayer = .user

    /// The source of the registry layer that this value names.
    public var source: DotfolderStack.Source {
        switch self {
        case .user: .user
        case .project: .project
        }
    }

    /// The writable layer of `source`, or `nil` for a read-only source.
    ///
    /// - Parameter source: The source of a registry layer.
    init?(source: DotfolderStack.Source) {
        switch source {
        case .user: self = .user
        case .project: self = .project
        case .defaults, .marketplace: return nil
        }
    }
}

/// What one successful write of `SkillWriter` changed.
public struct SkillWriteResult: Sendable, Equatable, Encodable {
    /// The name of the skill: the name of its folder.
    public var name: String

    /// The layer that the write changed.
    public var layer: SkillWriteLayer

    /// The absolute path that the write changed: the file that `add`, `edit`
    /// or `update` wrote.
    public var path: String

    /// Creates a result by directly assigning every field.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - layer: The layer that the write changed.
    ///   - path: The absolute path that the write changed.
    public init(name: String, layer: SkillWriteLayer, path: String) {
        self.name = name
        self.layer = layer
        self.path = path
    }
}

/// Adds, edits and updates the files of a skill in the `.user` or `.project`
/// layer of a `SkillsRegistry`, moves a skill to the Trash of its layer and
/// back, and then reloads the registry. The functions of the Trash are in
/// `SkillWriter+Trash.swift`.
///
/// The target root of a write is the root of the highest-precedence layer of
/// `registry.layers` whose source is the source of the `SkillWriteLayer`.
/// The host gives these roots through its `DotfolderStack`; this type never
/// computes a path of its own. A registry from `init(roots:)` labels each root
/// `.project` (`untrustedLayers(for:)`), thus such a registry has no `.user`
/// layer, and a write to `.user` is refused.
///
/// The `.defaults` and `.marketplace` layers are read-only. A write never
/// changes them. To change a skill that only a read-only layer holds, the
/// model adds a skill of the same name in a writable layer, which overrides
/// it. The tags and the `enabled` value of such a skill are the exception:
/// they go to the facts file of the user layer (`SkillFactsFile`), thus a
/// person can tag, enable and disable a marketplace skill.
///
/// Each refusal throws a `SkillRefusal`, a coded error with a text for a
/// person and a text for a model, and the refused write changes no file:
///
/// - a name that is not one path component;
/// - a layer that the registry does not have;
/// - `add` of a folder that the layer already holds;
/// - `edit`, `update` or `trash` of a folder that the layer does not hold;
/// - `edit` of a path that leaves the skill folder (the path rules of
///   `ReadResource`);
/// - a `SKILL.md` that `SkillValidator` gives a warning or a skip for;
/// - a `SKILL.md` with a template whose syntax is wrong;
/// - a frontmatter that the line edit cannot change (`UNEDITABLE_FILE`).
///
/// A failure of the file system is not a refusal, and it throws its own
/// error. After each
/// successful write the writer calls `registry.reload()`, thus
/// `registry.metadata()` shows the change when the call returns, and
/// `onReload` gives one value. No gate stands in front of a write (D78, D87).
public struct SkillWriter: Sendable {
    /// The registry whose layers this writer writes and reloads.
    public let registry: SkillsRegistry

    /// Creates a writer of the layers of `registry`.
    ///
    /// - Parameter registry: The registry to write and reload.
    public init(registry: SkillsRegistry) {
        self.registry = registry
    }

    /// Makes the folder `<root>/<name>/` and its `SKILL.md` in `layer`.
    ///
    /// - Parameters:
    ///   - name: The name of the new skill, which is the name of its folder.
    ///   - skillMarkdown: The full text of the `SKILL.md`.
    ///   - layer: The layer to write. The default is ``SkillWriteLayer/default``.
    /// - Returns: The file that the write made.
    /// - Throws: `SkillRefusal` for a refused write, or whatever the file
    ///   system throws when it makes the folder or writes the file. The
    ///   writer then removes the folder that it made.
    public func add(
        name: String, skillMarkdown: String, layer: SkillWriteLayer = .default
    ) throws -> SkillWriteResult {
        try write(name: name, layer: layer) { target in
            guard !target.holdsFolder else {
                throw SkillRefusal.skillExists(name: target.name, layer: target.writeLayer)
            }
            let fileURL = target.folder.appendingPathComponent(Self.skillFileName)
            try checkSkillFile(skillMarkdown, at: fileURL, of: target)
            try Self.makeFolder(target.folder, thenWrite: skillMarkdown, to: fileURL)
            return target.result(path: fileURL)
        }
    }

    /// Writes `content` to the file `path` of the skill `name` in `layer`.
    ///
    /// The skill folder must be in `layer`. The path uses the rules of
    /// `ReadResource`: it is relative, it has no `..` component, and it stays
    /// in `<root>/<name>/` after its symbolic links are resolved. A new file
    /// gets the folders above it. A write of `SKILL.md` is valid only when
    /// `SkillValidator` gives no warning and no skip for it, and the syntax of
    /// each template is correct.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - path: The path of the file, relative to the skill folder.
    ///   - content: The full new text of the file.
    ///   - layer: The layer to write. The default is ``SkillWriteLayer/default``.
    /// - Returns: The file that the write changed.
    /// - Throws: `SkillRefusal` for a refused write, or whatever the file
    ///   system throws when it makes a folder or writes the file.
    public func edit(
        name: String, path: String, content: String, layer: SkillWriteLayer = .default
    ) throws -> SkillWriteResult {
        try write(name: name, layer: layer) { target in
            guard target.holdsFolder else {
                throw folderRefusal(target, for: .edit)
            }
            let fileURL = target.folder.appendingPathComponent(path)
            guard ResourcePathRules.isWellFormedRelativePath(path),
                let relativePath = PathConfinement.relativePath(of: fileURL, in: target.folder)
            else {
                throw SkillRefusal.deniedPath(path)
            }
            if relativePath == Self.skillFileName {
                try checkSkillFile(content, at: fileURL, of: target)
            }
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            return target.result(path: fileURL)
        }
    }

    /// Writes a new description, a new body, or the two, into the
    /// `SKILL.md` of the skill `name` in `layer`.
    ///
    /// The writer reads the current file of the layer through a
    /// `DotfolderStack` of that one layer, and splits it with the split of
    /// Extras. A new description writes the frontmatter again, with the
    /// other keys in their order; a new body keeps the frontmatter text. The
    /// new file must be valid, the same as for `edit`.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - description: The new description, or `nil` for no change.
    ///   - body: The new body, or `nil` for no change.
    ///   - layer: The layer to write. The default is ``SkillWriteLayer/default``.
    /// - Returns: The file that the write changed.
    /// - Throws: `SkillRefusal` for a refused write, or whatever the YAML
    ///   emitter or the file system throws.
    public func update(
        name: String, description: String?, body: String?, layer: SkillWriteLayer = .default
    ) throws -> SkillWriteResult {
        try update(name: name, description: description, body: body, enabled: nil, layer: layer)
    }

    /// Writes a new description, a new body, a new `enabled` value, or more
    /// than one of them, into the `SKILL.md` of the skill `name` in `layer`.
    ///
    /// All the changes are one write and one reload. The new file must be
    /// valid, the same as for `edit`, with one exception: a write of only the
    /// `enabled` value does not check the other parts of the file. Thus a
    /// skill that loads with a warning can be turned off and on again.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - description: The new description, or `nil` for no change.
    ///   - body: The new body, or `nil` for no change.
    ///   - enabled: Whether the skill is on, or `nil` for no change. It
    ///     replaces each current value, also one that is not a bool.
    ///   - layer: The layer to write. The default is ``SkillWriteLayer/default``.
    /// - Returns: The file that the write changed.
    /// - Throws: `SkillRefusal` for a refused write, or whatever the YAML
    ///   emitter or the file system throws.
    public func update(
        name: String, description: String?, body: String?, enabled: Bool?, layer: SkillWriteLayer = .default
    ) throws -> SkillWriteResult {
        try update(name: name, description: description, body: body, enabled: enabled, tagEdit: nil, layer: layer)
    }

    /// Writes a new description, a new body, a new `enabled` value, new
    /// tags, or more than one of them, into the `SKILL.md` of the skill
    /// `name` in `layer`.
    ///
    /// The one call
    /// `CatalogTags.write(id:itemFile:changes:body:tags:facts:check:)` of
    /// Extras does the whole edit (rules h and w of the tags design), with an
    /// empty `TagEdit` when the call changes no tag: the field
    /// changes, the body and the added tags go to the `SKILL.md` in one line
    /// edit, a removed tag goes from the `SKILL.md` and from the facts entry
    /// of the skill, and Extras orders the two writes and puts the facts
    /// entry back when the write of the `SKILL.md` fails. This writer orders
    /// no write. The check of a new description or body is the `check` of
    /// that call: it gets the new text before any write.
    ///
    /// A refused call writes nothing: a new description or body must give a
    /// valid file, the same as for `edit`; a frontmatter that cannot be edited
    /// by lines throws ``SkillRefusal/uneditableFile(name:reason:changesContent:)``
    /// (`UNEDITABLE_FILE`);
    /// and a removal of a tag that only `metadata.tags` has is refused,
    /// because the line edit cannot change a nested key. A write of only
    /// `enabled`, only tags, or the two does not check the other parts of the
    /// file, the same as for ``update(name:description:body:enabled:layer:)``.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - description: The new description, or `nil` for no change.
    ///   - body: The new body, or `nil` for no change.
    ///   - enabled: Whether the skill is on, or `nil` for no change.
    ///   - tagEdit: The tags to add and to remove, or `nil` for no change.
    ///   - layer: The layer to write.
    /// - Returns: The file that the write changed.
    /// - Throws: `SkillRefusal` for a refused write (also `UNEDITABLE_FILE`
    ///   for a frontmatter that cannot be edited by lines), whatever the YAML
    ///   emitter or the file system throws, and `TagWriteError` (`FILE_FAILED`)
    ///   or `TagEditError` (`INVALID_TAGS`) of the shared call; the tool and
    ///   the endpoint give each one with its code (``codedWriteError(_:)``).
    func update(
        name: String, description: String?, body: String?, enabled: Bool?, tagEdit: SkillTagEdit?,
        layer: SkillWriteLayer
    ) throws -> SkillWriteResult {
        try write(name: name, layer: layer) { target in
            let relativePath = "\(name)/\(Self.skillFileName)"
            guard target.holdsFolder, let current = DotfolderStack(layers: [target.layer]).content(relativePath) else {
                throw folderRefusal(target, for: .edit)
            }
            let changesContent = description != nil || body != nil
            let fileURL = target.folder.appendingPathComponent(Self.skillFileName)
            let check = { (text: String) throws -> Void in
                if changesContent {
                    try checkSkillFile(text, at: fileURL, of: target)
                }
            }
            if let tagEdit, let tag = SkillFileText.nestedOnlyTag(in: tagEdit.remove, of: current) {
                throw SkillRefusal.nestedTag(tag: tag, filePath: fileURL.path)
            }
            do {
                // A write with no tag change gives an empty `TagEdit`: each
                // write of a writable skill is the one shared call (rule w).
                let edit = try tagEdit?.edit ?? CatalogTags.edit(add: [], remove: [])
                try CatalogTags.write(
                    id: name, itemFile: fileURL,
                    changes: SkillFileText.fieldChanges(description: description, enabled: enabled),
                    body: body.map(SkillFileText.bodyText), tags: edit,
                    facts: SkillFactsFile.facts(in: registry.layers), check: check)
                return target.result(path: fileURL)
            } catch let error as FrontmatterEditError {
                throw SkillRefusal.uneditableFile(name: name, reason: error.message, changesContent: changesContent)
            }
        }
    }

    /// The decoded frontmatter of the text of a `SKILL.md` that a write
    /// changes: the writer reads its tags before the write. No stack reads a
    /// file of one layer of a write, thus this file splits the text itself
    /// (the exemption of `LoadingBoundaryTests`).
    ///
    /// - Parameter fileText: The full text of the file.
    /// - Returns: The frontmatter, or `nil` when the file has none or it does
    ///   not decode.
    static func frontmatter(inSkillFile fileText: String) -> SkillFrontmatter? {
        guard let text = FrontmatterDocument.split(text: fileText).frontmatter,
            case .decoded(let decoded, _) = FrontmatterDecoder.decode(frontmatter: text)
        else {
            return nil
        }
        return decoded
    }

    /// The coded error of a write that the tool and the endpoint give with its
    /// own code: a refusal of the writer (``SkillRefusal``), a frontmatter
    /// that the line edit cannot change (`FrontmatterEditError`,
    /// `UNEDITABLE_FILE`), a refused tag change (`TagEditError`,
    /// `INVALID_TAGS`) and a failed write (`TagWriteError`, `FILE_FAILED`).
    /// This is the one list of these errors: the tool answers each one with
    /// its `toolAnswer`, and the endpoint gives each one as its error.
    ///
    /// - Parameter error: An error that a write threw.
    /// - Returns: The coded error, or `nil` for each other error, which is a
    ///   failure of the file system.
    static func codedWriteError(_ error: any Error) -> (any CodedError)? {
        switch error {
        case let error as SkillRefusal: return error
        case let error as FrontmatterEditError: return error
        case let error as TagEditError: return error
        case let error as TagWriteError: return error
        default: return nil
        }
    }

    // MARK: - The target of a write

    /// The skill folder of one write, in the layer that the write changes.
    struct Target {
        /// The name of the skill.
        let name: String

        /// The writable layer that the model named.
        let writeLayer: SkillWriteLayer

        /// The registry layer of `writeLayer`.
        let layer: DotfolderStack.Layer

        /// The position of `layer` in the layers of the registry, lowest
        /// precedence first.
        let layerIndex: Int

        /// The skill folder, `<root>/<name>/`.
        var folder: URL {
            layer.root.appendingPathComponent(name, isDirectory: true)
        }

        /// Whether `layer` holds the skill folder, as a folder that stays in
        /// the layer root.
        var holdsFolder: Bool {
            !DotfolderStack(layers: [layer]).layerDirectories(name).isEmpty
        }

        /// The result of a write of this target that changed `url`.
        ///
        /// - Parameter url: The file or the folder that the write changed.
        /// - Returns: The result.
        func result(path url: URL) -> SkillWriteResult {
            SkillWriteResult(name: name, layer: writeLayer, path: url.path)
        }
    }

    /// Finds the target of a write, runs `body` on it, and reloads the
    /// registry when `body` gives a success.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - layer: The writable layer that the model named.
    ///   - body: The write of the target.
    /// - Returns: The result of `body`.
    /// - Throws: ``SkillRefusal/invalidName(_:)`` for a bad name,
    ///   ``SkillRefusal/missingLayer(_:available:)`` for a layer that the
    ///   registry does not have, and whatever `body` throws. The registry
    ///   reloads only when `body` returns.
    func write<Success>(name: String, layer: SkillWriteLayer, _ body: (Target) throws -> Success) throws -> Success {
        try Self.checkName(name)
        let layerIndex = try layerIndex(of: layer)
        let target = Target(
            name: name, writeLayer: layer, layer: registry.layers[layerIndex], layerIndex: layerIndex)
        let result = try body(target)
        registry.reload()
        return result
    }

    /// Refuses a name that is not one folder name.
    ///
    /// - Parameter name: The name of a skill.
    /// - Throws: ``SkillRefusal/invalidName(_:)`` for a name that
    ///   ``isSinglePathComponent(_:)`` refuses.
    static func checkName(_ name: String) throws {
        guard isSinglePathComponent(name) else {
            throw SkillRefusal.invalidName(name)
        }
    }

    /// The position of the registry layer of `layer`: the highest layer of
    /// its source.
    ///
    /// - Parameter layer: The writable layer that the call named.
    /// - Returns: The position in `registry.layers`.
    /// - Throws: ``SkillRefusal/missingLayer(_:available:)`` when the
    ///   registry has no layer of that source.
    func layerIndex(of layer: SkillWriteLayer) throws -> Int {
        guard let index = registry.layers.lastIndex(where: { $0.source == layer.source }) else {
            let available = SkillWriteLayer.allCases.filter { candidate in
                registry.layers.contains { $0.source == candidate.source }
            }
            throw SkillRefusal.missingLayer(layer, available: available)
        }
        return index
    }

    /// The file name of the skill file of a skill folder.
    private static let skillFileName = SkillDiscovery.skillFileName

    /// The separator of the components of a path.
    private static let pathSeparator: Character = "/"

    /// The names that are a path component but name no child folder: the
    /// folder itself and the folder above it.
    private static let relativeFolderNames: Set<String> = [".", ".."]

    /// Whether `name` is one path component that names a child folder: not
    /// empty, with no `/`, and not `.` or `..`.
    ///
    /// - Parameter name: The name of a skill.
    /// - Returns: `true` for a name that is safe to join onto a layer root.
    static func isSinglePathComponent(_ name: String) -> Bool {
        !name.isEmpty && !name.contains(pathSeparator) && !relativeFolderNames.contains(name)
    }

    /// Makes `folder` and then writes `text` to `fileURL` in it. When the
    /// write fails, removes `folder` again, thus a failed `add` leaves no
    /// empty folder.
    ///
    /// - Parameters:
    ///   - folder: The new skill folder.
    ///   - text: The text of the file.
    ///   - fileURL: The file in `folder`.
    /// - Throws: Whatever the file system throws when it makes the folder or
    ///   writes the file.
    private static func makeFolder(_ folder: URL, thenWrite text: String, to fileURL: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    // MARK: - Validation of a skill file

    /// The severities of a diagnostic that refuse a write of a skill file. A
    /// warning or a skip changes how the skill loads; an advisory does not.
    private static let refusingSeverities: Set<SkillDiagnostic.Severity> = [.warning, .skip]

    /// Refuses a skill file that must not be written.
    ///
    /// The check is the check of a load: the frontmatter split of Extras,
    /// the decode of `FrontmatterDecoder`, the `enabled` rule of Extras, and
    /// `SkillValidator` with `target` as the winning layer, and the syntax of
    /// each template with the trust of the layer of `target`.
    ///
    /// - Parameters:
    ///   - text: The full text of the skill file.
    ///   - fileURL: The skill file that the write would change.
    ///   - target: The target of the write.
    /// - Throws: ``SkillRefusal/invalidFile(name:problems:)`` with each
    ///   problem of the file.
    private func checkSkillFile(_ text: String, at fileURL: URL, of target: Target) throws {
        let split = FrontmatterDocument.split(text: text)
        let outcome = FrontmatterDecoder.Outcome(
            metadata: split.frontmatter.map { FrontmatterDecoder.decode(frontmatter: $0) }, body: split.body)
        let discovered = DiscoveredSkill(
            id: target.name, skillDirectory: target.folder, skillFileURL: fileURL, rootIndex: target.layerIndex,
            root: target.layer.root)
        let validation = SkillValidator.validate(discovered: discovered, outcome: outcome)
        let validatorProblems = validation.diagnostics
            .filter { Self.refusingSeverities.contains($0.severity) }.map(\.message)
        let templateProblems = validation.skill.map {
            registry.templateProblems(of: $0, in: target.folder, layer: target.layer)
        }
        let problems = Self.enablementProblems(of: split.frontmatter) + validatorProblems + (templateProblems ?? [])
        guard problems.isEmpty else {
            throw SkillRefusal.invalidFile(name: target.name, problems: problems)
        }
    }

    /// The problem of the `enabled` key of `frontmatter`, when its value is
    /// not a bool. Such a skill does not load.
    ///
    /// - Parameter frontmatter: The text of the frontmatter block, or `nil`
    ///   when the file has no frontmatter block.
    /// - Returns: The text of the problem, or no text.
    private static func enablementProblems(of frontmatter: String?) -> [String] {
        guard let frontmatter, case .invalid(let message) = FrontmatterEnablement(frontmatter: frontmatter) else {
            return []
        }
        return [message]
    }

    // MARK: - Refusals

    /// A write that needs a skill folder that the layer already holds.
    enum FolderOperation: Sendable, Equatable {
        /// `edit`, which writes a file of the folder.
        case edit
        /// `trash`, which moves the folder to the Trash of the layer.
        case trash
    }

    /// The refusal of an `edit` or a `trash` of a folder that the layer of
    /// `target` does not hold.
    ///
    /// - Parameters:
    ///   - target: The target of the write.
    ///   - operation: The write that needs the folder.
    /// - Returns: The refusal of ``folderRefusal(name:layer:for:)``.
    func folderRefusal(_ target: Target, for operation: FolderOperation) -> SkillRefusal {
        folderRefusal(name: target.name, layer: target.writeLayer, for: operation)
    }

    /// The refusal of an `edit` or a `trash` of the skill `name` in a layer
    /// that does not hold its folder. The tool and the endpoint give this one
    /// refusal.
    ///
    /// When only read-only layers hold the folder, it is
    /// ``SkillRefusal/readOnly(name:holders:operation:)`` (`SKILL_READ_ONLY`):
    /// an edit can override the skill with an add in a writable layer, and a
    /// trash cannot, because only a writable layer has a Trash. Else it is
    /// ``SkillRefusal/notInLayer(name:layer:holders:writableHolder:operation:)``
    /// (`NOT_FOUND`), with the writable layer that holds the folder.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - layer: The writable layer that the call named.
    ///   - operation: The write that needs the folder.
    /// - Returns: The refusal.
    func folderRefusal(name: String, layer: SkillWriteLayer, for operation: FolderOperation) -> SkillRefusal {
        let holders = DotfolderStack(layers: registry.layers).layerDirectories(name).map(\.source)
        let holderNames = Self.uniqueNames(of: holders)
        let writableHolder = holders.compactMap(SkillWriteLayer.init(source:)).last
        guard writableHolder != nil || holders.isEmpty else {
            return .readOnly(name: name, holders: holderNames, operation: operation)
        }
        return .notInLayer(
            name: name, layer: layer, holders: holderNames, writableHolder: writableHolder, operation: operation)
    }

    /// The name of each source in `sources`, each name one time, in the
    /// order of `sources`.
    ///
    /// - Parameter sources: The sources of some layers.
    /// - Returns: The names.
    private static func uniqueNames(of sources: [DotfolderStack.Source]) -> [String] {
        var seen: Set<String> = []
        return sources.map(layerName(of:)).filter { seen.insert($0).inserted }
    }

    /// The name of a layer of `source` in a refusal and in the
    /// answer of `show skill`.
    ///
    /// - Parameter source: The source of a layer.
    /// - Returns: The name.
    static func layerName(of source: DotfolderStack.Source) -> String {
        switch source {
        case .defaults: "defaults"
        case .user: SkillWriteLayer.user.rawValue
        case .project: SkillWriteLayer.project.rawValue
        case .marketplace: "marketplace"
        }
    }

    /// `names`, each in backquotes, joined with `or`.
    ///
    /// - Parameter names: The names to join.
    /// - Returns: The joined text, for example `` `user` or `project` ``.
    static func quotedList(_ names: [String]) -> String {
        names.map { "`\($0)`" }.joined(separator: " or ")
    }
}
