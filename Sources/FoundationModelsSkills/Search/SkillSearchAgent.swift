import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Tracing

/// The search of the skills: a thin wrapper over
/// `MetadataSearcher<SkillMetadata>` that adds a span, a log record and a
/// duration to each search.
///
/// The metadata registry has the query syntax, the filter, the order and the
/// cursor. The caller makes the `MetadataSearcher` and thus selects the mode,
/// the selection model, the weights and the embedder. With the mode `.auto`, a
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
    ///   - limit: The most matches to give.
    /// - Returns: At most `limit` skills, the best match first.
    /// - Throws: `SearchQueryError` for a text that is not a query, or the
    ///   error of the search.
    public func search(query: String, limit: Int) async throws -> [SkillMetadata] {
        let visibleIDs = Set(await searcher.items().filter(visibilityPredicate).map(\.id))
        return try await page(
            of: SearchQuery(parsing: query, timeZone: .current), limit: limit, visible: visibleIDs.contains
        ).hits.map(\.item)
    }

    /// Gives one page of a search.
    ///
    /// The search runs in one ``SkillsTracing/SpanName/search`` span, which
    /// also writes one "enter" record, because a model can take a long time.
    /// The span has the limit, the number of matches and the tier, and never
    /// the query. A search that gives a page records its duration in
    /// ``SkillsTracing/MetricName/searchDuration``.
    ///
    /// - Parameters:
    ///   - query: The query.
    ///   - limit: The most matches of the page.
    ///   - snippetLength: The most characters of a snippet, or `nil` for no
    ///     snippets.
    ///   - cursor: The cursor of the page before, or `nil` for the first page.
    ///   - visible: Whether the caller can see the skill with an id.
    /// - Returns: The page.
    /// - Throws: The error of the search of the registry.
    func page(
        of query: SearchQuery, limit: Int, snippetLength: Int? = nil, cursor: SearchCursor? = nil,
        visible: @escaping @Sendable (String) -> Bool
    ) async throws -> SearchPage<SkillMetadata> {
        let clock = ContinuousClock()
        let start = clock.now
        return try await TracedCall.run(
            SkillsTracing.SpanName.search, tracer: telemetry.tracer,
            logger: telemetry.logger(label: SkillsTracing.LoggerLabel.search),
            attributes: { $0[SkillsTracing.AttributeKey.searchLimit] = limit }
        ) { span in
            let page = try await searcher.search(
                query: query, limit: limit, snippetLength: snippetLength, cursor: cursor, visible: visible)
            span.attributes[SkillsTracing.AttributeKey.searchResultCount] = page.hits.count
            span.attributes[SkillsTracing.AttributeKey.searchTier] = page.tier.rawValue
            telemetry.recordSearchDuration(start.duration(to: clock.now), tier: page.tier)
            return page
        }
    }

    /// Replaces the items of the index. The same items cause no work.
    ///
    /// - Parameter items: Each skill, also the skills that a caller cannot
    ///   see.
    public func update(items: [SkillMetadata]) async {
        await searcher.update(items: items)
    }

    /// Gives the skills that `registry` has now to the index, and waits for
    /// the embedder.
    ///
    /// - Parameter registry: The registry whose skills the index has.
    func update(from registry: SkillsRegistry) async {
        await searcher.update(from: registry)
    }

    /// Gives the skills that `registry` has now to the index, and does not
    /// wait for the embedder.
    ///
    /// When the call returns, a keyword search finds the new items. The
    /// metadata registry embeds the new texts after that.
    ///
    /// - Parameter registry: The registry whose skills the index has.
    func updateKeywordIndex(from registry: SkillsRegistry) async {
        await searcher.updateKeywordIndex(from: registry)
    }
}

/// The two functions read the skills on this actor, in the same step that
/// changes the index. Thus, of two updates at the same time, the second one
/// never puts older skills into the index.
extension MetadataSearcher where Item == SkillMetadata {
    /// Replaces the items with the skills of `registry`.
    ///
    /// - Parameter registry: The registry to read.
    fileprivate func update(from registry: SkillsRegistry) async {
        await update(items: registry.searchItems())
    }

    /// Replaces the items with the skills of `registry`, and returns before
    /// the embed of the new texts ends.
    ///
    /// `update(items:)` replaces the keyword index before it waits for the
    /// first time, which is for the embedder. The task starts at once on this
    /// actor and runs to that point before this function continues.
    ///
    /// - Parameter registry: The registry to read.
    fileprivate func updateKeywordIndex(from registry: SkillsRegistry) {
        let items = registry.searchItems()
        guard self.items() != items else { return }
        Task.immediate { await self.update(items: items) }
    }
}
