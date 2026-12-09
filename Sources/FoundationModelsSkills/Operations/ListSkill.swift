import Foundation
import FoundationModelsExtras
import FoundationModels
import FoundationModelsMetadataRegistry
import Operations

/// Lists the calling context's visible skill catalog, optionally filtered.
///
/// The answer is plain text: one `- <id>: <description>` line for each skill
/// of the page, in id order, and then the same load instruction as `search
/// skills` (`SkillCatalogText`). A page has ``ListPaging/defaultSize`` skills with no
/// `limit`, and the last line gives the cursor when more skills exist. With a `filter`, the list has only the skills that pass
/// it (`SkillFilter`), in the same order, and a filter that matches nothing
/// gives the line "No skill matches this filter.". Which entries count as visible is
/// `context.visibilityPredicate`'s call, not this operation's -- model
/// dispatch and `SkillsCLI` supply different predicates over the same
/// registry.
public struct ListSkill: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: the plain text of the matching skills,
    /// always a success. It encodes as one JSON string, and
    /// `SkillsCatalogTool` gives the model that string as plain text.
    public typealias Output = String

    /// The query that each skill must pass; `nil` or a blank text gives the
    /// whole catalog.
    public var filter: String?

    /// The most skills of the page, or `nil` for ``ListPaging/defaultSize``.
    public var limit: Int?

    /// The cursor that the page before gave, or `nil` for the first page.
    public var cursor: String?

    /// Creates a `ListSkill` operation by directly assigning its parameters,
    /// bypassing `GeneratedContent` decoding.
    ///
    /// - Parameter filter: The query that each skill must pass, or `nil` for
    ///   the whole catalog.
    public init(filter: String? = nil) {
        self.init(filter: filter, limit: nil, cursor: nil)
    }

    /// Creates a `ListSkill` operation for one page.
    ///
    /// - Parameters:
    ///   - filter: The query that each skill must pass, or `nil` for the
    ///     whole catalog.
    ///   - limit: The most skills of the page, or `nil` for
    ///     ``ListPaging/defaultSize``.
    ///   - cursor: The cursor that the page before gave, or `nil`.
    public init(filter: String?, limit: Int?, cursor: String?) {
        self.filter = filter
        self.limit = limit
        self.cursor = cursor
    }

    /// The action this operation performs: `"list"`.
    public static let verb = "list"

    /// The resource this operation acts on: `"skills"`, the plural of the
    /// catalog contract (D251). The tool accepts the singular too.
    public static let noun = SkillsTool.toolName

    /// Where a caller reaches this operation: in the GraphQL group `skills`
    /// only. A model does not see it in the tool.
    public static let exposure: Exposure = .graphQL

    /// This operation states its exposure.
    public static let statesExposure = true

    /// A human- and model-facing summary of what this operation does.
    ///
    /// It says what the model gets: each skill with its description. The
    /// `filter` parameter describes the filter.
    public static let operationDescription = "List each skill with its description."

    /// A call changes nothing that the user, another session or a later call
    /// can see.
    public static let isReadOnly = true

    /// This operation's parameters, as the resolver and schema fusion need
    /// them: `filter`, `limit` and `cursor`, all optional.
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(
            name: filterKey, type: .string, required: false,
            description: SearchQuery.syntaxSummary),
        ParamMeta(name: limitKey, type: .integer, required: false, description: SharedParameterText.limit),
        ParamMeta(name: cursorKey, type: .string, required: false, description: SharedParameterText.cursor),
    ]

    /// The `GeneratedContent` property name for `filter`.
    ///
    /// The single source of truth shared by `parameterMetadata`, the
    /// decoding `init`, and `generatedContent`, so the three can never drift
    /// out of sync.
    private static let filterKey = "filter"

    /// The `GeneratedContent` property name for `limit`.
    private static let limitKey = "limit"

    /// The `GeneratedContent` property name for `cursor`.
    private static let cursorKey = "cursor"

    /// Decodes a `ListSkill` from a resolved `GeneratedContent` payload.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   mistyped `filter`.
    public init(_ content: GeneratedContent) throws {
        filter = try content.value(String?.self, forProperty: Self.filterKey)
        limit = try content.value(Int?.self, forProperty: Self.limitKey)
        cursor = try content.value(String?.self, forProperty: Self.cursorKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`, e.g. for
    /// the CLI driver's round trip back to the model-facing payload shape.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(
            required: [], optional: [(Self.filterKey, filter), (Self.limitKey, limit), (Self.cursorKey, cursor)])
    }

    /// Lists one page of `context`'s visible catalog, or of the skills that
    /// pass `filter`.
    ///
    /// - Parameter context: The shared context supplying the registry
    ///   and which entries `context.visibilityPredicate` accepts.
    /// - Returns: The plain text of the page, with the load instruction, or
    ///   one line when there is no skill, or the corrective text of a wrong
    ///   filter, `limit` or `cursor`. The filter `is:trashed` lists the Trash
    ///   (`SkillTrashListing`).
    /// - Throws: The error of the token counter of the host, or a
    ///   `TrashError` of the file system.
    public func execute(in context: SkillsToolContext) async throws -> String {
        do {
            let items = try SkillTrashListing.items(live: context.visibleSkills, registry: context.registry)
            guard !items.isEmpty else { return SkillCatalogText.emptyCatalogMessage }
            return try await answer(over: items, live: context.visibleSkills)
        } catch let error as SearchQueryError {
            return error.toolAnswer
        } catch let error as PageError {
            return error.toolAnswer
        }
    }

    /// Gives the text of the page.
    ///
    /// The list is the one list with a filter of the registry
    /// (`SearchQuery.listPage`): it parses the filter, tests each item with the
    /// Trash default, makes the filter a part of the list, and pages. Thus a
    /// trashed copy is in the list only when the filter names `trashed`. A
    /// page with a trashed copy has the lines of `SkillTrashListing`; another
    /// page has the lines and the load instruction of `search skills`.
    ///
    /// - Parameters:
    ///   - items: The live skills that the caller can see and each trashed
    ///     copy, in the order of the list.
    ///   - live: The live skills that the caller can see, in id order.
    /// - Returns: The text.
    /// - Throws: `SearchQueryError`, `PageError`, or the error of the token
    ///   counter.
    private func answer(over items: [SkillTrashListing.Item], live: [SkillMetadata]) async throws -> String {
        let request = try PageRequest(size: limit, cursor: cursor)
        let hasFilter = filter.map { !$0.isBlank } ?? false
        let page = try SearchQuery.listPage(
            of: items, filter: filter, order: nil, request: request, list: SkillPageList.skillsName)
        if hasFilter, page.items.isEmpty, cursor == nil, let filter {
            let query = try SearchQuery(parsing: filter, timeZone: .current)
            return SkillCatalogText.noMatch(
                message: Self.noMatchMessage, unknownKeys: query.unknownKeys(in: items.map(\.metadata)))
        }
        if page.items.contains(where: { $0.trashed != nil }) {
            return try await SkillTrashListing(filter: filter).text(of: page)
        }
        // A page with no trashed copy is a page of the live skills: the same
        // list, with the same ids, thus the same cursors.
        let livePage = try SearchQuery.listPage(
            of: live, filter: filter, order: nil, request: request, list: SkillPageList.skillsName)
        let emptyMessage =
            cursor == nil && !hasFilter ? SkillCatalogText.emptyCatalogMessage : Self.noMoreMessage
        return try await SkillCatalogText.listPage(livePage, emptyMessage: emptyMessage, nextLine: nextPageInstruction)
    }

    /// Gives the sentence that tells the model how to get the next page.
    ///
    /// - Parameter cursor: The cursor of the next page.
    /// - Returns: The sentence.
    private func nextPageInstruction(cursor: String) -> String {
        Self.nextPageLine(cursor: cursor, filter: filter)
    }

    /// The next-page line of a list of the skills, live or in the Trash: the
    /// one form for `list skills` and for the list of the Trash.
    ///
    /// - Parameters:
    ///   - cursor: The cursor of the next page.
    ///   - filter: The filter of the list, or `nil`.
    /// - Returns: The line.
    static func nextPageLine(cursor: String, filter: String?) -> String {
        SkillCatalogText.morePagesLine(
            moreSkillsSentence, op: modelOp, sameAs: filter.map { _ in "filter" }, cursor: cursor)
    }

    /// The answer of a cursor after the last skill.
    private static let noMoreMessage = SkillCatalogText.noMoreSkillsMessage

    /// The sentence before the next-page sentence of a list.
    private static let moreSkillsSentence = "More skills exist."

    /// The answer of a filter that matches no visible skill.
    private static let noMatchMessage = "No skill matches this filter."
}
