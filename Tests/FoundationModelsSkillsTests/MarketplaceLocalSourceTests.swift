import FolderWatch
import FolderWatchTestSupport
import Foundation
import FoundationModelsExtras
import MarketplaceFixtures
import Testing

@testable import FoundationModelsSkills

/// Tests for the two sources of ``MarketplaceStore`` that need no network: a
/// `file://` folder that the store reads directly and watches as a local
/// layer, and the read-only seed folder that serves a git marketplace when
/// the cache holds none.
struct MarketplaceLocalSourceTests {
    /// The skill id that every fixture holds.
    private static let skillID = MarketplaceTestSupport.fixtureSkillID

    // MARK: - The file:// layer

    @Test func aLocalFolderSourceServesItsSkillsWithNoCacheFolderAndNoNetwork() async throws {
        let folder = try Self.makeLocalMarketplace(body: "local folder body")
        defer { try? FileManager.default.removeItem(at: folder) }
        let transport = RecordingGitTransport()
        let fixture = try MarketplaceStoreFixture(
            sources: [MarketplaceSource(Self.url(ofFolder: folder))], transport: transport)

        await fixture.store.start()

        let layer = try #require(fixture.store.marketplaceLayers().first)
        #expect(layer.layer.root.path == folder.appendingPathComponent("skills").path)
        #expect(layer.isWatchable, "a folder on this computer is watched as a local layer")
        #expect(try await fixture.makeRegistry().call(id: Self.skillID).contains("local folder body"))
        #expect(await transport.remoteHeadCount == 0)
        #expect(await transport.fetchCount == 0)
        #expect(try Self.entryCount(ofDirectory: fixture.cacheDirectory) == 0)
    }

    @Test func aPathFieldNamesTheFolderOfTheLayerUnderTheLocalRoot() async throws {
        let folder = try MarketplaceTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let inner = folder.appendingPathComponent("library", isDirectory: true)
        try ReloadTestSupport.writeSkillFile(id: Self.skillID, in: inner, body: "library body")
        let fixture = try MarketplaceStoreFixture(
            sources: [MarketplaceSource(Self.url(ofFolder: folder), path: "library")])

        let layer = try #require(fixture.store.marketplaceLayers().first)
        #expect(layer.layer.root.path == inner.path)
        #expect(try await fixture.makeRegistry().call(id: Self.skillID).contains("library body"))
    }

    @Test func aSelectionOtherThanAllOverALocalFolderGivesADiagnosticAndIsIgnored() async throws {
        let folder = try Self.makeLocalMarketplace(body: "local folder body")
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = MarketplaceSource(Self.url(ofFolder: folder), select: .skills(["other"]))
        let fixture = try MarketplaceStoreFixture(sources: [source])

        #expect(try await fixture.makeRegistry().call(id: Self.skillID).contains("local folder body"))
        #expect(
            fixture.store.diagnostics.contains {
                $0.severity == .warning && $0.message.contains("select")
            })
    }

    // MARK: - The watched file:// root

    /// The roots that the registry of `anEditUnderALocalFolderSourceGivesExactlyOneReload`
    /// watches: the root of the local folder source and the local project
    /// root of the fixture.
    private static let watchedRootCount = 2

    @Test func anEditUnderALocalFolderSourceGivesExactlyOneReload() async throws {
        let folder = try Self.makeLocalMarketplace(body: "local folder body")
        defer { try? FileManager.default.removeItem(at: folder) }
        let fixture = try MarketplaceStoreFixture(
            sources: [MarketplaceSource(Self.url(ofFolder: folder))])
        let watch = ReloadTestSupport.GivenWatch()
        let registry = fixture.makeRegistry(folderWatcher: watch.watcher)
        try await watch.makeLive(rootCount: Self.watchedRootCount, of: registry)

        let skills = folder.appendingPathComponent("skills", isDirectory: true)
        try ReloadTestSupport.writeSkillFile(id: Self.skillID, in: skills, body: "local folder body v2")

        await watch.read(changeAt: skills, of: registry)
        ReloadTestSupport.expectPublications(1, of: registry)
        #expect(try await registry.call(id: Self.skillID).contains("local folder body v2"))
    }

    @Test func aCacheBackedMarketplaceLayerIsNotWatched() throws {
        let repository = try GitFixtureRepository()
        try repository.commit(files: MarketplaceTestSupport.skillTree(body: "git body"))
        let fixture = try MarketplaceStoreFixture(sources: [MarketplaceSource(repository.url)])

        let layer = try #require(fixture.store.marketplaceLayers().first)
        #expect(
            !layer.isWatchable,
            "a snapshot swap sends no reliable event, thus the cache root reloads on layerUpdates only")
    }

    /// The watch of a registry watches the local roots and not the root of
    /// a cache-backed marketplace layer, which reloads on `layerUpdates`
    /// only. The test reads the folders of the stream that the watcher
    /// started, with the events of the test and no real FSEvents stream.
    @Test func aMarketplaceRootThatIsNotWatchableIsNotInTheWatch() async throws {
        let root = try MarketplaceTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let localRoot = try MarketplaceTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: localRoot) }
        try ReloadTestSupport.writeSkillFile(id: Self.skillID, in: root, body: "marketplace body")
        let provider = FakeMarketplaceProvider(
            layers: [MarketplaceTestSupport.makeMarketplaceLayer(root: root, id: "cached", sha: "sha-1")])
        var stack = DotfolderStack(name: "skills", workingDirectory: localRoot, environment: [:])
        stack.layers = [DotfolderStack.Layer(source: .project, root: localRoot)]
        let events = GivenFolderEvents()
        let watcher = FolderWatcher(
            events: events, clock: GivenClock())
        let registry = SkillsRegistry(marketplaces: provider, stack: stack, mode: .open, folderWatcher: watcher)

        _ = await events.nextMarker()
        await registry.stopWatching()

        let watched = Set(events.startedPaths.flatMap { $0 })
        #expect(watched.contains(FolderWatcher.eventPath(of: localRoot)))
        #expect(!watched.contains(FolderWatcher.eventPath(of: root)))
    }

    // MARK: - The read-only seed folder

    @Test func aSeedEntryServesTheLayerWhenTheCacheHasNone() async throws {
        let seed = try await SeedFixture()

        let layer = try #require(seed.store.marketplaceLayers().first)
        #expect(layer.provenance.sha == seed.seededSha)
        #expect(layer.layer.root.path.hasPrefix(seed.seedDirectory.path))
        #expect(try await seed.fixture.makeRegistry().call(id: Self.skillID).contains("seed body"))
    }

    @Test func anUpdateOfASeedEntryWritesNothingAndGivesADiagnostic() async throws {
        let seed = try await SeedFixture()
        try seed.repository.commit(files: MarketplaceTestSupport.skillTree(body: "seed body v2"))

        let events = await seed.store.update()

        #expect(events.isEmpty)
        #expect(seed.store.marketplaceLayers().first?.provenance.sha == seed.seededSha)
        #expect(try seed.installedSeedShas() == [seed.seededSha])
        #expect(try Self.entryCount(ofDirectory: seed.fixture.cacheDirectory) == 0)
        // A client matches on the code, never on the text of a finding.
        #expect(seed.store.diagnostics.contains { $0.severity == .advisory && $0.code == .readOnlySeed })
    }

    // MARK: - Support

    /// One store over a git source that only the seed folder serves.
    ///
    /// The fixture installs one commit into a seed folder with a store of its
    /// own, and then builds the store under test over an empty cache whose
    /// environment names that seed folder.
    private struct SeedFixture {
        /// The repository that both stores read.
        let repository: GitFixtureRepository

        /// The read-only seed folder, in the cache layout.
        let seedDirectory: URL

        /// The commit that the seed folder holds.
        let seededSha: String

        /// The store under test, with its own empty cache.
        let fixture: MarketplaceStoreFixture

        /// The store under test.
        var store: MarketplaceStore {
            fixture.store
        }

        /// Seeds the folder and builds the store under test.
        ///
        /// - Throws: The error of a folder write, of the repository, or of the
        ///   install.
        init() async throws {
            repository = try GitFixtureRepository()
            seededSha = try repository.commit(files: MarketplaceTestSupport.skillTree(body: "seed body"))
            seedDirectory = try WatcherTestSupport.makeTempDirectory()
            let source = MarketplaceSource(repository.url)
            let seeding = try MarketplaceStoreFixture(sources: [source], cacheDirectory: seedDirectory)
            await seeding.store.start()
            fixture = try MarketplaceStoreFixture(
                sources: [source], environment: [MarketplaceStore.seedDirectoryVariable: seedDirectory.path])
        }

        /// The commits that the seed folder holds.
        ///
        /// - Returns: The commits, in order.
        /// - Throws: The error of the folder read.
        func installedSeedShas() throws -> [String] {
            let marketplaces = try FileManager.default.contentsOfDirectory(
                at: seedDirectory, includingPropertiesForKeys: nil)
            return try marketplaces.flatMap { folder -> [String] in
                let snapshots = folder.appendingPathComponent("snapshots", isDirectory: true)
                return FileManager.default.fileExists(atPath: snapshots.path)
                    ? try FileManager.default.contentsOfDirectory(atPath: snapshots.path).sorted() : []
            }
        }
    }

    /// Makes a folder in the layout of a local marketplace: one skill under
    /// `skills`.
    ///
    /// - Parameter body: The body of the skill.
    /// - Returns: The new folder.
    /// - Throws: The error of a folder or file write.
    private static func makeLocalMarketplace(body: String) throws -> URL {
        let folder = try MarketplaceTestSupport.makeTempDirectory()
        try ReloadTestSupport.writeSkillFile(
            id: skillID, in: folder.appendingPathComponent("skills", isDirectory: true), body: body)
        return folder
    }

    /// The `file://` URL of a folder.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: The URL, with no `.git` suffix, thus a local folder source.
    private static func url(ofFolder folder: URL) -> String {
        "file://\(folder.path)"
    }

    /// How many items a directory holds.
    ///
    /// - Parameter directory: The directory to read.
    /// - Returns: The number of items, or zero when the directory is not
    ///   there.
    /// - Throws: The error of the folder read.
    private static func entryCount(ofDirectory directory: URL) throws -> Int {
        FileManager.default.fileExists(atPath: directory.path)
            ? try FileManager.default.contentsOfDirectory(atPath: directory.path).count : 0
    }
}
