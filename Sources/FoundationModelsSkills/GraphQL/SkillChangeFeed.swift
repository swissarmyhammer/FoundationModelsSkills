import FoundationModelsExtras

/// Feeds the change log of the `skills` endpoint from the reloads of one
/// registry: one `ChangedIDs` event for each reload that adds, changes or
/// removes a skill, and no event for a reload that changes nothing.
///
/// Each reload of `SkillsRegistry.onReload` swaps in a whole catalog
/// generation. The feed compares the content of each skill in it, the skills
/// that are off included, with the content of the generation before, by id.
/// It also compares the entries of the facts file of the user layer: each id
/// of `CatalogItemFacts.changedIDs(_:_:)` that is a skill in the two
/// generations is a changed skill, also when no effective value changed.
///
/// The feed task captures the `onReload` stream, the `detachedReader` of the
/// registry and the change log, and never the endpoint or the feed: the
/// endpoint owns the feed, and the deinit of the feed cancels the task. The
/// `detachedReader` holds no reference to the reload coordinator of the
/// registry, thus the task does not keep the watcher alive either, as
/// `SkillsRegistry.commandUpdates` documents.
///
/// A client that reads the skills and then the cursor can read a generation
/// whose event the feed did not append yet. That client gets the event after
/// the cursor, thus it sees the change two times and never misses it.
final class SkillChangeFeed: Sendable {
    /// The task that appends the events.
    private let task: Task<Void, Never>

    /// Starts to feed a change log from the reloads of a registry.
    ///
    /// The feed subscribes to `onReload` before it reads the first snapshot,
    /// thus a reload between the two still reaches the diff.
    ///
    /// - Parameters:
    ///   - registry: The registry whose reloads feed the log.
    ///   - changeLog: The change log that gets one event for each reload that
    ///     changes a skill.
    init(registry: SkillsRegistry, changeLog: ChangeLog<ChangedIDs>) {
        let reloads = registry.onReload
        let reader = registry.detachedReader
        let seed = (contents: reader.skillContents(), facts: reader.skillFacts)
        task = Task {
            var previous = seed
            for await _ in reloads {
                let next = (contents: reader.skillContents(), facts: reader.skillFacts)
                let factsChanged = CatalogItemFacts.changedIDs(previous.facts, next.facts)
                if let event = SkillChangeFeed.changes(
                    from: previous.contents, to: next.contents, alsoChanged: factsChanged)
                {
                    await changeLog.append(event)
                }
                previous = next
            }
        }
    }

    /// Stops the feed: the task ends at its next wait on `onReload`.
    deinit {
        task.cancel()
    }

    /// Gives the change between two snapshots, by id.
    ///
    /// - Parameters:
    ///   - previous: The content of each skill before, keyed by id.
    ///   - next: The content of each skill after, keyed by id.
    ///   - alsoChanged: More ids that changed, for example the ids of
    ///     `CatalogItemFacts.changedIDs(_:_:)`. Only an id that the two
    ///     snapshots have counts.
    /// - Returns: The ids that `next` adds, changes and removes, each list
    ///   sorted, or `nil` when the two snapshots are equal and no id of
    ///   `alsoChanged` is in the two.
    static func changes<Content: Equatable>(
        from previous: [String: Content], to next: [String: Content], alsoChanged: Set<String> = []
    ) -> ChangedIDs? {
        let added = next.keys.filter { id in previous[id] == nil }.sorted()
        let removed = previous.keys.filter { id in next[id] == nil }.sorted()
        let changed = next.compactMap { id, content in
            previous[id].flatMap { earlier in earlier == content && !alsoChanged.contains(id) ? nil : id }
        }.sorted()
        guard !(added.isEmpty && changed.isEmpty && removed.isEmpty) else {
            return nil
        }
        return ChangedIDs(added: added, changed: changed, removed: removed)
    }
}
