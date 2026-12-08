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

    /// The absolute path that the write changed: the file that `add` or
    /// `edit` wrote, or the folder that `remove` deleted.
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

/// The outcome of one write of `SkillWriter`: what the write changed, or a
/// corrective message for the model when the write did not occur.
public typealias SkillWriteOutcome = CorrectiveOutcome<SkillWriteResult>

/// Adds, edits, updates and removes the files of a skill in the `.user` or `.project`
/// layer of a `SkillsRegistry`, and then reloads the registry.
///
/// The target root of a write is the root of the highest-precedence layer of
/// `registry.layers` whose source is the source of the `SkillWriteLayer`.
/// The host gives these roots through its `DotfolderStack`; this type never
/// computes a path of its own. A registry from `init(roots:)` labels each root
/// `.project` (`untrustedLayers(for:)`), thus such a registry has no `.user`
/// layer, and a write to `.user` gives a corrective.
///
/// The `.defaults` and `.marketplace` layers are read-only. A write never
/// changes them. To change a skill that only a read-only layer holds, the
/// model adds a skill of the same name in a writable layer, which overrides
/// it. The tags and the `enabled` value of such a skill are the exception:
/// they go to the facts file of the user layer (`SkillFactsFile`), thus a
/// person can tag, enable and disable a marketplace skill.
///
/// Each refusal is a corrective message, and the refused write changes no
/// file:
///
/// - a name that is not one path component;
/// - a layer that the registry does not have;
/// - `add` of a folder that the layer already holds;
/// - `edit`, `update` or `remove` of a folder that the layer does not hold;
/// - `edit` of a path that leaves the skill folder (the path rules of
///   `ReadResource`);
/// - a `SKILL.md` that `SkillValidator` gives a warning or a skip for;
/// - a `SKILL.md` with a template whose syntax is wrong.
///
/// A failure of the file system is not a refusal: it throws. After each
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
    /// - Returns: The file that the write made, or a corrective message.
    /// - Throws: Whatever the file system throws when it makes the folder or
    ///   writes the file. The writer then removes the folder that it made.
    public func add(
        name: String, skillMarkdown: String, layer: SkillWriteLayer = .default
    ) throws -> SkillWriteOutcome {
        try write(name: name, layer: layer) { target in
            guard !target.holdsFolder else {
                return .corrective(Self.existingFolderMessage(target))
            }
            let fileURL = target.folder.appendingPathComponent(Self.skillFileName)
            if let message = invalidSkillFileMessage(skillMarkdown, at: fileURL, of: target) {
                return .corrective(message)
            }
            try Self.makeFolder(target.folder, thenWrite: skillMarkdown, to: fileURL)
            return .success(target.result(path: fileURL))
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
    /// - Returns: The file that the write changed, or a corrective message.
    /// - Throws: Whatever the file system throws when it makes a folder or
    ///   writes the file.
    public func edit(
        name: String, path: String, content: String, layer: SkillWriteLayer = .default
    ) throws -> SkillWriteOutcome {
        try write(name: name, layer: layer) { target in
            guard target.holdsFolder else {
                return .corrective(missingFolderMessage(target, for: .edit))
            }
            let fileURL = target.folder.appendingPathComponent(path)
            guard ResourcePathRules.isWellFormedRelativePath(path),
                let relativePath = PathConfinement.relativePath(of: fileURL, in: target.folder)
            else {
                return .corrective(ResourcePathRules.deniedMessage(path: path))
            }
            if relativePath == Self.skillFileName,
                let message = invalidSkillFileMessage(content, at: fileURL, of: target)
            {
                return .corrective(message)
            }
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            return .success(target.result(path: fileURL))
        }
    }

    /// Deletes the folder `<root>/<name>/` in `layer`, with all its files.
    ///
    /// A copy of the skill in another layer stays.
    ///
    /// - Parameters:
    ///   - name: The name of the skill.
    ///   - layer: The layer to write. The default is ``SkillWriteLayer/default``.
    /// - Returns: The folder that the write deleted, or a corrective message.
    /// - Throws: Whatever the file system throws when it deletes the folder.
    public func remove(name: String, layer: SkillWriteLayer = .default) throws -> SkillWriteOutcome {
        try write(name: name, layer: layer) { target in
            guard target.holdsFolder else {
                return .corrective(missingFolderMessage(target, for: .remove))
            }
            try FileManager.default.removeItem(at: target.folder)
            return .success(target.result(path: target.folder))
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
    /// - Returns: The file that the write changed, or a corrective message.
    /// - Throws: Whatever the YAML emitter or the file system throws.
    public func update(
        name: String, description: String?, body: String?, layer: SkillWriteLayer = .default
    ) throws -> SkillWriteOutcome {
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
    /// - Returns: The file that the write changed, or a corrective message.
    /// - Throws: Whatever the YAML emitter or the file system throws.
    public func update(
        name: String, description: String?, body: String?, enabled: Bool?, layer: SkillWriteLayer = .default
    ) throws -> SkillWriteOutcome {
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
    /// by lines throws ``UneditableSkillFile`` (`UNEDITABLE_FILE`);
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
    /// - Returns: The file that the write changed, or a corrective message.
    /// - Throws: ``UneditableSkillFile`` (`UNEDITABLE_FILE`) for a frontmatter
    ///   that cannot be edited by lines, whatever the YAML emitter or the file
    ///   system throws, and `TagWriteError` (`FILE_FAILED`) or `TagEditError`
    ///   (`INVALID_TAGS`) of the shared call; the tool and the endpoint map
    ///   each one to its code.
    func update(
        name: String, description: String?, body: String?, enabled: Bool?, tagEdit: SkillTagEdit?,
        layer: SkillWriteLayer
    ) throws -> SkillWriteOutcome {
        try write(name: name, layer: layer) { target in
            let relativePath = "\(name)/\(Self.skillFileName)"
            guard target.holdsFolder, let current = DotfolderStack(layers: [target.layer]).content(relativePath) else {
                return .corrective(missingFolderMessage(target, for: .edit))
            }
            let changesContent = description != nil || body != nil
            let fileURL = target.folder.appendingPathComponent(Self.skillFileName)
            let check = { (text: String) throws -> Void in
                if changesContent, let message = invalidSkillFileMessage(text, at: fileURL, of: target) {
                    throw InvalidSkillFile(message: message)
                }
            }
            do {
                if let tagEdit, let tag = SkillFileText.nestedOnlyTag(in: tagEdit.remove, of: current) {
                    return .corrective(Self.nestedTagMessage(tag, file: fileURL))
                }
                // A write with no tag change gives an empty `TagEdit`: each
                // write of a writable skill is the one shared call (rule w).
                let edit = try tagEdit?.edit ?? CatalogTags.edit(add: [], remove: [])
                try CatalogTags.write(
                    id: name, itemFile: fileURL,
                    changes: SkillFileText.fieldChanges(description: description, enabled: enabled),
                    body: body.map(SkillFileText.bodyText), tags: edit,
                    facts: SkillFactsFile.facts(in: registry.layers), check: check)
                return .success(target.result(path: fileURL))
            } catch let error as InvalidSkillFile {
                return .corrective(error.message)
            } catch let error as FrontmatterEditError {
                throw UneditableSkillFile(
                    code: error.code, message: Self.lineEditMessage(error, name: name, changesContent: changesContent))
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

    /// A frontmatter that the line edit cannot change: the `FrontmatterEditError`
    /// of Extras, with its code `UNEDITABLE_FILE`, and a message that names
    /// the skill and says what to do.
    ///
    /// Nothing failed to write, thus the code is not `FILE_FAILED`, and the
    /// content of the skill is not wrong, thus the code is not
    /// `INVALID_SKILL`. The tool gives it as a corrective that starts with the
    /// code, and the endpoint gives the code.
    struct UneditableSkillFile: CodedError {
        /// The code of the `FrontmatterEditError`: `UNEDITABLE_FILE`.
        let code: String

        /// What is wrong, and what the person can do.
        let message: String
    }

    /// The coded error of a write that the tool and the endpoint give with its
    /// own code: a frontmatter that the line edit cannot change
    /// (``UneditableSkillFile`` and `FrontmatterEditError`, `UNEDITABLE_FILE`),
    /// a refused tag change (`TagEditError`, `INVALID_TAGS`) and a failed write
    /// (`TagWriteError`, `FILE_FAILED`). This is the one list of these errors:
    /// the tool makes a corrective of each one, and the endpoint an error with
    /// its code.
    ///
    /// - Parameter error: An error that a write threw.
    /// - Returns: The coded error, or `nil` for each other error, which is a
    ///   failure of the file system.
    static func codedWriteError(_ error: any Error) -> (any CodedError)? {
        switch error {
        case let error as UneditableSkillFile: return error
        case let error as FrontmatterEditError: return error
        case let error as TagEditError: return error
        case let error as TagWriteError: return error
        default: return nil
        }
    }

    /// The refusal of `invalidSkillFileMessage(_:at:of:)`, thrown by the
    /// `check` of a write so that the write stops before it changes a file.
    private struct InvalidSkillFile: Error {
        /// The corrective message.
        let message: String
    }

    /// The corrective of an `untag` of a tag that only `metadata.tags` of a
    /// writable `SKILL.md` has (rule d2 of the tags design). No file changes.
    ///
    /// - Parameters:
    ///   - tag: The tag, as the call writes it.
    ///   - file: The `SKILL.md`.
    /// - Returns: The message, with the text of the shared surface.
    private static func nestedTagMessage(_ tag: String, file: URL) -> String {
        "The tag `\(tag)` is only in `metadata.tags`, and that nested key cannot be edited by lines. "
            + "Move the tags of \(file.path) to the top-level key tags."
    }

    /// The message of ``UneditableSkillFile`` for an edit of a key that the
    /// line edit refused. The file does not change.
    ///
    /// An edit of the description or the body comes from `edit skill`, which
    /// takes `content`. A change of `enabled` alone comes from `enable skill`
    /// or `disable skill`, and a change of the tags alone comes from `tag
    /// skill` or `untag skill`. These take no `content`, thus their advice
    /// names `edit skill`.
    ///
    /// - Parameters:
    ///   - error: Why the line edit refused.
    ///   - name: The name of the skill.
    ///   - changesContent: `true` when the edit changes the description or
    ///     the body.
    /// - Returns: The message: what is wrong, and what the person can do.
    private static func lineEditMessage(_ error: FrontmatterEditError, name: String, changesContent: Bool) -> String {
        let reason = error.message
        let advice =
            changesContent
            ? "Give the full text of the file with `content`, or change the file by hand."
            : "Change the file by hand, or give its full text with `\(EditSkill.opString)` and `content`."
        return "The `\(skillFileName)` of `\(name)` did not change. \(reason) \(advice)"
    }

    // MARK: - The target of a write

    /// The skill folder of one write, in the layer that the write changes.
    private struct Target {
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
    /// - Returns: The outcome of `body`, or a corrective message for a bad
    ///   name or for a layer that the registry does not have.
    /// - Throws: Whatever `body` throws.
    private func write(
        name: String, layer: SkillWriteLayer, _ body: (Target) throws -> SkillWriteOutcome
    ) throws -> SkillWriteOutcome {
        guard Self.isSinglePathComponent(name) else {
            return .corrective(Self.badNameMessage(name))
        }
        guard let layerIndex = registry.layers.lastIndex(where: { $0.source == layer.source }) else {
            return .corrective(missingLayerMessage(layer))
        }
        let target = Target(
            name: name, writeLayer: layer, layer: registry.layers[layerIndex], layerIndex: layerIndex)
        let outcome = try body(target)
        if case .success = outcome {
            registry.reload()
        }
        return outcome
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

    /// The corrective message for a skill file that must not be written, or
    /// `nil` for a skill file that is valid.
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
    /// - Returns: The corrective message, or `nil`.
    private func invalidSkillFileMessage(_ text: String, at fileURL: URL, of target: Target) -> String? {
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
        guard !problems.isEmpty else { return nil }
        return "The `\(Self.skillFileName)` of `\(target.name)` was not written: \(problems.joined(separator: "; ")). "
            + "Correct the file and write it again."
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

    // MARK: - Corrective messages

    /// A write that needs a skill folder that the layer already holds.
    private enum FolderOperation {
        /// `edit`, which writes a file of the folder.
        case edit
        /// `remove`, which deletes the folder.
        case remove
    }

    /// The corrective message for a name that is not one path component.
    ///
    /// - Parameter name: The refused name.
    /// - Returns: The corrective message.
    private static func badNameMessage(_ name: String) -> String {
        "The skill name `\(name)` is not valid. Give one folder name: not empty, with no `/`, and not `.` or `..`."
    }

    /// The corrective message for a layer that the registry does not have.
    ///
    /// - Parameter layer: The layer that the model named.
    /// - Returns: The corrective message, which names the writable layers
    ///   that the registry has.
    private func missingLayerMessage(_ layer: SkillWriteLayer) -> String {
        let available = SkillWriteLayer.allCases.filter { candidate in
            registry.layers.contains { $0.source == candidate.source }
        }
        let advice =
            available.isEmpty
            ? "This registry has no writable layer."
            : "Use the layer \(Self.quotedList(available.map(\.rawValue)))."
        return "This registry has no \(layer.rawValue) layer. \(advice)"
    }

    /// The corrective message for `add` of a folder that the layer already
    /// holds.
    ///
    /// - Parameter target: The target of the write.
    /// - Returns: The corrective message.
    private static func existingFolderMessage(_ target: Target) -> String {
        "The skill `\(target.name)` is already in the \(target.writeLayer.rawValue) layer. "
            + "Use `edit` to change it, or `remove` and then `add`."
    }

    /// The corrective message for `edit` or `remove` of a folder that the
    /// layer does not hold.
    ///
    /// The message names the layers that hold the folder. When only
    /// read-only layers hold it, an `edit` message tells the model to use
    /// `add` with the same name in a writable layer to override it.
    ///
    /// - Parameters:
    ///   - target: The target of the write.
    ///   - operation: The write that needs the folder.
    /// - Returns: The corrective message.
    private func missingFolderMessage(_ target: Target, for operation: FolderOperation) -> String {
        let holders = DotfolderStack(layers: registry.layers).layerDirectories(target.name).map(\.source)
        let start = "The skill `\(target.name)` is not in the \(target.writeLayer.rawValue) layer."
        guard !holders.isEmpty else {
            return start + (operation == .edit ? " Use `add` to make it." : "")
        }
        let holderNames = Self.quotedList(Self.uniqueNames(of: holders))
        let writableHolders = holders.compactMap(SkillWriteLayer.init(source:))
        if let writable = writableHolders.last {
            return start + " It is in the layer \(holderNames). Give the layer `\(writable.rawValue)`."
        }
        let readOnly = start + " It is only in the read-only layer \(holderNames)."
        return operation == .edit
            ? readOnly + " To override it, use `add` with the name `\(target.name)` and the layer "
                + "\(Self.quotedList(SkillWriteLayer.allCases.map(\.rawValue)))."
            : readOnly + " A read-only skill cannot be removed."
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

    /// The name of a layer of `source` in a corrective message and in the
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
    private static func quotedList(_ names: [String]) -> String {
        names.map { "`\($0)`" }.joined(separator: " or ")
    }
}
