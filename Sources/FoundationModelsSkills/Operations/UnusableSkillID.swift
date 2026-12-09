import FoundationModelsExtras

/// The `NOT_FOUND` error that `use skill`, `show skill` and each resource
/// operation give for a skill id that is not usable: unknown, stale, or not
/// visible on the surface of the call. `useSkill` of the endpoint gives the
/// same value.
///
/// The `id` field of the schema of the `skills` tool is a plain string, thus
/// a model can guess an id. The correction names the closest usable ids and
/// gives the exact `search skills` call, thus the model can try again. The
/// message is for a person: it names the id and no operation (Extras
/// `docs/SHARED-SURFACES.md`, "The two-part error").
///
/// The measure of closeness is the edit distance: the fewest one-character
/// insertions, deletions, and substitutions that turn the given id into a
/// usable id. The comparison is case-sensitive, as the lookup of an id is.
/// Ids at the same distance are in id order. Thus the same catalog and the
/// same id always give the same text.
internal struct UnusableSkillID: CodedError, Equatable {
    /// The most usable ids that the correction names.
    private static let closestIDLimit = 5

    /// The query placeholder of the `search skills` call: the kind of work, as
    /// the description of `search skills` asks for.
    private static let searchQueryPlaceholder = "<the kind of work>"

    /// The last sentence of a correction that names usable ids: the exact
    /// `search skills` call.
    private static let searchSentence =
        "To find a skill, "
        + SkillCatalogText.callTheTool(with: SkillCatalogText.searchCall(query: searchQueryPlaceholder)) + "."

    /// The id that could not be used.
    internal let id: String

    /// The closest usable ids, closest first. It is empty when no skill is
    /// usable.
    internal let closestIDs: [String]

    /// Finds the closest usable ids to `id`.
    ///
    /// - Parameters:
    ///   - id: The id that could not be used.
    ///   - catalog: The catalog to take the usable ids from.
    ///   - visibilityPredicate: Which catalog entries are usable on the
    ///     surface of the call.
    internal init(id: String, catalog: [SkillMetadata], visibilityPredicate: (SkillMetadata) -> Bool) {
        self.id = id
        closestIDs = Self.closestIDs(to: id, in: catalog.filter(visibilityPredicate).map(\.id))
    }

    /// Finds the closest ids to `id` among the skills that the surface of
    /// `context` can use.
    ///
    /// - Parameters:
    ///   - id: The id that could not be used.
    ///   - context: The shared context that gives the catalog and the
    ///     visibility predicate.
    internal init(id: String, in context: SkillsToolContext) {
        self.init(id: id, catalog: context.registry.metadata(), visibilityPredicate: context.visibilityPredicate)
    }

    /// `NOT_FOUND`, the code of the toolkit for an id that the endpoint does
    /// not hold.
    internal var code: String {
        SkillRefusal.notFoundCode
    }

    /// The text for a person: the id is not available.
    internal var message: String {
        "The skill “\(id)” isn’t available."
    }

    /// The text for a model: the closest usable ids and the `search skills`
    /// call, or the sentence that no skill is usable.
    internal var correction: String? {
        let prefix = "The skill id `\(id)` is not currently usable"
        guard !closestIDs.isEmpty else {
            return "\(prefix), and no skills are currently usable."
        }
        return "\(prefix). Closest usable ids: \(closestIDs.joined(separator: ", ")). \(Self.searchSentence)"
    }

    /// Gives at most `closestIDLimit` ids of `usableIDs`, by edit distance to
    /// `id` and then by id.
    ///
    /// - Parameters:
    ///   - id: The id that could not be used.
    ///   - usableIDs: The usable ids.
    /// - Returns: The closest ids, closest first.
    private static func closestIDs(to id: String, in usableIDs: [String]) -> [String] {
        let ranked = usableIDs.map { (distance: editDistance(from: id, to: $0), id: $0) }
            .sorted { ($0.distance, $0.id) < ($1.distance, $1.id) }
        return ranked.prefix(closestIDLimit).map(\.id)
    }

    /// Gives the edit distance between two texts: the fewest one-character
    /// insertions, deletions, and substitutions that turn `source` into
    /// `target`.
    ///
    /// Each row holds the distance from a prefix of `source` to each prefix
    /// of `target`. The last value of the last row is the answer.
    ///
    /// - Parameters:
    ///   - source: The text to start from.
    ///   - target: The text to end at.
    /// - Returns: The edit distance.
    private static func editDistance(from source: String, to target: String) -> Int {
        let targetCharacters = Array(target)
        let firstRow = Array(0...targetCharacters.count)
        let lastRow = source.enumerated().reduce(firstRow) { previousRow, sourceStep in
            targetCharacters.enumerated().reduce(into: [sourceStep.offset + 1]) { row, targetStep in
                let substitutionCost = sourceStep.element == targetStep.element ? 0 : 1
                row.append(
                    min(
                        previousRow[targetStep.offset] + substitutionCost,
                        previousRow[targetStep.offset + 1] + 1,
                        row[targetStep.offset] + 1))
            }
        }
        return lastRow[targetCharacters.count]
    }
}
