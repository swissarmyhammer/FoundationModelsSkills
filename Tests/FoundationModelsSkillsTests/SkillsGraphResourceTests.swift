import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The queries `listResources` and `readResource` of the `skills` endpoint:
/// the same rows and the same content as `list resource` and
/// `read resource` of the tool.
struct SkillsGraphResourceTests {
    /// The skill with ``GraphQLPageConformance/itemCount`` text files.
    private static let pagedID = "paged"

    /// The skill that is off.
    private static let offID = "off"

    /// The text file that the reads use.
    private static let textPath = "references/guide.md"

    /// The text of ``textPath``: four lines.
    private static let text = "one\ntwo\nthree\nfour\n"

    /// The binary file of the skill ``pagedID``.
    private static let binaryPath = "assets/logo.bin"

    /// The bytes of ``binaryPath``: not UTF-8.
    private static let binaryBytes = Data([0xFF, 0xFE, 0x00, 0x01])

    /// A registry with the two skills, and its tool context and endpoint.
    private struct Fixture {
        let root: URL
        let context: SkillsToolContext
        let graph: SkillsGraph

        init() throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            try ReloadTestSupport.writeSkillFile(id: SkillsGraphResourceTests.pagedID, in: root)
            try ReloadTestSupport.writeSkillFile(
                id: SkillsGraphResourceTests.offID, in: root, extraFrontmatter: "enabled: false\n")
            _ = try LayerFixtureSupport.writeTextFile(
                SkillsGraphResourceTests.text, at: "\(SkillsGraphResourceTests.pagedID)/\(SkillsGraphResourceTests.textPath)",
                in: root)
            _ = try LayerFixtureSupport.writeTextFile(
                SkillsGraphResourceTests.text, at: "\(SkillsGraphResourceTests.offID)/\(SkillsGraphResourceTests.textPath)",
                in: root)
            let binaryFile = root.appendingPathComponent(
                "\(SkillsGraphResourceTests.pagedID)/\(SkillsGraphResourceTests.binaryPath)")
            try FileManager.default.createDirectory(
                at: binaryFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try SkillsGraphResourceTests.binaryBytes.write(to: binaryFile)
            // The text file and the binary file are two of the files; these
            // make the count of the page check.
            for number in 1...(GraphQLPageConformance.itemCount - 2) {
                _ = try LayerFixtureSupport.writeTextFile(
                    "content", at: String(format: "\(SkillsGraphResourceTests.pagedID)/scripts/file-%02d.sh", number),
                    in: root)
            }
            context = try FixtureLibrary.makeSkillsToolContext(registry: SkillsRegistry(roots: [root], mode: .open))
            graph = try #require(try SkillsTool.make(context: context).graphQLEndpoints.first as? SkillsGraph)
        }

        func reply(_ query: String) async throws -> GraphQLTestSupport.Reply {
            try await GraphQLTestSupport.reply(to: query, of: graph, viewer: nil)
        }

        func remove() {
            LayerFixtureSupport.removeDirectories([root])
        }
    }

    // MARK: - listResources

    /// `listResources` passes the page check of FoundationModelsExtras.
    @Test func listResourcesPassesThePageCheck() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(
            await GraphQLPageConformance.problems(
                ofList: "listResources", on: fixture.graph, id: "path", arguments: #"id: "\#(Self.pagedID)""#) == [])
    }

    /// `listResources` gives the rows and the total of `list resource`.
    @Test func listResourcesGivesTheRowsOfTheTool() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        guard case .success(let tool) = try await ListResource(id: Self.pagedID).execute(in: fixture.context) else {
            Issue.record("list resource must give a success")
            return
        }
        let reply = try await fixture.reply(
            #"{ listResources(id: "\#(Self.pagedID)") { items { path kind bytes executable } nextCursor total } }"#)
        let page = try #require(reply.data?["listResources"] as? [String: Any])
        let items = try #require(page["items"] as? [[String: Any]])

        #expect(reply.codes.isEmpty)
        #expect(page["total"] as? Int == tool.total)
        // The text of a cursor of Extras 4f2922f has no fixed key order, thus
        // the test compares the next pages, not the texts of the cursors.
        let toolCursor = try #require(tool.nextCursor)
        let graphCursor = try #require(page["nextCursor"] as? String)
        guard case .success(let toolNext) = try await ListResource(id: Self.pagedID, limit: nil, cursor: toolCursor)
            .execute(in: fixture.context)
        else {
            Issue.record("list resource must give a success")
            return
        }
        let nextReply = try await fixture.reply(
            #"{ listResources(id: "\#(Self.pagedID)", after: "\#(graphCursor)") { items { path } } }"#)
        let nextItems = try #require((nextReply.data?["listResources"] as? [String: Any])?["items"] as? [[String: Any]])
        #expect(nextItems.map { $0["path"] as? String } == toolNext.resources.map(\.path))
        #expect(items.map { $0["path"] as? String } == tool.resources.map(\.path))
        #expect(items.map { $0["kind"] as? String } == tool.resources.map(\.kind))
        #expect(items.map { $0["bytes"] as? Int } == tool.resources.map(\.bytes))
        #expect(items.map { $0["executable"] as? Bool } == tool.resources.map(\.executable))
    }

    /// The endpoint gives the files of a skill that is off, as `skill(id:)`
    /// gives the skill. The model does not see that skill.
    @Test func listResourcesGivesTheFilesOfASkillThatIsOff() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.reply(#"{ listResources(id: "\#(Self.offID)") { items { path } } }"#)
        let page = try #require(reply.data?["listResources"] as? [String: Any])

        #expect((page["items"] as? [[String: Any]])?.map { $0["path"] as? String } == [Self.textPath])
    }

    /// An unknown id gives `NOT_FOUND`.
    @Test func listResourcesOfAnUnknownIDGivesNotFound() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(try await fixture.reply(#"{ listResources(id: "nope") { total } }"#).codes == ["NOT_FOUND"])
    }

    // MARK: - readResource

    /// `readResource` gives the content of `read resource`, for a window of
    /// lines and for the whole file.
    @Test(arguments: [(start: Int?.none, end: Int?.none), (start: 2, end: 3)])
    func readResourceGivesTheContentOfTheTool(start: Int?, end: Int?) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        guard
            case .success(let tool) = try await ReadResource(id: Self.pagedID, path: Self.textPath, start: start, end: end)
                .execute(in: fixture.context)
        else {
            Issue.record("read resource must give a success")
            return
        }
        let window = [start.map { "start: \($0)" }, end.map { "end: \($0)" }].compactMap(\.self)
        let arguments = ([#"id: "\#(Self.pagedID)""#, #"path: "\#(Self.textPath)""#] + window).joined(separator: ", ")
        let reply = try await fixture.reply(
            "{ readResource(\(arguments)) { id path content start end totalLines binary absolutePath byteSize } }")
        let content = try #require(reply.data?["readResource"] as? [String: Any])

        #expect(reply.codes.isEmpty)
        #expect(content["id"] as? String == tool.id)
        #expect(content["path"] as? String == tool.path)
        #expect(content["content"] as? String == tool.content)
        #expect(content["start"] as? Int == tool.start)
        #expect(content["end"] as? Int == tool.end)
        #expect(content["totalLines"] as? Int == tool.totalLines)
        #expect(content["binary"] as? Bool == false)
        #expect(content["absolutePath"] is NSNull)
    }

    /// A binary file gives its absolute path and its size, as in the tool.
    @Test func readResourceOfABinaryFileGivesItsPathAndSize() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        guard
            case .success(let tool) = try await ReadResource(id: Self.pagedID, path: Self.binaryPath)
                .execute(in: fixture.context)
        else {
            Issue.record("read resource must give a success")
            return
        }
        let reply = try await fixture.reply(
            #"{ readResource(id: "\#(Self.pagedID)", path: "\#(Self.binaryPath)") { binary absolutePath byteSize } }"#)
        let content = try #require(reply.data?["readResource"] as? [String: Any])

        #expect(content["binary"] as? Bool == true)
        #expect(content["absolutePath"] as? String == tool.absolutePath)
        #expect(content["byteSize"] as? Int == Self.binaryBytes.count)
    }

    /// An unknown id or file gives `NOT_FOUND`, and a path outside the skill
    /// gives `INVALID_SKILL`.
    @Test(arguments: [
        (id: "nope", path: textPath, code: "NOT_FOUND"),
        (id: pagedID, path: "references/none.md", code: "NOT_FOUND"),
        (id: pagedID, path: "../off/SKILL.md", code: "INVALID_SKILL"),
    ])
    func aWrongReadGivesACode(id: String, path: String, code: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.reply(#"{ readResource(id: "\#(id)", path: "\#(path)") { content } }"#)

        #expect(reply.codes == [code])
    }
}
