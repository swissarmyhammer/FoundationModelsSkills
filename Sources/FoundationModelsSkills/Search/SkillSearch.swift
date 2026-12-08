import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry

/// The one search of the `skills` tool and of the `skills` endpoint: the index
/// of one agent over the skills of one registry.
struct SkillSearch: Sendable {
    /// The agent with the index.
    let agent: SkillSearchAgent

    /// The registry whose skills the index has.
    let registry: SkillsRegistry

    /// Gives one page of a search. The index first gets the skills that the
    /// registry has now, thus a search never gives an old skill. The search does
    /// not wait for the embed of a new skill.
    ///
    /// - Parameters:
    ///   - text: The text of the query. The metadata registry reads it.
    ///   - filter: The text of a query that each match must pass, or `nil`.
    ///     It is a part of the list of the search: a cursor of one filter
    ///     is not a cursor of another.
    ///   - limit: The most matches of the page.
    ///   - cursor: The text of the cursor of the page before, or `nil`.
    ///   - hasSnippets: Whether each match has a snippet: the sentence of the
    ///     description and the body that has the most different words of the
    ///     query.
    ///   - visibleIDs: The ids of the skills that the caller can see.
    /// - Returns: The page, in the one page form of FoundationModelsExtras.
    /// - Throws: `SearchQueryError` (INVALID_QUERY) for a query or a filter
    ///   that does not parse, `PageError.pageSizeBelowOne` (INVALID_PAGE_SIZE)
    ///   for a limit below 1, `PageError.invalidCursor` (INVALID_CURSOR) for a
    ///   cursor of another query, filter or list, or the error of a model that
    ///   the mode of the searcher names.
    func page(
        _ text: String, filter: String? = nil, limit: Int, cursor: String? = nil, hasSnippets: Bool = false,
        visibleIDs: Set<String>
    ) async throws -> Page<SearchHit<SkillMetadata>> {
        let query = try SearchQuery(parsing: text, timeZone: .current)
        let filterText = filter.flatMap { $0.isBlank ? nil : $0 }
        let filterQuery = try filterText.map { try SearchQuery(parsing: $0, timeZone: .current) }
        await agent.update(from: registry)
        return try await agent.page(
            of: query, filter: filterQuery, first: limit, snippet: hasSnippets ? .sentence : nil, after: cursor,
            list: SkillPageList.search(filter: filterText), visible: visibleIDs.contains)
    }
}
