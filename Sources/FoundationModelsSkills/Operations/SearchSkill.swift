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

    /// The most matches to give, or `nil` for the matches that fit in the
    /// text budget of the call.
    public var limit: Int?

    /// The cursor that the page before gave, or `nil` for the first page.
    public var cursor: String?

    /// Creates a `SearchSkill` operation by directly assigning its
    /// parameters, bypassing `GeneratedContent` decoding.
    ///
    /// - Parameters:
    ///   - query: The text of the query.
    ///   - limit: The most matches to give, or `nil` for the matches that fit
    ///     in the text budget of the call.
    public init(query: String, limit: Int? = nil) {
        self.init(query: query, limit: limit, cursor: nil)
    }

    /// Creates a `SearchSkill` operation for a page after the first one.
    ///
    /// - Parameters:
    ///   - query: The text of the query.
    ///   - limit: The most matches to give, or `nil` for the matches that fit
    ///     in the text budget of the call.
    ///   - cursor: The cursor that the page before gave, or `nil`.
    public init(query: String, limit: Int?, cursor: String?) {
        self.query = query
        self.limit = limit
        self.cursor = cursor
    }

    /// The action this operation performs: `"search"`.
    public static let verb = "search"

    /// The resource this operation acts on: `"skills"`, the plural of the
    /// catalog contract (D251). The tool accepts the singular too.
    public static let noun = SkillsTool.toolName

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
    /// them: `query` (required), `limit` and `cursor` (optional).
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(name: queryKey, type: .string, required: true, description: SearchQuery.syntaxSummary),
        ParamMeta(
            name: limitKey, type: .integer, required: false,
            description: "The most matches to give. Omit it for the matches that fit."),
        ParamMeta(
            name: cursorKey, type: .string, required: false,
            description: "The cursor that the page before gave. Omit it for the first page."),
    ]

    /// The `GeneratedContent` property name for `query`.
    private static let queryKey = "query"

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
        limit = try content.value(Int?.self, forProperty: Self.limitKey)
        cursor = try content.value(String?.self, forProperty: Self.cursorKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`, e.g. for
    /// the CLI driver's round trip back to the model-facing payload shape.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(
            required: [(Self.queryKey, query)], optional: [(Self.limitKey, limit), (Self.cursorKey, cursor)])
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
        } catch let error as SkillSearchError {
            return .corrective(error.plainText)
        }
    }

    /// The matches of one answer, and the rest of what the registry gave.
    private struct Page {
        /// The matches, the best one first.
        let hits: [SearchHit<SkillMetadata>]

        /// The cursor of the next page, or `nil` on the last page.
        let next: SearchCursor?

        /// The metadata keys of the query that no visible skill has.
        let unknownKeys: [String]

        /// Makes the page of one or two pages of the registry.
        ///
        /// - Parameters:
        ///   - page: The page, whose cursor is the cursor of the answer.
        ///   - first: The matches that come before `page`. Defaults to none.
        init(_ page: SearchPage<SkillMetadata>, after first: [SearchHit<SkillMetadata>] = []) {
            hits = first + page.hits
            next = page.next
            unknownKeys = page.unknownKeys
        }
    }

    /// The parts that a step of a binary search divides its range into.
    private static let halves = 2

    /// Gives the text of the page.
    ///
    /// With a `limit`, the page has that count. With no `limit`, it has the
    /// most matches that fit in the text budget of the call. A text that does
    /// not fit even so gets the cut and the mark of `ModelText`.
    ///
    /// - Parameters:
    ///   - skills: The skills that the caller can see.
    ///   - search: The search.
    /// - Returns: The text.
    /// - Throws: ``SkillSearchError``, the error of the search, or the error
    ///   of the token counter.
    private func answer(over skills: [SkillMetadata], with search: SkillSearch) async throws -> String {
        let visibleIDs = Set(skills.map(\.id))
        let budget = ToolContext.current?.modelTextBudget
        let page: Page
        if limit == nil, let budget, let room = await budget.tokensForOneResult() {
            page = try await longestPage(
                fits: { try await budget.countTokens(text(of: $0, from: skills)) <= room },
                search: { try await search.page(query, limit: $0, cursor: $1, visibleIDs: visibleIDs) })
        } else {
            page = Page(try await search.page(query, limit: limit ?? .max, cursor: cursor, visibleIDs: visibleIDs))
        }
        let rest = readingRest(of: page)
        return try await ModelText.fitted(text(of: page, from: skills), in: budget, readingRest: { _ in rest }).text
    }

    /// Finds the longest page that fits.
    ///
    /// Only the first search can ask a model: the cursor of a page keeps the
    /// order that the model gave, and each later search starts at that cursor.
    ///
    /// - Parameters:
    ///   - fits: Whether the text of a page fits.
    ///   - search: Gives the page with at most a count of matches, after a
    ///     cursor.
    /// - Returns: The page. It has one match when no page fits.
    /// - Throws: Whatever `fits` or `search` throws.
    private func longestPage(
        fits: (Page) async throws -> Bool,
        search: (_ limit: Int, _ cursor: String?) async throws -> SearchPage<SkillMetadata>
    ) async throws -> Page {
        let first = try await search(1, cursor)
        var best = Page(first)
        guard let next = first.next?.description else { return best }
        let whole = Page(try await search(.max, next), after: first.hits)
        if try await fits(whole) { return whole }
        var low = 1
        var high = whole.hits.count - first.hits.count - 1
        while low <= high {
            let middle = low + (high - low) / Self.halves
            let candidate = Page(try await search(middle, next), after: first.hits)
            if try await fits(candidate) {
                best = candidate
                low = middle + 1
            } else {
                high = middle - 1
            }
        }
        return best
    }

    /// Gives the full text of a page.
    ///
    /// - Parameters:
    ///   - page: The page.
    ///   - skills: The skills that the caller can see.
    /// - Returns: The lines of the matches and the load instruction, and the
    ///   cursor when more skills match; or one line for no match.
    private func text(of page: Page, from skills: [SkillMetadata]) -> String {
        let listing = SkillCatalogText.listing(
            skills.matching(page.hits), heading: "Skills that match \"\(query)\":",
            emptyMessage: SkillCatalogText.noMatch(message: Self.noMatchMessage, unknownKeys: page.unknownKeys))
        guard let next = page.next else { return listing }
        return listing + SkillCatalogText.partBreak + "More skills match. " + Self.nextPageInstruction(cursor: next)
    }

    /// Gives the sentence that tells the model how to continue after a cut.
    ///
    /// - Parameter page: The page that the cut divides.
    /// - Returns: The sentence.
    private func readingRest(of page: Page) -> String {
        if page.hits.count > 1 {
            "Call \(Self.opString) with a limit smaller than \(page.hits.count)."
        } else if let next = page.next {
            Self.nextPageInstruction(cursor: next)
        } else {
            "No more skills match."
        }
    }

    /// Gives the sentence that tells the model how to get the next page.
    ///
    /// - Parameter cursor: The cursor of the next page.
    /// - Returns: The sentence.
    private static func nextPageInstruction(cursor: SearchCursor) -> String {
        "For the next page, call \(opString) with the same query and this cursor: \(cursor)"
    }

    /// The answer of a search that matches no skill. It gives no load
    /// instruction, thus it never tells the model to load a skill that is
    /// not there.
    private static let noMatchMessage = "No skill matches this search."
}
