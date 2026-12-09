import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// Each list and search of the tool gives pages of ``ListPaging/defaultSize`` items
/// with a cursor.
struct PageTests {
    /// The count of skills of the fixture: more than two pages.
    private static let skillCount = 23

    /// The count of files of the skill `files`.
    private static let fileCount = 23

    /// The ids of the skills of the fixture, in id order.
    private static let ids = (1...skillCount).map { String(format: "skill-%02d", $0) }

    /// A registry with ``skillCount`` skills. The skill `skill-01` has
    /// ``fileCount`` files.
    private struct Fixture {
        let root: URL
        let context: SkillsToolContext

        init() throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            for id in PageTests.ids {
                try ReloadTestSupport.writeSkillFile(id: id, in: root, extraFrontmatter: "tags: [paged]\n")
            }
            for id in PageTests.ids.prefix(PageTests.skillCount / 2) {
                _ = try LayerFixtureSupport.writeTextFile(
                    "---\nname: other-name\ndescription: Does it.\ntags: [paged]\n---\nDo it.\n", at: "\(id)/SKILL.md", in: root)
            }
            for number in 1...PageTests.fileCount {
                _ = try LayerFixtureSupport.writeTextFile(
                    "content", at: String(format: "skill-01/file-%02d.txt", number), in: root)
            }
            context = try FixtureLibrary.makeSkillsToolContext(registry: SkillsRegistry(roots: [root], mode: .open))
        }

        func remove() {
            LayerFixtureSupport.removeDirectories([root])
        }
    }

    /// Follows the cursors of an operation from the first page to the last.
    ///
    /// - Parameter page: Gives the text and the items of the page after a
    ///   cursor.
    /// - Returns: The items of each page.
    private static func pages(
        _ page: (String?) async throws -> (text: String, items: [String])
    ) async throws -> [[String]] {
        var pages: [[String]] = []
        var cursor: String?
        repeat {
            let answer = try await page(cursor)
            pages.append(answer.items)
            cursor = SkillLineReader.cursor(in: answer.text)
        } while cursor != nil && pages.count <= Self.skillCount
        return pages
    }

    // MARK: - The default page

    @Test func listSkillsGivesPagesOfTenAndEachSkillOneTime() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let pages = try await Self.pages { cursor in
            let text = try await ListSkill(filter: nil, limit: nil, cursor: cursor).execute(in: fixture.context)
            return (text, SkillLineReader.ids(in: text))
        }

        #expect(pages.map { $0.count } == [10, 10, 3])
        #expect(pages.flatMap { $0 } == Self.ids)
    }

    @Test func searchSkillsGivesPagesOfTenAndEachSkillOneTime() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let pages = try await Self.pages { cursor in
            let text = try await SearchSkill(query: "#paged", limit: nil, cursor: cursor)
                .execute(in: fixture.context).text
            return (text, SkillLineReader.ids(in: text))
        }

        #expect(pages.map { $0.count } == [10, 10, 3])
        #expect(pages.flatMap { $0 }.sorted() == Self.ids)
    }

    @Test func listResourceGivesPagesOfTenAndEachFileOneTime() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        var pages: [[String]] = []
        var cursor: String?
        repeat {
            guard case .success(let result) = try await ListResource(id: "skill-01", limit: nil, cursor: cursor)
                .execute(in: fixture.context)
            else { Issue.record("a page must be a success"); return }
            #expect(result.total == Self.fileCount)
            pages.append(result.resources.map(\.path))
            cursor = result.nextCursor
        } while cursor != nil && pages.count <= Self.fileCount

        #expect(pages.map { $0.count } == [10, 10, 3])
        #expect(pages.flatMap { $0 } == (1...Self.fileCount).map { String(format: "file-%02d.txt", $0) })
    }

    // MARK: - show skill with no id

    /// `show skill` with no id gives the first page of `list skills`: the
    /// same 10 skills and the same cursor (decision of the user, 2026-12-07).
    /// The shared tool of FoundationModelsExtras gives it, thus the call goes
    /// through the tool. A blank id is not an absent id: it gives `NOT_FOUND`.
    @Test func showSkillWithNoIDGivesTheFirstPageOfTheList() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let tool = try SkillsTool.make(context: fixture.context)

        let shown = try await tool.call(arguments: ToolArguments.generatedContent(["op": ShowSkill.opString]))
        let listed = try await tool.call(arguments: ToolArguments.generatedContent(["op": ListSkill.opString]))
        let blank = try await tool.call(arguments: ToolArguments.generatedContent(["op": ShowSkill.opString, "id": ""]))

        #expect(shown == listed)
        #expect(SkillLineReader.ids(in: shown) == Array(Self.ids.prefix(ListPaging.defaultSize)))
        #expect(SkillLineReader.cursor(in: shown) != nil)
        #expect(blank.isToolAnswer(code: "NOT_FOUND"))
    }

    // MARK: - A wrong limit or cursor

    @Test func aWrongLimitOrCursorGivesACode() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(try await ListSkill(filter: nil, limit: 0, cursor: nil).execute(in: fixture.context)
            .isToolAnswer(code: "INVALID_PAGE_SIZE"))
        #expect(try await ListSkill(filter: nil, limit: nil, cursor: "no").execute(in: fixture.context)
            .isToolAnswer(code: "INVALID_CURSOR"))
        #expect(try await SearchSkill(query: "#paged", limit: 0, cursor: nil).execute(in: fixture.context).text
            .isToolAnswer(code: "INVALID_PAGE_SIZE"))
        guard case .corrective(let text) = try await ListResource(id: "skill-01", limit: nil, cursor: "no")
            .execute(in: fixture.context)
        else { Issue.record("a wrong cursor must be a corrective"); return }
        #expect(text.isToolAnswer(code: "INVALID_CURSOR"))
    }

    /// The cursor names the last item. When that item is gone, the cursor is
    /// not valid; when another item is gone, the next page does not move.
    @Test func aCursorFollowsItsItem() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let first = try await ListSkill(filter: nil, limit: nil, cursor: nil).execute(in: fixture.context)
        let cursor = try #require(SkillLineReader.cursor(in: first))

        try FileManager.default.removeItem(at: fixture.root.appendingPathComponent(Self.ids[0]))
        fixture.context.registry.reload()
        let second = try await ListSkill(filter: nil, limit: nil, cursor: cursor).execute(in: fixture.context)
        #expect(SkillLineReader.ids(in: second).first == Self.ids[10])

        try FileManager.default.removeItem(at: fixture.root.appendingPathComponent(Self.ids[9]))
        fixture.context.registry.reload()
        let gone = try await ListSkill(filter: nil, limit: nil, cursor: cursor).execute(in: fixture.context)
        #expect(gone.isToolAnswer(code: "INVALID_CURSOR"))
    }

    // MARK: - The text budget

    /// A page that does not fit shows the skills that fit whole, and the
    /// cursor gives the first skill that was cut.
    @Test func aPageThatDoesNotFitGivesTheCursorOfTheFirstSkillThatWasCut() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let room = try await ListSkill(filter: nil, limit: 4, cursor: nil).execute(in: fixture.context).count

        let pages = try await Self.pages { cursor in
            let text = try await BudgetedCall.run(op: ListSkill.opString, room: room) {
                try await ListSkill(filter: nil, limit: nil, cursor: cursor).execute(in: fixture.context)
            }
            #expect(text.count <= room && !text.contains("[cut: "))
            return (text, SkillLineReader.ids(in: text))
        }

        #expect(pages.first.map { $0.count < ListPaging.defaultSize && !$0.isEmpty } == true)
        #expect(pages.flatMap { $0 } == Self.ids)
    }

    /// A page always shows one item. When it does not fit, its text has the
    /// mark of the cut, and the cursor follows it.
    @Test func aFirstItemThatDoesNotFitIsCutAndTheCursorFollowsIt() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let room = try await ListSkill(filter: nil, limit: 1, cursor: nil).execute(in: fixture.context).count - 1

        let text = try await BudgetedCall.run(op: ListSkill.opString, room: room) {
            try await ListSkill(filter: nil, limit: nil, cursor: nil).execute(in: fixture.context)
        }
        let next = try await ListSkill(filter: nil, limit: 1, cursor: SkillLineReader.cursor(in: text))
            .execute(in: fixture.context)

        #expect(text.count <= room && text.contains("[cut: "))
        #expect(SkillLineReader.ids(in: next) == [Self.ids[1]])
    }

    // MARK: - The endpoint

    /// The list `skills` and its alias `listSkills` each pass the page check
    /// of FoundationModelsExtras over ``GraphQLPageConformance/itemCount``
    /// skills. The check resolves an alias to its canonical field through the
    /// `nameRules` of the endpoint, thus it does not count `skills` as another
    /// list of `listSkills`.
    /// The check reads a flat id of each item, thus it cannot read the pages
    /// of `searchSkills`, whose items hold the skill in `item`.
    @Test(arguments: ["skills", "listSkills"])
    func theListsOfTheEndpointPassThePageCheck(list: String) async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { LayerFixtureSupport.removeDirectories([root]) }
        for number in 1...GraphQLPageConformance.itemCount {
            try ReloadTestSupport.writeSkillFile(
                id: String(format: "skill-%02d", number), in: root, extraFrontmatter: "tags: [paged]\n")
        }
        let context = try FixtureLibrary.makeSkillsToolContext(registry: SkillsRegistry(roots: [root], mode: .open))
        let endpoint = try #require(try SkillsTool.make(context: context).graphQLEndpoints.first)

        let problems = await GraphQLPageConformance.problems(
            ofList: list, on: endpoint, otherValues: ["filter": ##""#paged""##],
            otherLists: Self.otherLists(resourceID: "skill-01"))
        #expect(problems == [])
    }

    /// The arguments of each other list field of the endpoint that requires
    /// some, for the check of the list of a cursor: a cursor of one list must
    /// give `INVALID_CURSOR` in each other list.
    ///
    /// - Parameter resourceID: The id of a skill that loads, for
    ///   `listResources`.
    /// - Returns: The arguments of `searchSkills` and `listResources`.
    private static func otherLists(resourceID: String) -> [String: String] {
        ["searchSkills": #"query: "paged""#, "listResources": #"id: "\#(resourceID)""#]
    }

    /// The skill that loads in the fixture of the diagnostics.
    private static let liveSkillID = "live-skill"

    // MARK: - The diagnostics

    /// `list diagnostics` gives pages of 10 with a cursor, each finding one
    /// time, and the query `diagnostics` passes the page check of
    /// FoundationModelsExtras. Each of the 11 skills does not load, thus each
    /// gives one finding with its own id.
    @Test func theDiagnosticsGivePagesOfTen() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { LayerFixtureSupport.removeDirectories([root]) }
        let brokenIDs = (1...GraphQLPageConformance.itemCount).map { String(format: "broken-%02d", $0) }
        for id in brokenIDs {
            _ = try LayerFixtureSupport.writeTextFile("---\nname: [unterminated\n---\nBody.\n", at: "\(id)/SKILL.md", in: root)
        }
        // One skill that loads, for the list `listResources` of the check of
        // the other lists. It gives no finding.
        try ReloadTestSupport.writeSkillFile(id: Self.liveSkillID, in: root)
        let context = try FixtureLibrary.makeSkillsToolContext(registry: SkillsRegistry(roots: [root], mode: .open))
        let endpoint = try #require(try SkillsTool.make(context: context).graphQLEndpoints.first)

        let pages = try await Self.pages { cursor in
            let text = try await ListDiagnostics(limit: nil, cursor: cursor).execute(in: context)
            return (text, brokenIDs.filter { text.contains("`\($0)`") })
        }

        #expect(pages.map(\.count) == [10, 1])
        #expect(pages.flatMap { $0 }.sorted() == brokenIDs)
        #expect(
            await GraphQLPageConformance.problems(
                ofList: "diagnostics", on: endpoint, otherLists: Self.otherLists(resourceID: Self.liveSkillID)) == [])
        #expect(try await ListDiagnostics(limit: 0, cursor: nil).execute(in: context).isToolAnswer(code: "INVALID_PAGE_SIZE"))
        #expect(try await ListDiagnostics(limit: nil, cursor: "no").execute(in: context).isToolAnswer(code: "INVALID_CURSOR"))
    }
}
