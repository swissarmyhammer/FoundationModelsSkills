import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The `path` field of the `Skill` object of the `skills` endpoint: the
/// absolute path of the `SKILL.md` that gives the skill (TestudoApp card
/// ^gnk3rh8, Reveal in Finder in the inspector of a skill).
///
/// Each test uses ``Fixture``: one temporary root for each layer (defaults,
/// user, project and one marketplace), with one skill of its own in each
/// layer, and one skill in both the user and the project layer.
struct SkillsGraphPathTests {
    // MARK: - Constants

    /// The skill that only the defaults layer holds.
    private static let defaultsSkillID = "from-defaults"

    /// The skill that only the user layer holds.
    private static let userSkillID = "from-user"

    /// The skill that only the project layer holds.
    private static let projectSkillID = "from-project"

    /// The skill that only the marketplace layer holds.
    private static let marketplaceSkillID = "from-marketplace"

    /// The skill that the user layer and the project layer both hold. The
    /// project layer wins.
    private static let sharedSkillID = "shared"

    /// The file name of a skill.
    private static let skillFileName = "SKILL.md"

    // MARK: - Tests

    /// The skill of each layer gives the absolute path of its own
    /// `SKILL.md`, the marketplace skill included.
    @Test func eachSkillGivesThePathOfItsSkillFile() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let paths = try await fixture.paths()

        #expect(paths[Self.defaultsSkillID] == Self.skillFile(of: Self.defaultsSkillID, in: fixture.defaultsRoot))
        #expect(paths[Self.userSkillID] == Self.skillFile(of: Self.userSkillID, in: fixture.userRoot))
        #expect(paths[Self.projectSkillID] == Self.skillFile(of: Self.projectSkillID, in: fixture.projectRoot))
        #expect(
            paths[Self.marketplaceSkillID]
                == Self.skillFile(of: Self.marketplaceSkillID, in: fixture.marketplaceRoot))
    }

    /// A skill that two layers hold gives the path of the `SKILL.md` of the
    /// layer that wins.
    @Test func aSkillInTwoLayersGivesThePathOfTheWinningLayer() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let paths = try await fixture.paths()

        #expect(paths[Self.sharedSkillID] == Self.skillFile(of: Self.sharedSkillID, in: fixture.projectRoot))
    }

    /// `skill(id:)` gives the same path as `skills`.
    @Test func skillOfAnIDGivesThePath() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let json = try await fixture.graph.execute(
            query: "{ skill(id: \"\(Self.userSkillID)\") { path } }", variables: [:], operationName: nil,
            viewer: nil)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let skill = try #require((object["data"] as? [String: Any])?["skill"] as? [String: Any])
        let path = try #require(skill["path"] as? String)

        #expect(Self.resolved(path) == Self.skillFile(of: Self.userSkillID, in: fixture.userRoot))
    }

    // MARK: - Helpers

    /// The resolved absolute path of the `SKILL.md` of `id` in `root`.
    ///
    /// - Parameters:
    ///   - id: The skill id.
    ///   - root: The layer root.
    /// - Returns: The path, with the symbolic links resolved.
    private static func skillFile(of id: String, in root: URL) -> String {
        resolved(
            root.appendingPathComponent(id, isDirectory: true).appendingPathComponent(skillFileName).path)
    }

    /// A path with its symbolic links resolved, so `/var` and `/private/var`
    /// compare equal.
    ///
    /// - Parameter path: An absolute path.
    /// - Returns: The resolved path.
    fileprivate static func resolved(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    // MARK: - Fixture

    /// One root for each layer, and the endpoint over a registry of them.
    private struct Fixture {
        /// The root of the defaults layer.
        let defaultsRoot: URL

        /// The root of the user layer.
        let userRoot: URL

        /// The root of the project layer.
        let projectRoot: URL

        /// The root of the marketplace layer.
        let marketplaceRoot: URL

        /// The endpoint under test.
        let graph: SkillsGraph

        /// Writes the skills of each layer, and builds the endpoint.
        ///
        /// - Throws: Whatever the directory, a file write, or the schema
        ///   builder throws.
        init() throws {
            defaultsRoot = try HotReloadTestSupport.makeTempDirectory()
            userRoot = try HotReloadTestSupport.makeTempDirectory()
            projectRoot = try HotReloadTestSupport.makeTempDirectory()
            marketplaceRoot = try HotReloadTestSupport.makeTempDirectory()
            try ReloadTestSupport.writeSkillFile(id: SkillsGraphPathTests.defaultsSkillID, in: defaultsRoot)
            try ReloadTestSupport.writeSkillFile(id: SkillsGraphPathTests.userSkillID, in: userRoot)
            try ReloadTestSupport.writeSkillFile(id: SkillsGraphPathTests.projectSkillID, in: projectRoot)
            try ReloadTestSupport.writeSkillFile(id: SkillsGraphPathTests.marketplaceSkillID, in: marketplaceRoot)
            try ReloadTestSupport.writeSkillFile(id: SkillsGraphPathTests.sharedSkillID, in: userRoot)
            try ReloadTestSupport.writeSkillFile(id: SkillsGraphPathTests.sharedSkillID, in: projectRoot)

            let provider = FakeMarketplaceProvider(layers: [
                MarketplaceTestSupport.makeMarketplaceLayer(root: marketplaceRoot, id: "market", sha: "1a2b3c4")
            ])
            var stack = DotfolderStack(name: "skills", workingDirectory: projectRoot, environment: [:])
            stack.layers = [
                DotfolderStack.Layer(source: .defaults, root: defaultsRoot),
                DotfolderStack.Layer(source: .user, root: userRoot),
                DotfolderStack.Layer(source: .project, root: projectRoot),
            ]
            graph = try SkillsGraph(registry: SkillsRegistry(marketplaces: provider, stack: stack, mode: .open, watch: .none))
        }

        /// The resolved `path` of each skill of `skills`, by id.
        ///
        /// - Returns: The paths.
        /// - Throws: An error of the endpoint, of the parse, or a failure of
        ///   `#require`.
        func paths() async throws -> [String: String] {
            let json = try await graph.execute(
                query: "{ skills { items { id path } } }", variables: [:], operationName: nil, viewer: nil)
            let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
            #expect(object["errors"] == nil || (object["errors"] as? [Any])?.isEmpty == true)
            let page = try #require((object["data"] as? [String: Any])?["skills"] as? [String: Any])
            let skills = try #require(page["items"] as? [[String: Any]])
            var paths: [String: String] = [:]
            for skill in skills {
                let id = try #require(skill["id"] as? String)
                let path = try #require(skill["path"] as? String)
                #expect(path.hasPrefix("/"), "the path of \(id) is not absolute: \(path)")
                paths[id] = SkillsGraphPathTests.resolved(path)
            }
            return paths
        }

        /// Deletes each temporary root.
        func remove() {
            for root in [defaultsRoot, userRoot, projectRoot, marketplaceRoot] {
                try? FileManager.default.removeItem(at: root)
            }
        }
    }
}
