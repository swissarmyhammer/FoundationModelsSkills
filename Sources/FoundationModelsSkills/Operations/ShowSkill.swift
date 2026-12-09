import FoundationModels
import FoundationModelsExtras
import Operations

/// Shows the fields of one skill, as `skill(id:)` of the `skills` endpoint
/// gives them.
///
/// It is a read of the catalog (D251): it does not load the skill. The body
/// is the text of the `SKILL.md`, not rendered, thus no shell command of the
/// body runs. `use skill` gives the rendered body for the model to follow.
///
/// It reads `SkillsRegistry.skillContents()`, thus it also shows a skill that
/// its `enabled` key turns off, and a skill that the model surface hides.
///
/// `id` is required. A call with no `id` does not come here: the shared
/// `OperationTool` of FoundationModelsExtras runs `list skills` with no
/// arguments in its place, and gives its first page. A blank `id` gives
/// `NOT_FOUND`.
public struct ShowSkill: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: the fields of the skill as plain text, or a
    /// corrective message.
    public typealias Output = CorrectiveOutcome<String>

    /// The id of the skill: the name of its folder.
    public var id: String

    /// Creates a `ShowSkill` operation by directly assigning its parameter,
    /// bypassing `GeneratedContent` decoding.
    ///
    /// - Parameter id: The id of the skill.
    public init(id: String) {
        self.id = id
    }

    /// The action this operation performs: `"show"`.
    public static let verb = "show"

    /// The resource this operation acts on: `"skill"`.
    public static let noun = skillOperationNoun

    /// Where a caller reaches this operation: in the GraphQL group `skills`
    /// only. A model does not see it in the tool.
    public static let exposure: Exposure = .graphQL

    /// This operation states its exposure.
    public static let statesExposure = true

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "Show the fields and the source text of one skill, also one that is off. "
        + "To do the work of a skill, "
        + "use `\(UseSkill.modelOp)`."

    /// A call changes nothing that the user, another session or a later call
    /// can see.
    public static let isReadOnly = true

    /// This operation's parameter, as the resolver and schema fusion need
    /// it: `id` (required; the shared tool gives the list when it is
    /// absent).
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(
            name: idKey, type: .string, required: true,
            description: SharedParameterText.id)
    ]

    /// The `GeneratedContent` property name for `id`.
    private static let idKey = "id"

    /// Decodes a `ShowSkill` from a resolved `GeneratedContent` payload.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   mistyped `id`.
    public init(_ content: GeneratedContent) throws {
        id = try content.value(String.self, forProperty: Self.idKey)
    }

    /// This operation's parameter re-encoded as `GeneratedContent`, e.g. for
    /// the CLI driver's round trip back to the model-facing payload shape.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(required: [(Self.idKey, id)], optional: [])
    }

    /// Shows the skill, or returns a corrective message.
    ///
    /// - Parameter context: The shared context that gives the registry.
    /// - Returns: `.success(_:)` with one line for each field, an empty line,
    ///   and the body;
    ///   `.corrective(_:)` with the tool answer of `UnusableSkillID`
    ///   (`NOT_FOUND`) for an id that no skill has.
    /// - Throws: Nothing. `OperationDefinition` gives the throwing form.
    public func execute(in context: SkillsToolContext) async throws -> CorrectiveOutcome<String> {
        guard let content = context.registry.skillContents()[id] else {
            return .corrective(UnusableSkillID(id: id, in: context).toolAnswer)
        }
        return .success(Self.fieldLines(of: content).joined(separator: "\n") + "\n\n" + content.body)
    }

    /// One `name: value` line for each field of a skill but the body, with
    /// the names and the order of the catalog contract.
    ///
    /// - Parameter content: The skill.
    /// - Returns: The lines.
    private static func fieldLines(of content: SkillContent) -> [String] {
        let record = content.record
        return [
            "id: \(record.id)",
            "name: \(record.id)",
            "description: \(record.description)",
            "path: \(content.path)",
            "layer: \(SkillWriter.layerName(of: record.layer)) (\(content.layerRoot))",
        ] + marketplaceLines(of: record) + ["enabled: \(record.isEnabled)"] + diagnosticLines(of: content)
    }

    /// The line of the `marketplaceId` field.
    ///
    /// - Parameter record: The record of the skill.
    /// - Returns: One line, or no line for a local skill.
    private static func marketplaceLines(of record: SkillRecord) -> [String] {
        record.marketplaceID.map { ["marketplaceId: \($0)"] } ?? []
    }

    /// The lines of the `diagnostics` field: one line when the skill has no
    /// finding, or else a head line and the lines of `list diagnostics`.
    ///
    /// - Parameter content: The skill.
    /// - Returns: The lines.
    private static func diagnosticLines(of content: SkillContent) -> [String] {
        content.diagnostics.isEmpty
            ? ["diagnostics: none"] : ["diagnostics:"] + content.diagnostics.map(\.plainTextLine)
    }
}
