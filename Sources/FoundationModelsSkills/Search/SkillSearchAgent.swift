import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Tracing

/// The search of the skills: a thin wrapper over
/// `MetadataSearcher<SkillMetadata>` that adds a span and a log record to
/// each search.
///
/// The metadata registry has the query syntax, the filter, the order and the
/// cursor. The caller makes the `MetadataSearcher` and thus selects the mode,
/// the selection model, the signals and the embedder. With the mode `.auto`, a
/// model that fails gives the order of the retrieval tier.
///
/// The `skills` tool and the `skills` endpoint use one agent. Its index has
/// each skill, and each search tells which skills its caller can see.
public struct SkillSearchAgent: Sendable {
    /// The searcher, which the caller made and set up.
    private let searcher: MetadataSearcher<SkillMetadata>

    /// Which skills ``search(query:limit:)`` gives.
    private let visibilityPredicate: @Sendable (SkillMetadata) -> Bool

    /// The tracer, the metrics factory and the logger of each search.
    private let telemetry: SkillsTracing.Telemetry

    /// Creates a `SkillSearchAgent` over a searcher that is already set up.
    ///
    /// - Parameters:
    ///   - searcher: The searcher, typically with the items of
    ///     `SkillsRegistry.metadata()`.
    ///   - visibilityPredicate: Which skills ``search(query:limit:)`` gives.
    ///     Defaults to the skills that the model can see.
    public init(
        searcher: MetadataSearcher<SkillMetadata>,
        visibilityPredicate: @escaping @Sendable (SkillMetadata) -> Bool = { $0.isModelVisible }
    ) {
        self.init(searcher: searcher, visibilityPredicate: visibilityPredicate, telemetry: SkillsTracing.Telemetry())
    }

    /// Creates a `SkillSearchAgent` with explicit telemetry, for a test that
    /// reads the records back.
    ///
    /// - Parameters:
    ///   - searcher: The searcher.
    ///   - visibilityPredicate: Which skills ``search(query:limit:)`` gives.
    ///   - telemetry: The tracer, the metrics factory and the logger of each
    ///     search.
    init(
        searcher: MetadataSearcher<SkillMetadata>,
        visibilityPredicate: @escaping @Sendable (SkillMetadata) -> Bool,
        telemetry: SkillsTracing.Telemetry
    ) {
        self.searcher = searcher
        self.visibilityPredicate = visibilityPredicate
        self.telemetry = telemetry
    }

    /// Searches the visible skills of the index.
    ///
    /// - Parameters:
    ///   - query: The text of the query. `SearchQuery` of the metadata
    ///     registry has its syntax.
    ///   - limit: The most matches to give. A limit below 1 gives no match.
    /// - Returns: At most `limit` skills, the best match first.
    /// - Throws: `SearchQueryError` for a text that is not a query, or the
    ///   error of the search.
    public func search(query: String, limit: Int) async throws -> [SkillMetadata] {
        let parsedQuery = try SearchQuery(parsing: query, timeZone: .current)
        // The page of the registry refuses a size below 1. This function
        // gives no match for that size.
        guard limit > 0 else { return [] }
        let visibleIDs = Set(await searcher.items().filter(visibilityPredicate).map(\.id))
        return try await page(
            of: parsedQuery, first: limit, list: SkillPageList.search(filter: nil), visible: visibleIDs.contains
        ).items.map(\.item)
    }

    /// Gives one page of a search, in the one search form of the registry:
    /// `MetadataSearcher.searchPage(query:filter:first:after:list:snippet:visible:canSeeTarget:)`.
    ///
    /// The search runs in one ``SkillsTracing/SpanName/search`` span, which
    /// also writes one "enter" record, because a model can take a long time.
    /// The span has the limit and the number of matches, and never the query.
    /// The span of the registry search is a child of this span. It has the
    /// tier, and the registry records the duration.
    ///
    /// - Parameters:
    ///   - query: The query.
    ///   - filter: A query that each match must pass, or `nil`.
    ///   - first: The most matches of the page.
    ///   - snippet: The form of a snippet, or `nil` for no snippets.
    ///   - after: The text of the cursor of the page before, or `nil` for the
    ///     first page.
    ///   - list: The list of the search. A cursor opens only the list that
    ///     made it.
    ///   - visible: Whether the caller can see the skill with an id.
    /// - Returns: The page.
    /// - Throws: `PageError.pageSizeBelowOne` for `first` below 1,
    ///   `PageError.invalidCursor` for a cursor that is not a cursor of this
    ///   query, filter and list, or the error of the search of the registry.
    func page(
        of query: SearchQuery, filter: SearchQuery? = nil, first: Int, snippet: SearchSnippet.Form? = nil,
        after: String? = nil, list: PageList, visible: @escaping @Sendable (String) -> Bool
    ) async throws -> Page<SearchHit<SkillMetadata>> {
        try await TracedCall.run(
            SkillsTracing.SpanName.search, tracer: telemetry.tracer,
            logger: telemetry.logger(label: SkillsTracing.LoggerLabel.search),
            attributes: { $0[SkillsTracing.AttributeKey.searchLimit] = first }
        ) { span in
            let page = try await searcher.searchPage(
                query: query, filter: filter, first: first, after: after, list: list, snippet: snippet,
                visible: visible)
            span.attributes[SkillsTracing.AttributeKey.searchResultCount] = page.items.count
            return page
        }
    }

    /// Returns when the searcher embedded each item that it has now.
    /// Internal, for `@testable` access only: a test of the cosine signal
    /// waits for the embed, with no wait for a time.
    func waitForEmbeddings() async {
        await searcher.waitForEmbeddings()
    }

    /// Replaces the items of the index. The same items cause no work.
    ///
    /// - Parameter items: Each skill, also the skills that a caller cannot
    ///   see.
    public func update(items: [SkillMetadata]) async {
        await searcher.update(items: items)
    }

    /// Gives the skills that `registry` has now to the index. Each search that
    /// starts after this call finds them. The call does not wait for the
    /// embedder.
    ///
    /// - Parameter registry: The registry whose skills the index has.
    func update(from registry: SkillsRegistry) async {
        await searcher.update(from: registry)
    }
}

extension MetadataSearcher where Item == SkillMetadata {
    /// Replaces the items with the skills of `registry`.
    ///
    /// The function reads the skills on this actor, in the same step that
    /// changes the index. Thus, of two updates at the same time, the second one
    /// never puts older skills into the index.
    ///
    /// - Parameter registry: The registry to read.
    fileprivate func update(from registry: SkillsRegistry) async {
        await update(items: registry.searchItems())
    }
}
