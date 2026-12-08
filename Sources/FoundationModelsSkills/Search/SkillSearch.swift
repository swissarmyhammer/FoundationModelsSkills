import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry

/// A failure of a search that the caller can correct: the text of
/// `search skills`, and an error of `searchSkills`.
///
/// A text that is not a query gives the shared `SearchQueryError` of the
/// metadata registry (code INVALID_QUERY), not an error of this type.
enum SkillSearchError: CodedError, Equatable {
    /// The cursor is not a cursor of the query.
    case invalidCursor

    /// The page size is less than one.
    case invalidLimit

    /// The code of the error.
    var code: String {
        switch self {
        case .invalidCursor: "INVALID_CURSOR"
        case .invalidLimit: PageError.pageSizeBelowOne.code
        }
    }

    /// The text of the error, for a person or a model.
    var message: String {
        switch self {
        case .invalidCursor: "The cursor is not a cursor of this query. Search again with no cursor."
        case .invalidLimit: PageError.pageSizeBelowOne.message
        }
    }

    /// The answer of an operation that fails with this error.
    var plainText: String {
        correctiveText
    }
}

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
    /// - Returns: The page.
    /// - Throws: ``SkillSearchError``, or the error of a model that the mode
    ///   of the searcher names.
    func page(
        _ text: String, filter: String? = nil, limit: Int, cursor: String? = nil, hasSnippets: Bool = false,
        visibleIDs: Set<String>
    ) async throws -> SearchPage<SkillMetadata> {
        guard limit > 0 else { throw SkillSearchError.invalidLimit }
        // A text that is not a query throws the shared `SearchQueryError`
        // of the registry, with the code INVALID_QUERY.
        let query = try SearchQuery(parsing: text, timeZone: .current)
        let filterText = filter.flatMap { $0.isBlank ? nil : $0 }
        let filterQuery = try filterText.map { try SearchQuery(parsing: $0, timeZone: .current) }
        let place = try cursor.map { text in
            guard let place = SearchCursor(text) else { throw SkillSearchError.invalidCursor }
            return place
        }
        await agent.update(from: registry)
        do {
            return try await agent.page(
                of: query, filter: filterQuery, limit: limit, snippet: hasSnippets ? .sentence : nil, cursor: place,
                list: SkillPageList.search(filter: filterText), visible: visibleIDs.contains)
        } catch is SearchCursorMismatch {
            throw SkillSearchError.invalidCursor
        }
    }
}
