import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry

/// A failure of a search that the caller can correct: the text of
/// `search skills`, and an error of `searchSkills`.
enum SkillSearchError: CodedError, Equatable {
    /// The text is not a query of the metadata registry.
    case invalidQuery(String)

    /// The cursor is not a cursor of the query.
    case invalidCursor

    /// The page size is less than one.
    case invalidLimit

    /// The code of the error.
    var code: String {
        switch self {
        case .invalidQuery: "INVALID_QUERY"
        case .invalidCursor: "INVALID_CURSOR"
        case .invalidLimit: NounAliasTable.skill.errorCodes.invalid
        }
    }

    /// The text of the error, for a person or a model.
    var message: String {
        switch self {
        case .invalidQuery(let reason): reason
        case .invalidCursor: "The cursor is not a cursor of this query. Search again with no cursor."
        case .invalidLimit: "A page must have one item or more. Give 1 or a larger number."
        }
    }

    /// The answer of an operation that fails with this error.
    var plainText: String {
        "\(code): \(message)"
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
    ///   - limit: The most matches of the page.
    ///   - cursor: The text of the cursor of the page before, or `nil`.
    ///   - hasSnippets: Whether each match has a snippet: a part of the
    ///     description and the body, not longer than a description can be.
    ///   - visibleIDs: The ids of the skills that the caller can see.
    /// - Returns: The page.
    /// - Throws: ``SkillSearchError``, or the error of a model that the mode
    ///   of the searcher names.
    func page(
        _ text: String, limit: Int, cursor: String? = nil, hasSnippets: Bool = false, visibleIDs: Set<String>
    ) async throws -> SearchPage<SkillMetadata> {
        guard limit > 0 else { throw SkillSearchError.invalidLimit }
        let query = try SearchQuery(ofSkills: text)
        let place = try cursor.map { text in
            guard let place = SearchCursor(text) else { throw SkillSearchError.invalidCursor }
            return place
        }
        await agent.update(from: registry)
        // The Agent Skills specification limits a description to this count of
        // characters. A snippet has the same limit, thus it can show a full
        // description, but not a full body.
        do {
            return try await agent.page(
                of: query, limit: limit,
                snippetLength: hasSnippets ? SkillValidator.descriptionCharacterLimit : nil, cursor: place,
                visible: visibleIDs.contains)
        } catch is SearchCursorMismatch {
            throw SkillSearchError.invalidCursor
        }
    }
}

/// The filter of a list: the `filter` of `list skills` and of the query
/// `skills`.
///
/// A filter is a test of each skill. It does not rank, and it uses no index, no
/// model and no embedder.
struct SkillFilter: Sendable {
    /// The query of the filter.
    private let query: SearchQuery

    /// Reads the text of a filter.
    ///
    /// - Parameter text: The text.
    /// - Throws: ``SkillSearchError/invalidQuery(_:)`` for a text that is not a
    ///   query.
    init(_ text: String) throws {
        query = try SearchQuery(ofSkills: text)
    }

    /// Gives the skills that pass the filter.
    ///
    /// - Parameter skills: The skills of the list.
    /// - Returns: The skills that pass, in the order of the list.
    func skills(of skills: [SkillMetadata]) -> [SkillMetadata] {
        skills.filter { query.matches($0) }
    }

    /// Gives the keys of the filter that no skill has, for a list with no
    /// skill.
    ///
    /// Only a page of the metadata registry has these keys, thus this function
    /// makes one search with words only.
    ///
    /// - Parameter skills: The skills of the list before the filter.
    /// - Returns: The keys.
    /// - Throws: The error of the search.
    func unknownKeys(in skills: [SkillMetadata]) async throws -> [String] {
        try await MetadataSearcher(items: skills, mode: .retrieval, signals: [.bm25])
            .search(query: query, limit: 1, snippetLength: nil).unknownKeys
    }
}

extension SearchQuery {
    /// Reads the text of a query or a filter of the skills.
    ///
    /// - Parameter text: The text.
    /// - Throws: ``SkillSearchError/invalidQuery(_:)`` for a text that is not a
    ///   query.
    fileprivate init(ofSkills text: String) throws {
        do {
            self = try SearchQuery(parsing: text, timeZone: .current)
        } catch {
            throw SkillSearchError.invalidQuery(error.localizedDescription)
        }
    }
}
