import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// The outcome of a `list resource` operation: either the resource listing
/// or a corrective message.
///
/// `ListResource.execute(in:)` fails correctively on an unknown, stale, or
/// model-hidden `id`, and on a wrong `limit` or `cursor`.
public typealias ListResourceOutput = CorrectiveOutcome<ListResourceResult>

/// Lists every file of the combined view of a skill except `SKILL.md`.
///
/// A passive, ungated read: every file of the layer directories of the skill,
/// sorted by path, with the count in `total`. A page has ``ListPaging/defaultSize``
/// rows with no `limit`, and `nextCursor` when more rows exist.
/// Hidden files (any path component starting with `.`) are silently
/// skipped, and the combined view itself leaves out a file that resolves
/// outside its own layer directory -- `ReadResource`'s `path` parameter is
/// where an escaping symlink draws a corrective, since only there does a
/// caller name one explicitly.
public struct ListResource: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: the resource listing, or a corrective
    /// message.
    public typealias Output = ListResourceOutput

    /// The skill id whose resources to list.
    public var id: String

    /// The most rows of the page, or `nil` for ``ListPaging/defaultSize``.
    public var limit: Int?

    /// The cursor that the page before gave, or `nil` for the first page.
    public var cursor: String?

    /// Creates a `ListResource` operation by directly assigning its
    /// parameter, bypassing `GeneratedContent` decoding.
    ///
    /// - Parameter id: The skill id whose resources to list.
    public init(id: String) {
        self.init(id: id, limit: nil, cursor: nil)
    }

    /// Creates a `ListResource` operation for one page.
    ///
    /// - Parameters:
    ///   - id: The skill id whose resources to list.
    ///   - limit: The most rows of the page, or `nil` for
    ///     ``ListPaging/defaultSize``.
    ///   - cursor: The cursor that the page before gave, or `nil`.
    public init(id: String, limit: Int?, cursor: String?) {
        self.id = id
        self.limit = limit
        self.cursor = cursor
    }

    /// The action this operation performs: `"list"`.
    public static let verb = "list"

    /// The resource this operation acts on: `"resource"`.
    public static let noun = resourceOperationNoun

    /// Where a caller reaches this operation: in the tool and in the GraphQL
    /// group `skills`.
    public static let exposure: Exposure = .both

    /// This operation states its exposure.
    public static let statesExposure = true

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "List a skill's bundled resource files (scripts, references, assets), excluding SKILL.md."

    /// A call changes nothing that the user, another session or a later call
    /// can see.
    public static let isReadOnly = true

    /// This operation's parameters, as the resolver and schema fusion need
    /// them: `id` (required).
    public static let parameterMetadata: [ParamMeta] = [
        SkillFileParameter.id(key: idKey),
        PageParameter.limitMeta,
        PageParameter.cursorMeta,
    ]

    /// The `GeneratedContent` property name for `id`.
    ///
    /// The single source of truth shared by `parameterMetadata`, the
    /// decoding `init`, and `generatedContent`, so the two can never drift
    /// out of sync.
    private static let idKey = "id"

    /// The `GeneratedContent` property name for `limit`.
    private static let limitKey = PageParameter.limit

    /// The `GeneratedContent` property name for `cursor`.
    private static let cursorKey = PageParameter.cursor

    /// Decodes a `ListResource` from a resolved `GeneratedContent` payload.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   missing or mistyped `id`.
    public init(_ content: GeneratedContent) throws {
        id = try content.value(String.self, forProperty: Self.idKey)
        limit = try content.value(Int?.self, forProperty: Self.limitKey)
        cursor = try content.value(String?.self, forProperty: Self.cursorKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`, e.g. for
    /// the CLI driver's round trip back to the model-facing payload shape.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(
            required: [(Self.idKey, id)], optional: [(Self.limitKey, limit), (Self.cursorKey, cursor)])
    }

    /// Gives one page of the files of a skill, in the list of the files of
    /// that skill. `list resource` and the query `listResources` both call
    /// it, thus the two give the same page and the same cursors.
    ///
    /// - Parameters:
    ///   - rows: Each file of the skill, sorted by path.
    ///   - id: The id of the skill, the part of its list.
    ///   - request: The size and the cursor.
    /// - Returns: The page.
    /// - Throws: `PageError` for a cursor that is not a cursor of this list.
    internal static func page(
        of rows: [ResourceRow], id: String, request: PageRequest
    ) throws(PageError) -> Page<ResourceRow> {
        try ListPaging.page(of: rows, id: \.path, order: nil, request: request, list: SkillPageList.resources(of: id))
    }

    /// The skill definition file every listing excludes.
    private static let skillFileName = "SKILL.md"

    /// The byte count a row carries for a file whose size the combined view
    /// could not read.
    private static let unknownByteCount = 0

    /// Lists `id`'s resource files, or returns a corrective message.
    ///
    /// The unit of override is the file, thus the rows come from the combined
    /// view of the layer directories of the skill: a file that
    /// only a lower layer holds is a row of its own, and a path that two
    /// layers hold is one row that carries the copy of the higher layer.
    ///
    /// - Parameter context: The shared context supplying the model-visible
    ///   registry.
    /// - Returns: `.success(_:)` carrying one page of the listing;
    ///   `.corrective(_:)` for an unknown, stale, or model-hidden id, or for a
    ///   wrong `limit` or `cursor`.
    /// - Throws: The error of the token counter of the host.
    public func execute(in context: SkillsToolContext) async throws -> ListResourceOutput {
        let request: PageRequest
        do {
            request = try PageRequest(size: limit, cursor: cursor)
        } catch {
            return .corrective(error.toolAnswer)
        }
        return try await ResourceIDLookup.withResolvedOverlay(id: id, context: context) { overlay in
            let rows = Self.listedRows(in: overlay)
            let page: Page<ResourceRow>
            do throws(PageError) {
                page = try Self.page(of: rows, id: id, request: request)
            } catch {
                return .corrective(error.toolAnswer)
            }
            return .success(try await Self.fitted(page, id: id, total: rows.count))
        }
    }

    /// Gives the result of the first rows of a page whose JSON fits in the
    /// text budget of the call, with `Page.fitted(in:render:readingItem:)`.
    /// The cursor then follows the last row that stays.
    ///
    /// - Parameters:
    ///   - page: The page.
    ///   - id: The id of the skill.
    ///   - total: The count of the rows.
    /// - Returns: The result.
    /// - Throws: An error of the JSON encoder, or of the token counter.
    private static func fitted(
        _ page: Page<ResourceRow>, id: String, total: Int
    ) async throws -> ListResourceResult {
        func result(_ rows: [ResourceRow]) -> ListResourceResult {
            ListResourceResult(
                id: id, resources: rows, total: total, nextCursor: page.cursor(afterShowing: rows.count))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let fitted = try await page.fitted(
            in: ToolContext.current?.modelTextBudget,
            render: { rows in (try? encoder.encode(result(rows))).map { String(decoding: $0, as: UTF8.self) } ?? "" },
            readingItem: { row in "Call \(ReadResource.modelOp) with the path `\(row.path)`." })
        return result(Array(page.items.prefix(fitted.itemCount)))
    }

    /// One row for each file of the combined view that a listing shows,
    /// sorted by path.
    ///
    /// The overlay gives each column that reads the disk -- the size of the
    /// file and its execute bit -- thus this operation opens no file, and each
    /// column speaks of the copy of the highest layer directory that holds the
    /// path.
    ///
    /// The answer of `use skill` lists the files of the skill from these same
    /// rows, thus the two lists cannot differ on which files they show or on
    /// the kind of a file.
    ///
    /// - Parameter overlay: The combined view of the layer directories of the
    ///   skill.
    /// - Returns: One row per listed file, sorted by path.
    internal static func listedRows(in overlay: SkillOverlay) -> [ResourceRow] {
        overlay.entries().keys
            .filter { Self.isListed($0) }
            .map { path in
                ResourceRow(
                    path: path, kind: Self.kind(forRelativePath: path),
                    bytes: overlay.size(of: path) ?? Self.unknownByteCount,
                    executable: overlay.isExecutable(path))
            }
            .sorted { $0.path < $1.path }
    }

    /// Whether a listing shows the file at `relativePath`.
    ///
    /// The `SKILL.md` of a skill is the definition of the skill and no
    /// resource of it, and a hidden file belongs to the tools of the author.
    ///
    /// - Parameter relativePath: The path of one file of the combined view.
    /// - Returns: Whether the listing shows the file.
    private static func isListed(_ relativePath: String) -> Bool {
        relativePath != Self.skillFileName && !ResourcePathRules.hasHiddenComponent(relativePath)
    }

    /// The kind of a file under `scripts/`.
    ///
    /// `SkillFilesText` gives the `run script` call only when a row of this
    /// kind is in the list, thus it reads this value too.
    internal static let scriptKind = "script"

    /// Maps a top-level resource folder name to its kind string.
    private static let kindsByTopLevelFolder = [
        "scripts": scriptKind,
        "references": "reference",
        "assets": "asset",
    ]

    /// The default kind for a path with no recognized top-level folder,
    /// including a file directly at the skill directory's root.
    private static let otherKind = "other"

    /// The resource kind implied by `relativePath`'s top-level folder.
    ///
    /// - Parameter relativePath: The file's path, relative to the skill
    ///   directory.
    /// - Returns: `"script"`/`"reference"`/`"asset"` for a path under
    ///   `scripts/`/`references/`/`assets/`; `"other"` for anything else.
    private static func kind(forRelativePath relativePath: String) -> String {
        let topLevelFolder = relativePath.split(separator: "/", maxSplits: 1).first.map(String.init)
        return topLevelFolder.flatMap { Self.kindsByTopLevelFolder[$0] } ?? Self.otherKind
    }
}
