import Foundation
import FoundationModels
import Operations

/// Lists the calling context's visible skill catalog, optionally filtered.
///
/// The answer is plain text: one `- <id>: <description>` line for each skill
/// in catalog order, and then the same load instruction as `search skill`
/// (`SkillCatalogText`). Never fails correctively: a `filter` matching
/// nothing gives the one line "No skill matches this filter.", not an error.
/// Reads the live registry's rendered metadata directly -- no session, no
/// ranking, no tokens. Which entries count as visible is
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

    /// A case-insensitive substring to match against a skill's id or
    /// description; `nil` or blank lists the whole catalog.
    public var filter: String?

    /// Creates a `ListSkill` operation by directly assigning its parameters,
    /// bypassing `GeneratedContent` decoding.
    ///
    /// - Parameter filter: A case-insensitive substring to match against a
    ///   skill's id or description; `nil` or blank lists the whole catalog.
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

    /// This operation's parameters, as the resolver and schema fusion need
    /// them: an optional `filter`.
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(
            name: filterKey, type: .string, required: false,
            description: "Case-insensitive substring to match against a skill's id or description.")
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

    /// Lists `context`'s visible catalog, filtered by `filter` when present.
    ///
    /// - Parameter context: The shared context supplying the registry and
    ///   which entries `context.visibilityPredicate` accepts.
    /// - Returns: The plain text of the matching skills in catalog order,
    ///   with the load instruction. With no match, one line: "No skill
    ///   matches this filter." for a filter, or "No skills are available."
    ///   with no filter.
    /// - Throws: Nothing; the signature carries `throws` to satisfy the
    ///   `OperationDefinition` protocol requirement.
    public func execute(in context: SkillsToolContext) async throws -> String {
        let filter = SkillFilter(filter)
        let matches = context.registry.metadata().filter { skill in
            context.visibilityPredicate(skill) && filter.matches(id: skill.id, description: skill.description)
        }
        let emptyMessage = filter.isActive ? Self.noMatchMessage : SkillCatalogText.emptyCatalogMessage
        return SkillCatalogText.listing(matches, heading: nil, emptyMessage: emptyMessage)
    }

    /// The answer of a filter that matches no visible skill.
    private static let noMatchMessage = "No skill matches this filter."
}
