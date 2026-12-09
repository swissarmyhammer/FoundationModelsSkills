import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Operations

/// The outcome of a `search skills` operation: either the plain text of the
/// matches or a corrective message.
///
/// The operation fails correctively for a text that is not a query, for a
/// cursor of another query, and for a catalog with no skill that the caller
/// can see. A query that matches nothing succeeds.
///
/// Both cases encode as one JSON string, and `SkillsCatalogTool` gives the
/// model that string as plain text.
public typealias SearchSkillOutput = CorrectiveOutcome<String>

/// Searches the skills that the caller can see, the best match first.
///
/// The operation gives the text of the query to the search of the metadata
/// registry, which the `skills` endpoint uses too, and does nothing more with
/// the text.
///
/// The answer is plain text: the query line, one `- <id>: <description>`
/// line for each match, and the load instruction, which names the exact `use
/// skill` call (`SkillCatalogText`). When more skills match, the last line
/// gives the cursor of the next page. The answer holds no body: `use skill`
/// is the one way to get a skill.
public struct SearchSkill: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: the plain text of the matches, or a
    /// corrective message.
    public typealias Output = SearchSkillOutput

    /// The text of the query.
    public var query: String

    /// The text of a query that each match must pass, or `nil` for none.
    public var filter: String?

    /// The most matches to give, or `nil` for ``ListPaging/defaultSize``.
    public var limit: Int?

    /// The cursor that the page before gave, or `nil` for the first page.
    public var cursor: String?

    /// Creates a `SearchSkill` operation by directly assigning its
    /// parameters, bypassing `GeneratedContent` decoding.
    ///
    /// - Parameters:
    ///   - query: The text of the query.
    ///   - limit: The most matches to give, or `nil` for ``ListPaging/defaultSize``.
    public init(query: String, limit: Int? = nil) {
        self.init(query: query, limit: limit, cursor: nil)
    }

    /// Creates a `SearchSkill` operation for a page after the first one.
    ///
    /// - Parameters:
    ///   - query: The text of the query.
    ///   - limit: The most matches to give, or `nil` for ``ListPaging/defaultSize``.
    ///   - cursor: The cursor that the page before gave, or `nil`.
    public init(query: String, limit: Int?, cursor: String?) {
        self.init(query: query, filter: nil, limit: limit, cursor: cursor)
    }

    /// Creates a `SearchSkill` operation with a filter.
    ///
    /// - Parameters:
    ///   - query: The text of the query.
    ///   - filter: The text of a query that each match must pass, or `nil`.
    ///   - limit: The most matches to give, or `nil` for ``ListPaging/defaultSize``.
    ///   - cursor: The cursor that the page before gave, or `nil`.
    public init(query: String, filter: String?, limit: Int?, cursor: String?) {
        self.query = query
        self.filter = filter
        self.limit = limit
        self.cursor = cursor
    }

    /// The action this operation performs: `"search"`.
    public static let verb = "search"

    /// The resource this operation acts on: `"skills"`, the plural of the
    /// catalog contract (D251). The tool accepts the singular too.
    public static let noun = SkillsTool.toolName

    /// Where a caller reaches this operation: in the tool and in the GraphQL
    /// group `skills`.
    public static let exposure: Exposure = .both

    /// This operation states its exposure.
    public static let statesExposure = true

    /// A human- and model-facing summary of what this operation does.
    ///
    /// It tells the model what to search for: the kind of work it does
    /// next, not the topic of its task.
    public static let operationDescription =
        "Find the skills for the kind of work that you will do next, for example explore code, "
        + "find callers, or run tests. Search by the kind of work, not by the topic of the task."

    /// A call changes nothing that the user, another session or a later call
    /// can see.
    public static let isReadOnly = true

    /// This operation's parameters, as the resolver and schema fusion need
    /// them: `query` (required), `filter`, `limit` and `cursor` (optional).
    /// The tool and the endpoint have the same names: `searchSkills` takes
    /// `filter` too.
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(name: queryKey, type: .string, required: true, description: SearchQuery.syntaxSummary),
        ParamMeta(name: filterKey, type: .string, required: false, description: SearchQuery.syntaxSummary),
        ParamMeta(
            name: limitKey, type: .integer, required: false, description: SharedParameterText.limit),
        ParamMeta(name: cursorKey, type: .string, required: false, description: SharedParameterText.cursor),
    ]

    /// The `GeneratedContent` property name for `query`.
    private static let queryKey = "query"

    /// The `GeneratedContent` property name for `filter`.
    private static let filterKey = "filter"

    /// The `GeneratedContent` property name for `limit`.
    private static let limitKey = "limit"

    /// The `GeneratedContent` property name for `cursor`.
    private static let cursorKey = "cursor"

    /// Decodes a `SearchSkill` from a resolved `GeneratedContent` payload.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   missing or mistyped `query`.
    public init(_ content: GeneratedContent) throws {
        query = try content.value(String.self, forProperty: Self.queryKey)
        filter = try content.value(String?.self, forProperty: Self.filterKey)
        limit = try content.value(Int?.self, forProperty: Self.limitKey)
        cursor = try content.value(String?.self, forProperty: Self.cursorKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`, e.g. for
    /// the CLI driver's round trip back to the model-facing payload shape.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(
            required: [(Self.queryKey, query)],
            optional: [(Self.filterKey, filter), (Self.limitKey, limit), (Self.cursorKey, cursor)])
    }

    /// Searches the skills of `context` that the caller can see.
    ///
    /// - Parameter context: The shared context supplying the registry, the
    ///   search, and which entries `context.visibilityPredicate` accepts.
    /// - Returns: `.success(_:)` with the plain text of the page, or
    ///   `.corrective(_:)` for a wrong query or cursor, or for a catalog with
    ///   no visible skill.
    /// - Throws: The error of a model that the mode of the searcher names, or
    ///   of the token counter of the host.
    public func execute(in context: SkillsToolContext) async throws -> SearchSkillOutput {
        let skills = context.visibleSkills
        // A search over zero skills has no meaning, and it must not send a
        // prompt with no candidate to a model.
        guard !skills.isEmpty else {
            return .corrective(SkillCatalogText.emptyCatalogMessage)
        }
        do {
            return .success(try await answer(over: skills, with: context.search))
        } catch let error as any CodedError {
            // `SearchQueryError` (INVALID_QUERY) and `PageError`
            // (INVALID_PAGE_SIZE, INVALID_CURSOR): each one a coded error.
            return .corrective(error.toolAnswer)
        }
    }

    /// Gives the text of the page.
    ///
    /// The page has `limit` matches, or ``ListPaging/defaultSize``. When its text does
    /// not fit in the text budget of the call, it has the matches that fit
    /// whole, and the cursor gives the first match that was cut.
    ///
    /// Two searches make a page: one for the first match and one for the rest,
    /// after the cursor of the first. Only the first search can ask a model,
    /// thus the search for a shorter page starts at that cursor and keeps the
    /// order that the model gave.
    ///
    /// - Parameters:
    ///   - skills: The skills that the caller can see.
    ///   - search: The search.
    /// - Returns: The text.
    /// - Throws: `PageError` for a wrong `limit` or `cursor`, the error of the
    ///   search, or the error of the token counter.
    private func answer(over skills: [SkillMetadata], with search: SkillSearch) async throws -> String {
        let count = limit ?? ListPaging.defaultSize
        guard count > 0 else { throw PageError.pageSizeBelowOne }
        let visibleIDs = Set(skills.map(\.id))
        func page(_ count: Int, after cursor: String?) async throws -> Page<SearchHit<SkillMetadata>> {
            try await search.page(query, filter: filter, limit: count, cursor: cursor, visibleIDs: visibleIDs)
        }
        let first = try await page(1, after: cursor)
        /// The matches of a page of `size`: the first match, and the rest
        /// after the cursor of the first, in the order that the first
        /// search gave.
        func matches(size: Int) async throws -> (hits: [SearchHit<SkillMetadata>], next: String?) {
            guard size > 1, let afterFirst = first.nextCursor else {
                return (Array(first.items.prefix(size)), first.nextCursor)
            }
            let rest = try await page(size - 1, after: afterFirst)
            return (first.items + rest.items, rest.nextCursor)
        }
        let (hits, next) = try await matches(size: count)
        return try await SkillCatalogText.fittedPage(
            skills.matching(hits), next: next, heading: "Skills that match \"\(query)\":",
            emptyMessage: SkillCatalogText.noMatch(message: Self.noMatchMessage, unknownKeys: first.unknownKeys),
            nextLine: { "More skills match. " + Self.nextPageInstruction(cursor: $0) },
            shorter: { shown in
                let shorter = try await matches(size: shown)
                return (skills.matching(shorter.hits), shorter.next)
            },
            budget: ToolContext.current?.modelTextBudget)
    }

    /// Gives the sentence that tells the model how to get the next page.
    ///
    /// - Parameter cursor: The cursor of the next page.
    /// - Returns: The sentence.
    private static func nextPageInstruction(cursor: String) -> String {
        SkillCatalogText.nextPageInstruction(op: modelOp, sameAs: "query", cursor: cursor)
    }

    /// The answer of a search that matches no skill. It gives no load
    /// instruction, thus it never tells the model to load a skill that is
    /// not there.
    private static let noMatchMessage = "No skill matches this search."
}
