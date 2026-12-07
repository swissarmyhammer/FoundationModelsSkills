import Foundation
import FoundationModels
import FoundationModelsMetadataRegistry
import Operations

/// Lists the calling context's visible skill catalog, optionally filtered.
///
/// The answer is plain text: one `- <id>: <description>` line for each skill
/// in catalog order, and then the same load instruction as `search skills`
/// (`SkillCatalogText`). With a `filter`, the list has only the skills that pass
/// it (`SkillFilter`), in the same order, and a filter that matches nothing
/// gives the line "No skill matches this filter.". Which entries count as visible is
/// `context.visibilityPredicate`'s call, not this operation's -- model
/// dispatch and `SkillsCLI` supply different predicates over the same
/// registry.
public struct ListSkill: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: the plain text of the matching skills,
    /// always a success. It encodes as one JSON string, and
    /// `SkillsCatalogTool` gives the model that string as plain text.
    public typealias Output = String

    /// The query that each skill must pass; `nil` or a blank text gives the
    /// whole catalog.
    public var filter: String?

    /// Creates a `ListSkill` operation by directly assigning its parameters,
    /// bypassing `GeneratedContent` decoding.
    ///
    /// - Parameter filter: The query that each skill must pass, or `nil` for
    ///   the whole catalog.
    public init(filter: String? = nil) {
        self.filter = filter
    }

    /// The action this operation performs: `"list"`.
    public static let verb = "list"

    /// The resource this operation acts on: `"skills"`, the plural of the
    /// catalog contract (D251). The tool accepts the singular too.
    public static let noun = SkillsTool.toolName

    /// A human- and model-facing summary of what this operation does.
    ///
    /// It says what the model gets: each skill with its description. The
    /// `filter` parameter describes the filter.
    public static let operationDescription = "List each skill with its description."

    /// A call changes nothing that the user, another session or a later call
    /// can see.
    public static let isReadOnly = true

    /// This operation's parameters, as the resolver and schema fusion need
    /// them: an optional `filter`.
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(
            name: filterKey, type: .string, required: false,
            description: SearchQuery.syntaxSummary)
    ]

    /// The `GeneratedContent` property name for `filter`.
    ///
    /// The single source of truth shared by `parameterMetadata`, the
    /// decoding `init`, and `generatedContent`, so the three can never drift
    /// out of sync.
    private static let filterKey = "filter"

    /// Decodes a `ListSkill` from a resolved `GeneratedContent` payload.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   mistyped `filter`.
    public init(_ content: GeneratedContent) throws {
        filter = try content.value(String?.self, forProperty: Self.filterKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`, e.g. for
    /// the CLI driver's round trip back to the model-facing payload shape.
    public var generatedContent: GeneratedContent {
        guard let filter else { return GeneratedContent(properties: [:]) }
        return GeneratedContent(properties: [Self.filterKey: filter])
    }

    /// Lists `context`'s visible catalog, or the skills that pass `filter`.
    ///
    /// - Parameter context: The shared context supplying the registry
    ///   and which entries `context.visibilityPredicate` accepts.
    /// - Returns: The plain text of the skills, with the load instruction, or
    ///   one line when there is no skill, or the corrective text of a filter
    ///   that is not a query.
    /// - Throws: The error of the search.
    public func execute(in context: SkillsToolContext) async throws -> String {
        let skills = context.visibleSkills
        guard let filter, !filter.isBlank, !skills.isEmpty else {
            return SkillCatalogText.listing(
                skills, heading: nil, emptyMessage: SkillCatalogText.emptyCatalogMessage)
        }
        do {
            let test = try SkillFilter(filter)
            let matches = test.skills(of: skills)
            let unknownKeys = matches.isEmpty ? try await test.unknownKeys(in: skills) : []
            return SkillCatalogText.listing(
                matches, heading: nil,
                emptyMessage: SkillCatalogText.noMatch(message: Self.noMatchMessage, unknownKeys: unknownKeys))
        } catch let error as SkillSearchError {
            return error.plainText
        }
    }

    /// The answer of a filter that matches no visible skill.
    private static let noMatchMessage = "No skill matches this filter."
}
