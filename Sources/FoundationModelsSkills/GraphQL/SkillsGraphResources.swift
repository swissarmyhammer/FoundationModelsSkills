import Foundation
import FoundationModelsExtras

// MARK: - Objects

/// The `SkillResource` object: one file of the combined view of a skill.
struct SkillsGraphResource: Sendable {
    /// The path of the file, relative to the skill directory.
    let path: String

    /// The kind of the file: `script`, `reference`, `asset` or `other`.
    let kind: String

    /// The size of the file in bytes.
    let bytes: Int

    /// `true` when the execute bit of the file is set.
    let executable: Bool

    /// Makes the object of one row of `list resource`.
    ///
    /// - Parameter row: The row.
    init(_ row: ResourceRow) {
        path = row.path
        kind = row.kind
        bytes = row.bytes
        executable = row.executable
    }
}

/// The `SkillResourcePage` object: one page of the files of a skill.
struct SkillsGraphResourcePage: Sendable {
    /// The files of the page, sorted by path.
    let items: [SkillsGraphResource]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The count of the files of each page together. The shared page form
    /// of Extras has a nullable `total`; this list always counts its files.
    let total: Int?
}

/// The `SkillResourceContent` object: the result of `read resource`.
struct SkillsGraphResourceContent: Sendable {
    /// The id of the skill.
    let id: String

    /// The path of the file, relative to the skill directory.
    let path: String

    /// The lines from `start` to `end`, or one sentence for a binary file.
    let content: String

    /// The first line of `content`, from 1. `0` for a binary file.
    let start: Int

    /// The last line of `content`. `0` for a binary file.
    let end: Int

    /// The count of the lines of the file. `0` for a binary file.
    let totalLines: Int

    /// `true` when the file is not UTF-8 text.
    let binary: Bool

    /// The absolute path of the winning copy of a binary file, or `nil`.
    let absolutePath: String?

    /// The size in bytes of a binary file, or `nil`.
    let byteSize: Int?

    /// Makes the object of one result of `read resource`.
    ///
    /// - Parameter result: The result.
    init(_ result: ReadResourceResult) {
        id = result.id
        path = result.path
        content = result.content
        start = result.start
        end = result.end
        totalLines = result.totalLines
        binary = result.binary
        absolutePath = result.absolutePath
        byteSize = result.byteSize
    }
}

// MARK: - Arguments

/// The arguments of `Query.listResources`.
struct SkillsGraphListResourcesArguments: Codable, Sendable {
    /// The id of the skill.
    let id: ToolkitID

    /// The most files of the page, or `nil` for `ListPaging.defaultSize`.
    let first: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page.
    let after: String?
}

/// The arguments of `Query.readResource`.
struct SkillsGraphReadResourceArguments: Codable, Sendable {
    /// The id of the skill.
    let id: ToolkitID

    /// The path of the file, relative to the skill directory, or an absolute
    /// path in a layer directory of the skill.
    let path: String

    /// The first line to read, from 1, or `nil` for the first line.
    let start: Int?

    /// The last line to read, or `nil` for the last line.
    let end: Int?
}

// MARK: - Resolvers

extension SkillsGraphResolver {
    /// The kind of the id in the `NOT_FOUND` error of a file.
    private static let fileNotFoundKind = "file of the skill"

    /// Resolves `Query.listResources`: one page of the files of a skill, with
    /// the rows of `list resource`.
    ///
    /// The endpoint gives the files of each skill that `skill(id:)` gives,
    /// also a skill that is off. The page has no cut: the text budget is a
    /// limit of a model, not of a client.
    ///
    /// - Parameter arguments: The id and the page.
    /// - Returns: The page.
    /// - Throws: `NOT_FOUND` for an id that no skill has, and `PageError` for
    ///   a wrong `first` or `after`.
    func listResources(
        context _: SkillsGraphContext, arguments: SkillsGraphListResourcesArguments
    ) throws -> SkillsGraphResourcePage {
        let request = try PageRequest(size: arguments.first, cursor: arguments.after)
        let overlay = try overlay(id: arguments.id.text)
        let rows = ListResource.listedRows(in: overlay)
        let page = try ListResource.page(of: rows, id: arguments.id.text, request: request)
        return SkillsGraphResourcePage(
            items: page.items.map(SkillsGraphResource.init), nextCursor: page.nextCursor, total: rows.count)
    }

    /// Resolves `Query.readResource`: the lines of one file of a skill, with
    /// the read of `read resource`.
    ///
    /// - Parameter arguments: The id, the path and the lines.
    /// - Returns: The content.
    /// - Throws: `NOT_FOUND` for an id that no skill has, or for a path that
    ///   no layer of the skill holds; `INVALID_SKILL` for a path outside the
    ///   skill directory, a wrong line window, or a file that cannot be read.
    func readResource(
        context _: SkillsGraphContext, arguments: SkillsGraphReadResourceArguments
    ) throws -> SkillsGraphResourceContent {
        let id = arguments.id.text
        let overlay = try overlay(id: id)
        guard let relativePath = overlay.relativePath(for: arguments.path) else {
            throw SkillsGraphError.invalidSkill(message: ResourcePathRules.deniedMessage(path: arguments.path))
        }
        let read = ReadResource(id: id, path: arguments.path, start: arguments.start, end: arguments.end)
        switch read.read(relativePath, in: overlay) {
        case .success(let result):
            return SkillsGraphResourceContent(result)
        case .corrective(let message):
            // A path in the skill that no layer holds is not found; a path
            // outside the skill, or a file that cannot be read, is wrong.
            guard overlay.resolve(relativePath) != nil || !overlay.confines(relativePath) else {
                throw GraphQLToolkitError.notFound(kind: Self.fileNotFoundKind, id: relativePath)
            }
            throw SkillsGraphError.invalidSkill(message: message)
        }
    }

    /// Gives the combined view of the layer directories of a skill.
    ///
    /// - Parameter id: The id of the skill.
    /// - Returns: The view.
    /// - Throws: `NOT_FOUND` when no skill that loads has the id.
    private func overlay(id: String) throws -> SkillOverlay {
        guard skill(id: id) != nil else {
            throw GraphQLToolkitError.notFound(kind: "skill", id: id)
        }
        return SkillOverlay(directories: registry.contributingDirectories(id: id, includingOff: true).map(\.directory))
    }
}
