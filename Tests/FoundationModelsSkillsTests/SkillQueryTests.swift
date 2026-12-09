import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The search of the skills with the query syntax of the metadata registry:
/// the metadata that a skill gives, the same items in the tool and in the
/// endpoint, and the pages.
///
/// The registry has the tests of the syntax. These tests show that the text of
/// a query and the metadata of a skill go to the registry.
struct SkillQueryTests {
    /// One skill of the fixture: its id, and its `SKILL.md`.
    private static let files = [
        "api-notes": """
            ---
            name: api-notes
            description: Write the release notes of an API.
            tags: [writing, release]
            created: 2026-01-10
            updated: 2026-02-01
            owner: ann
            metadata:
              team: docs
            ---
            Write it.
            """,
        "api-tests": """
            ---
            name: api-tests
            description: Run the tests of an API before a release.
            tags: [testing]
            created: 2026-03-10
            updated: 2026-04-01
            owner: bob
            ---
            Run it.
            """,
        "old-notes": """
            ---
            name: old-notes
            description: Write notes about an API.
            enabled: false
            tags: [writing]
            created: 2025-03-10
            updated: 2025-04-01
            ---
            Write it.
            """,
    ]

    /// A count of items that is larger than the fixture.
    private static let wholePage = 100

    // MARK: - The terms of a query

    /// Each kind of term gives the correct skills, the same ones in the tool
    /// and in the endpoint. Each query has the test `is:enabled`, because the
    /// endpoint shows a skill that is off too.
    @Test(arguments: [
        (#""release notes""#, ["api-notes"]),
        ("api -notes", ["api-tests"]),
        ("#writing", ["api-notes"]),
        ("owner:bob", ["api-tests"]),
        ("metadata.team:docs", ["api-notes"]),
        ("updated:2026-03-01..2026-05-01", ["api-tests"]),
        ("created:2026-01-10", ["api-notes"]),
        ("before:2026-03-01", ["api-notes"]),
        ("layer:user", ["api-tests", "api-notes"]),
        ("name:api-notes", ["api-notes"]),
        ("^api-tests", ["api-tests"]),
        ("#nosuchtag", []),
    ])
    func aTermGivesTheSameSkillsInTheToolAndInTheEndpoint(query: String, expected: [String]) async throws {
        let fixture = try await Fixture(files: Self.files)
        defer { fixture.remove() }

        let answer = try await fixture.call(["query": query])
        let page = try await fixture.page(query: "is:enabled (\(query))", first: Self.wholePage)

        #expect(SkillLineReader.ids(in: answer) == expected)
        #expect(page.ids == expected)
    }

    /// A tag of the `metadata` map is a tag, with the top-level tags. The key
    /// `metadata.tags` stays as it is.
    @Test(arguments: [
        ("#inner", ["list", "text"]), ("#outer", ["list"]), ("#more", ["list"]),
        ("metadata.tags:inner", ["list", "text"]), ("metadata.tags:outer", []),
    ])
    func aTagOfTheMetadataMapIsATag(query: String, expected: [String]) async throws {
        let fixture = try await Fixture(files: [
            "list": "---\nname: list\ndescription: Does it.\ntags: [outer]\nmetadata:\n  tags: [inner, more]\n---\nDo it.\n",
            "text": "---\nname: text\ndescription: Does it.\nmetadata:\n  tags: inner\n---\nDo it.\n",
        ])
        defer { fixture.remove() }

        #expect(SkillLineReader.ids(in: try await fixture.call(["query": query])).sorted() == expected)
        #expect(try await fixture.page(query: query, first: Self.wholePage).ids.sorted() == expected)
    }

    /// The endpoint gives a skill that is off, and the tool does not.
    @Test func onlyTheEndpointGivesASkillThatIsOff() async throws {
        let fixture = try await Fixture(files: Self.files)
        defer { fixture.remove() }

        let answer = try await fixture.call(["query": "not:enabled"])
        let page = try await fixture.page(query: "not:enabled", first: Self.wholePage)

        #expect(answer == "No skill matches this search.")
        #expect(page.ids == ["old-notes"])
    }

    /// A skill with no dates in its frontmatter has the dates of its file.
    @Test func aSkillWithNoDatesHasTheDatesOfItsFile() async throws {
        let fixture = try await Fixture(files: ["plain": "---\nname: plain\ndescription: Does it.\n---\nDo it.\n"])
        defer { fixture.remove() }
        let updated = try Date("2024-06-15T12:00:00Z", strategy: .iso8601)
        try FileManager.default.setAttributes(
            [.modificationDate: updated, .creationDate: updated], ofItemAtPath: fixture.file(of: "plain").path)
        fixture.registry.reload()

        for query in ["updated:2024-06-01..2024-06-30", "created:2024-06-01..2024-06-30"] {
            #expect(SkillLineReader.ids(in: try await fixture.call(["query": query])) == ["plain"])
        }
        #expect(SkillLineReader.ids(in: try await fixture.call(["query": "after:2024-07-01"])) == [])
    }

    /// A new date of a file with the same text is not a change of the catalog.
    @Test func aNewFileDateIsNotAChangeOfTheCatalog() async throws {
        let fixture = try await Fixture(files: ["plain": "---\nname: plain\ndescription: Does it.\n---\nDo it.\n"])
        defer { fixture.remove() }
        var reloads = fixture.registry.onReload.makeAsyncIterator()
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: fixture.file(of: "plain").path)
        fixture.registry.reload()
        try fixture.write("---\nname: next\ndescription: Does it.\n---\nDo it.\n", id: "next")

        #expect(await reloads.next()?.map(\.id) == ["next", "plain"], "the first value must be the new skill")
    }

    /// A marketplace skill refers to its marketplace.
    @Test func aMarketplaceSkillRefersToItsMarketplace() {
        let metadata = SearchMetadata(
            ofSkill: "a", description: "", frontmatter: [:], tags: [],
            dates: FileDates(of: URL(filePath: "/nosuchfile")), layer: .marketplace, isEnabled: true,
            marketplaceID: "shop")

        #expect(metadata.references == [MetadataReference(noun: "marketplace", id: "shop")])
        #expect(metadata["layer"] == [.text("MARKETPLACE")])
        #expect(metadata["updated"].isEmpty)
        #expect(metadata.values["tags"] == nil, "a skill with no tags must not have the key")
    }

    /// The old name `search skill` gives the same answer as `search skills`.
    @Test func theOldNameOfTheOperationGivesTheSameAnswer() async throws {
        let fixture = try await Fixture(files: Self.files)
        defer { fixture.remove() }

        let answer = try await fixture.call(["query": "release"], op: "search skill")

        #expect(!SkillLineReader.ids(in: answer).isEmpty)
        #expect(try await fixture.call(["query": "release"]) == answer)
    }

    // MARK: - The errors and the unknown keys

    /// An empty page tells which keys no skill has.
    @Test func anEmptyPageNamesTheUnknownKeys() async throws {
        let fixture = try await Fixture(files: Self.files)
        defer { fixture.remove() }

        let answer = try await fixture.call(["query": "color:red"])
        let list = try await fixture.call(["filter": "color:red"], op: "list skills")
        let page = try await fixture.page(query: "color:red", first: Self.wholePage)

        #expect(answer == "No skill matches this search.\nNo skill has these keys of the query: `color`.")
        #expect(list == "No skill matches this filter.\nNo skill has these keys of the query: `color`.")
        #expect(page.ids.isEmpty && page.unknownKeys == ["color"])
    }

    /// A text that is not a query, and a cursor of another query, give the
    /// same code in the tool and in the endpoint.
    @Test func aWrongQueryAndAWrongCursorGiveACode() async throws {
        let fixture = try await Fixture(files: Self.files)
        defer { fixture.remove() }
        let cursor = try #require(try await fixture.page(query: "#writing || #testing", first: 1).nextCursor)

        #expect(try await fixture.call(["query": "(api"]).isToolAnswer(code: "INVALID_QUERY"))
        #expect(try await fixture.call(["filter": "(api"], op: "list skills").isToolAnswer(code: "INVALID_QUERY"))
        #expect(try await fixture.call(["query": "api", "cursor": cursor]).isToolAnswer(code: "INVALID_CURSOR"))
        #expect(try await fixture.call(["query": "api", "cursor": "no"]).isToolAnswer(code: "INVALID_CURSOR"))
        #expect(try await fixture.codes(#"{ searchSkills(query: "(api", first: 1) { nextCursor } }"#) == ["INVALID_QUERY"])
        #expect(try await fixture.codes(#"{ skills(filter: "(api") { items { id } } }"#) == ["INVALID_QUERY"])
        #expect(
            try await fixture.codes("{ searchSkills(query: \"api\", first: 1, after: \"\(cursor)\") { nextCursor } }")
                == ["INVALID_CURSOR"])
    }

    /// A page size below 1 gives `INVALID_PAGE_SIZE`, and a blank filter is no
    /// filter.
    @Test func aPageSizeBelowOneGivesInvalidPageSizeAndABlankFilterGivesTheList() async throws {
        let fixture = try await Fixture(files: Self.files)
        defer { fixture.remove() }

        for size in [0, -1] {
            #expect(
                try await SearchSkill(query: "api", limit: size).execute(in: fixture.context).text
                    .isToolAnswer(code: "INVALID_PAGE_SIZE"))
            #expect(
                try await fixture.codes(#"{ searchSkills(query: "api", first: \#(size)) { nextCursor } }"#)
                    == ["INVALID_PAGE_SIZE"])
        }
        #expect(
            try await fixture.call(["filter": " "], op: "list skills") == (try await fixture.call([:], op: "list skills")))
        let blank = try await fixture.run(#"{ skills(filter: " ") { items { id } } }"#).items(at: "skills")
        let all = try await fixture.run("{ skills { items { id } } }").items(at: "skills")
        #expect(!all.isEmpty)
        #expect(blank.map { $0["id"] as? String } == all.map { $0["id"] as? String })
    }

    // MARK: - The description of the parameters

    /// The schema that the model reads, and the schema of the endpoint, have
    /// the syntax text of the registry.
    @Test func theSyntaxTextOfTheRegistryIsInTheSchemas() async throws {
        let fixture = try await Fixture(files: Self.files)
        defer { fixture.remove() }

        let schema = try JSONSerialization.jsonObject(with: JSONEncoder().encode(fixture.tool.parameters))

        #expect(Self.descriptions(in: schema).contains { $0.contains(SearchQuery.syntaxSummary) })
        let endpoint = try #require(fixture.tool.graphQLEndpoints.first)
        #expect(endpoint.schema.contains(SearchQuery.syntaxSummary))
    }

    /// Gives each `description` text of a JSON value, at each depth.
    private static func descriptions(in value: Any) -> [String] {
        if let list = value as? [Any] { return list.flatMap(descriptions) }
        guard let object = value as? [String: Any] else { return [] }
        return [object["description"] as? String].compactMap(\.self) + object.values.flatMap(descriptions)
    }

    /// A query with very many nested levels gives a result or `INVALID_QUERY`,
    /// in the tool and in the endpoint, and does not stop the process. A model
    /// or a client can write such a text.
    @Test(arguments: [String(repeating: "(", count: 10_000), String(repeating: "(", count: 10_000) + "api"
        + String(repeating: ")", count: 10_000)])
    func aDeeplyNestedQueryDoesNotStopTheProcess(query: String) async throws {
        let fixture = try await Fixture(files: Self.files)
        defer { fixture.remove() }

        let answer = try await fixture.call(["query": query])
        let list = try await fixture.call(["filter": query], op: "list skills")
        let searchCodes = try await fixture.codes(#"{ searchSkills(query: "\#(query)", first: 1) { nextCursor } }"#)
        let listReply = try await fixture.run(#"{ skills(filter: "\#(query)") { items { id } } }"#)

        for text in [answer, list] {
            #expect(text.isToolAnswer(code: "INVALID_QUERY") || !SkillLineReader.ids(in: text).isEmpty, "\(text.prefix(80))")
        }
        #expect(searchCodes.isEmpty || searchCodes == ["INVALID_QUERY"])
        let listItems = listReply.codes.isEmpty ? try listReply.items(at: "skills") : []
        #expect(listReply.codes == ["INVALID_QUERY"] || (listReply.codes.isEmpty && !listItems.isEmpty))
    }

    // MARK: - The filter of a list

    /// The filter of a list is a test: the list has only the skills that have
    /// the word, in the order of the list, also when each skill has a vector.
    @Test func theFilterOfAListGivesOnlyTheSkillsThatHaveTheWord() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { LayerFixtureSupport.removeDirectories([root]) }
        try ReloadTestSupport.writeSkillFile(id: "alpha", in: root, body: "Do this before a commit.")
        try ReloadTestSupport.writeSkillFile(id: "commit", in: root, body: "Make the commit.")
        try ReloadTestSupport.writeSkillFile(id: "lint", in: root, extraFrontmatter: "license: MIT\n")
        let registry = SkillsRegistry(roots: [root], mode: .open)
        let searcher = MetadataSearcher(
            items: registry.searchItems(), mode: .retrieval, embedder: FakeEmbedder(vectorLength: 2))
        await searcher.waitForEmbeddings()
        let context = try SkillsToolContext(
            registry: registry, searchAgent: SkillSearchAgent(searcher: searcher), mode: registry.mode)
        let graph = try #require(try SkillsTool.make(context: context).graphQLEndpoints.first as? SkillsGraph)

        let answer = try await ListSkill(filter: "commit").execute(in: context)
        let reply = try await GraphQLTestSupport.reply(
            to: #"{ skills(filter: "commit") { items { id } } }"#, of: graph, viewer: nil)

        #expect(SkillLineReader.ids(in: answer) == ["alpha", "commit"])
        #expect(try reply.items(at: "skills").compactMap { $0["id"] as? String } == ["alpha", "commit"])
    }

    // MARK: - A change of the catalog

    /// A search after a reload finds the new skill, with no reload follower,
    /// and while the embedder still works on it.
    @Test func aSearchAfterAReloadDoesNotWaitForTheEmbedder() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { LayerFixtureSupport.removeDirectories([root]) }
        let registry = SkillsRegistry(roots: [root], mode: .open)
        let gate = EmbedGate()
        await gate.close()
        let searcher = MetadataSearcher(
            items: registry.searchItems(), signals: [.bm25, .trigram],
            embedder: FakeEmbedder(vectorLength: 2, gate: gate))
        let context = try SkillsToolContext(
            registry: registry, searchAgent: SkillSearchAgent(searcher: searcher), mode: registry.mode)
        try ReloadTestSupport.writeSkillFile(id: "bravo", in: root, descriptionSuffix: "v1")
        registry.reload()

        let text = try await SearchSkill(query: "bravo").execute(in: context).text

        #expect(SkillLineReader.ids(in: text) == ["bravo"])
        await gate.open()
    }

    /// The rows of `onReload` are the rows of `metadata()`, with the metadata
    /// and the body for the search. Thus a host that gives them to the index
    /// does not change what a search finds.
    @Test func aReloadPublishesTheRowsWithTheirSearchMetadata() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { LayerFixtureSupport.removeDirectories([root]) }
        let registry = SkillsRegistry(roots: [root], mode: .open)
        var reloads = registry.onReload.makeAsyncIterator()
        try ReloadTestSupport.writeSkillFile(id: "bravo", in: root)
        registry.reload()

        let rows = try #require(await reloads.next())

        #expect(rows.map(\.id) == ["bravo"])
        #expect(rows == registry.metadata())
    }

    /// The assembly of the tool does not wait for the embedder.
    @Test func theAssemblyDoesNotWaitForTheEmbedder() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { LayerFixtureSupport.removeDirectories([root]) }
        try ReloadTestSupport.writeSkillFile(id: "bravo", in: root)
        let gate = EmbedGate()
        await gate.close()

        let context = try await SkillsTool.makeContext(
            registry: SkillsRegistry(roots: [root], mode: .open), mode: .retrieval,
            embedder: FakeEmbedder(vectorLength: 2, gate: gate), selection: nil, followReloads: false,
            visibilityPredicate: { $0.isModelVisible }, sandboxProbe: .fixed(false))

        #expect(context.visibleSkills.map(\.id) == ["bravo"])
        await gate.open()
    }

    // MARK: - The pages

    /// The pages of the endpoint and the pages of the tool continue each
    /// other: the two use one search.
    @Test func aCursorOfTheEndpointContinuesInTheTool() async throws {
        let fixture = try await Fixture(files: Self.manySkills)
        defer { fixture.remove() }

        let first = try await fixture.page(query: Self.manyQuery, first: 2)
        let rest = try await fixture.call(["query": Self.manyQuery, "cursor": try #require(first.nextCursor)])

        #expect(first.ids.count == 2)
        #expect((first.ids + SkillLineReader.ids(in: rest)).sorted() == Self.manySkills.keys.sorted())
    }

    /// Each snippet of the endpoint has the words of the query.
    @Test func anItemHasItsSnippet() async throws {
        let fixture = try await Fixture(files: Self.files)
        defer { fixture.remove() }

        let page = try await fixture.page(query: "owner:ann release", first: 1)

        #expect(page.snippets.count == 1 && page.snippets.allSatisfy { $0.contains("release notes") })
    }

    /// A word that only the body of a skill has finds the skill, in the tool
    /// and in the endpoint. The snippet is the sentence with the word.
    @Test func aWordOfTheBodyFindsTheSkill() async throws {
        let filler = String(repeating: "Read the next line. ", count: 100)
        let text = "---\nname: long\ndescription: Do a thing.\n---\n\(filler)Calibrate the zeppelin.\n"
        let fixture = try await Fixture(files: Self.files.merging(["long": text]) { $1 })
        defer { fixture.remove() }

        let page = try await fixture.page(query: "zeppelin", first: Self.wholePage)
        let answer = try await fixture.call(["query": "zeppelin"])

        #expect(page.ids == ["long"])
        #expect(SkillLineReader.ids(in: answer) == ["long"])
        let snippet = try #require(page.snippets.first)
        #expect(snippet == "Calibrate the zeppelin.")
    }

    /// With no `limit`, the pages fit in the text budget, and the cursors give
    /// each skill one time. The model selects the order in the first search
    /// only.
    @Test func thePagesFitInTheBudgetAndGiveEachSkillOneTime() async throws {
        let ids = Self.manySkills.keys.sorted()
        let model = ScriptedLanguageModel(#"{"ids":["\#(ids.joined(separator: #"",""#))"]}"#)
        let fixture = try await Fixture(files: Self.manySkills, model: model)
        defer { fixture.remove() }
        let whole = try await fixture.search.execute(in: fixture.context).text
        let room = whole.count - 1
        let asked = model.calls.count

        var found: [[String]] = []
        var cursor: String?
        repeat {
            let operation = SearchSkill(query: "thing", limit: nil, cursor: cursor)
            let text = try await BudgetedCall.run(op: SearchSkill.opString, room: room) {
                try await operation.execute(in: fixture.context).text
            }
            #expect(text.count <= room)
            found.append(SkillLineReader.ids(in: text))
            cursor = SkillLineReader.cursor(in: text)
        } while cursor != nil && found.count <= ids.count

        #expect(asked == 1 && model.calls.count == asked + 1)
        #expect(found.count > 1 && found.allSatisfy { !$0.isEmpty })
        #expect(found.flatMap(\.self) == ids)
    }

    /// With a `limit`, a page that does not fit shows the skills that fit
    /// whole, and the cursor gives the first skill that was cut.
    @Test func aPageWithALimitThatDoesNotFitGivesTheCursorOfTheFirstSkillCut() async throws {
        let fixture = try await Fixture(files: Self.manySkills)
        defer { fixture.remove() }
        let operation = SearchSkill(query: Self.manyQuery, limit: 4)
        let room = try await operation.execute(in: fixture.context).text.count - 1

        let text = try await BudgetedCall.run(op: SearchSkill.opString, room: room) {
            try await operation.execute(in: fixture.context).text
        }

        let shown = SkillLineReader.ids(in: text)
        let rest = try await SearchSkill(query: Self.manyQuery, limit: 6, cursor: SkillLineReader.cursor(in: text))
            .execute(in: fixture.context).text
        #expect(text.count <= room && !text.contains("[cut: "))
        #expect(shown.count < 4 && !shown.isEmpty)
        #expect((shown + SkillLineReader.ids(in: rest)).sorted() == Self.manySkills.keys.sorted())
    }

    /// Skills with the same long description and the same tag.
    private static let manySkills = Dictionary(
        uniqueKeysWithValues: (1...6).map { number in
            let id = "thing-\(number)"
            let description = "Does thing \(number). " + String(repeating: "It has many steps. ", count: 20)
            return (id, "---\nname: \(id)\ndescription: \(description)\ntags: [many]\n---\nDo it.\n")
        })

    /// A query that finds each skill of ``manySkills``.
    private static let manyQuery = "#many"


    // MARK: - Fixture

    /// One page of `searchSkills`.
    private struct Page {
        let ids: [String]
        let snippets: [String]
        let nextCursor: String?
        let unknownKeys: [String]
    }

    /// A user layer with skills, and the tool with its endpoint.
    private struct Fixture {
        private let root: URL
        let registry: SkillsRegistry
        let context: SkillsToolContext
        let tool: SkillsCatalogTool

        /// A search that finds each skill of ``manySkills``.
        let search = SearchSkill(query: "thing")

        init(files: [String: String], model: ScriptedLanguageModel? = nil) async throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            registry = SkillsRegistry(layers: [DotfolderStack.Layer(source: .user, root: root)], mode: .open)
            context = try await SkillsTool.makeContext(
                registry: registry, mode: model == nil ? .retrieval : .auto, embedder: nil,
                selection: model.map { SelectionConfig(model: $0) }, followReloads: false,
                visibilityPredicate: { $0.isModelVisible }, sandboxProbe: .fixed(false))
            tool = try SkillsTool.make(context: context)
            for (id, text) in files { try write(text, id: id) }
        }

        func file(of id: String) -> URL {
            root.appendingPathComponent(id).appendingPathComponent(SkillDiscovery.skillFileName)
        }

        func write(_ text: String, id: String) throws {
            _ = try LayerFixtureSupport.writeTextFile(text, at: "\(id)/\(SkillDiscovery.skillFileName)", in: root)
            registry.reload()
        }

        func call(_ fields: [String: String], op: String = "search skills") async throws -> String {
            let properties: [(String, any ConvertibleToGeneratedContent)] =
                [("op", op)] + fields.map { ($0.key, $0.value) }
            return try await tool.call(
                arguments: GeneratedContent(properties: properties, uniquingKeysWith: { _, new in new }))
        }

        func run(_ document: String) async throws -> GraphQLTestSupport.Reply {
            let graph = try #require(tool.graphQLEndpoints.first as? SkillsGraph)
            return try await GraphQLTestSupport.reply(to: document, of: graph, viewer: nil)
        }

        func codes(_ document: String) async throws -> [String] {
            try await run(document).codes
        }

        func page(query: String, first: Int) async throws -> Page {
            let text = query.replacingOccurrences(of: "\"", with: "\\\"")
            let reply = try await run(
                "{ searchSkills(query: \"\(text)\", first: \(first)) "
                    + "{ items { item { id } snippets } nextCursor unknownKeys } }")
            let page = try #require(reply.data?["searchSkills"] as? [String: Any])
            let items = try #require(page["items"] as? [[String: Any]])
            return Page(
                ids: items.compactMap { ($0["item"] as? [String: Any])?["id"] as? String },
                snippets: items.flatMap { $0["snippets"] as? [String] ?? [] },
                nextCursor: page["nextCursor"] as? String, unknownKeys: page["unknownKeys"] as? [String] ?? [])
        }

        func remove() {
            LayerFixtureSupport.removeDirectories([root])
        }
    }
}

extension SearchSkillOutput {
    /// The text of the outcome, the one that the model reads.
    var text: String {
        switch self {
        case .success(let text), .corrective(let text): text
        }
    }
}
