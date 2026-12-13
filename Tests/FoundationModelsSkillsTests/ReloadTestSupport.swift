import DotfolderWatchTestSupport
import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// Shared reload/watcher test-support helpers: the watch over the changes
/// that the test gives (`GivenWatch`), the count of the `onReload`
/// publications, the feed of a search agent, and the `SKILL.md`
/// fixture-writing helpers -- each previously reimplemented in parallel
/// across `HotReloadTests` and `SkillsRegistryReloadTests` (review findings,
/// 2026-07-29 21:57). No helper waits for a time, except the generic
/// polling loop, which one suite keeps for an embed that gives no signal.
///
/// The marketplace suites also use the `SKILL.md` helpers, so that the test
/// target has one builder of `SKILL.md` text.
enum ReloadTestSupport {
    /// A dotfolder watch service whose changes the test gives
    /// (`GivenDotfolderEvents`): no real FSEvents stream and no wait for a
    /// time.
    struct GivenWatch {
        /// The changes of the test.
        let events: GivenDotfolderEvents

        /// Makes the watch.
        ///
        /// - Parameter holdingFirstStreamStart: `true` to hold the first
        ///   start of a stream until `events.releaseFirstStreamStart()`. The
        ///   default is `false`.
        init(holdingFirstStreamStart: Bool = false) {
            events = GivenDotfolderEvents(holdingFirstStreamStart: holdingFirstStreamStart)
        }

        /// The service to give a registry.
        var service: DotfolderWatchService {
            events.service
        }

        /// The path of the end mark that `makeLive(of:)` sends to each layer.
        /// No file has this path.
        private static let endMarkPath = ".given-watch-end-mark"

        /// Makes the watch of each layer of `registry` live, and returns
        /// when `registry` read each change that the proofs gave.
        ///
        /// The function waits until the registry started its watch, then
        /// sends the proof of each watched layer root. A proof gives one
        /// change that reads the whole layer, and it can give a second one:
        /// when the watcher did not write the first marker of the folder yet,
        /// the event of the proof is also a change. Thus the function does
        /// not count the changes. After the proofs it sends an end mark to
        /// each layer, and returns when `registry` read the end mark of each
        /// layer: a layer gives its changes in order, thus each change of a
        /// proof was read before its end mark, and no change of the proofs
        /// comes later.
        ///
        /// - Parameter registry: The registry that this watch watches for.
        func makeLive(of registry: SkillsRegistry) async {
            var batches = registry.watchBatchesRead.makeAsyncIterator()
            await registry.awaitWatchStart()
            let layers = await registry.watchStates.keys
            for layer in layers {
                events.sendProof(ofLayerRoot: layer.root)
            }
            for layer in layers {
                events.sendChange(ofLayerRoot: layer.root, relativePaths: [Self.endMarkPath])
            }
            var layersWithoutEndMark = Set(layers)
            while !layersWithoutEndMark.isEmpty, let change = await batches.next() {
                if change.relativePaths == [Self.endMarkPath] {
                    layersWithoutEndMark.remove(change.layer)
                }
            }
        }

        /// Sends the change of some paths below a layer root, and returns
        /// when `registry` read its change: the rebuild of the change and
        /// its publication are then complete.
        ///
        /// - Parameters:
        ///   - root: The root of the changed layer.
        ///   - relativePaths: The changed paths, relative to `root`. The
        ///     default, an empty path, is the root itself.
        ///   - registry: The registry that this watch watches for.
        func read(changeOf root: URL, relativePaths: [String] = [""], of registry: SkillsRegistry) async {
            var batches = registry.watchBatchesRead.makeAsyncIterator()
            events.sendChange(ofLayerRoot: root, relativePaths: relativePaths)
            _ = await batches.next()
        }
    }

    /// Expects that `registry` published exactly `count` `onReload` values.
    ///
    /// The count is final after a `reload()` and after the read of a change
    /// (`GivenWatch.read(changeOf:relativePaths:of:)`), thus the check waits for no time
    /// and no task.
    ///
    /// - Parameters:
    ///   - count: The number of publications.
    ///   - registry: The registry.
    ///   - sourceLocation: The place of the check, for the issue.
    static func expectPublications(
        _ count: Int, of registry: SkillsRegistry, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(registry.reloadPublicationCount == count, sourceLocation: sourceLocation)
    }

    // MARK: - Search agent feed

    /// Gives each `onReload` value of a registry to a search agent
    /// (`SkillSearchAgent.update(items:)`), in the task of the test: the
    /// wiring that a real host is responsible for.
    ///
    /// The feed subscribes when it is made, thus it gets each value that the
    /// registry publishes after that. A forward returns when
    /// `update(items:)` returned, thus the test knows that the agent has the
    /// catalog, with no task and no wait for a time.
    ///
    /// `HotReloadTests` and `MarketplaceEndToEndTests` both prove that one
    /// change gives the searcher exactly one `update(items:)` call, thus the
    /// feed is here and not in one of the two suites.
    struct SearchAgentFeed {
        /// The registry that publishes the values.
        let registry: SkillsRegistry

        /// The agent that gets each value.
        let agent: SkillSearchAgent

        /// The subscription to `registry.onReload`.
        private var reloads: AsyncStream<[SkillMetadata]>.Iterator

        /// The number of values that the feed gave to `agent`.
        private var forwardedCount = 0

        /// Makes a feed, and subscribes to `registry.onReload`.
        ///
        /// - Parameters:
        ///   - registry: The registry that publishes the values.
        ///   - agent: The agent that gets each value.
        init(from registry: SkillsRegistry, to agent: SkillSearchAgent) {
            self.registry = registry
            self.agent = agent
            reloads = registry.onReload.makeAsyncIterator()
        }

        /// Waits for the next `onReload` value, and gives it to `agent`.
        ///
        /// - Throws: A failure of `#require` when the stream ended.
        mutating func forwardNext() async throws {
            let items = try #require(await reloads.next())
            await agent.update(items: items)
            forwardedCount += 1
        }

        /// Gives to `agent` each value that `registry` published and the
        /// feed did not give yet.
        ///
        /// Each of these values is in the subscription already, thus the
        /// call does not wait for a rebuild.
        ///
        /// - Throws: A failure of `#require` when the stream ended.
        mutating func forwardEachPublication() async throws {
            while forwardedCount < registry.reloadPublicationCount {
                try await forwardNext()
            }
        }
    }

    // MARK: - Fixture file helpers

    /// Builds a minimal but structurally valid `SKILL.md` for `id`.
    ///
    /// - Parameters:
    ///   - id: The skill id the frontmatter's `name:` field carries.
    ///   - descriptionSuffix: Text appended to `description:`, so successive
    ///     calls with different suffixes produce distinguishable metadata.
    ///     Defaults to empty.
    ///   - extraFrontmatter: Additional raw frontmatter lines (each already
    ///     newline-terminated) inserted before the closing `---`, or empty
    ///     for none. Defaults to empty.
    ///   - body: The body text, or `nil` for the default `"Body text for
    ///     \(id)."`.
    /// - Returns: The `SKILL.md` file contents.
    static func skillFileContents(
        id: String, descriptionSuffix: String = "", extraFrontmatter: String = "", body: String? = nil
    ) -> String {
        "---\nname: \(id)\ndescription: reload fixture \(descriptionSuffix)\n\(extraFrontmatter)---\n"
            + "\(body ?? "Body text for \(id).")\n"
    }

    /// Writes `id/SKILL.md` directly under `directory`, creating the skill's
    /// own subdirectory first if it does not already exist.
    ///
    /// - Parameters:
    ///   - id: The skill id -- both the subdirectory name and the
    ///     frontmatter's `name:` field.
    ///   - directory: The root to write under.
    ///   - descriptionSuffix: Forwarded to
    ///     `skillFileContents(id:descriptionSuffix:extraFrontmatter:body:)`.
    ///     Defaults to empty.
    ///   - extraFrontmatter: Forwarded to
    ///     `skillFileContents(id:descriptionSuffix:extraFrontmatter:body:)`.
    ///     Defaults to empty.
    ///   - body: Forwarded to
    ///     `skillFileContents(id:descriptionSuffix:extraFrontmatter:body:)`.
    ///     Defaults to `nil`.
    /// - Throws: Whatever `FileManager.createDirectory` or `String.write`
    ///   throws.
    static func writeSkillFile(
        id: String, in directory: URL, descriptionSuffix: String = "", extraFrontmatter: String = "",
        body: String? = nil
    ) throws {
        let skillDirectory = directory.appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: skillDirectory, withIntermediateDirectories: true)
        try Self.skillFileContents(
            id: id, descriptionSuffix: descriptionSuffix, extraFrontmatter: extraFrontmatter, body: body
        )
        .write(to: skillDirectory.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    }
}
