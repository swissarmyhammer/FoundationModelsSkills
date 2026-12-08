import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// The shared noun every skill operation (`SearchSkill`, `ListSkill`,
/// `UseSkill`) acts on, so the literal lives in one place rather than being
/// repeated across three `static let noun` declarations.
internal let skillOperationNoun = "skill"

/// The texts of the parameters that have one meaning in more than one
/// operation.
///
/// The fused schema has one field for each parameter name, thus each operation
/// gives the same text, which is true for all of them.
internal enum SharedParameterText {
    /// The text of `id`, in each operation that names one skill. For `add
    /// skill` it is the id of the new skill. Only `show skill` has an optional
    /// `id`, and the text says so for each operation.
    internal static let id =
        "The id of the skill, which is the name of its folder."

    /// The text of `limit`, in each operation that gives a page.
    internal static let limit = ListPaging.limitText

    /// The text of `cursor`, in each operation that gives a page.
    internal static let cursor = ListPaging.cursorText

    /// The text of `arguments`, in `use skill` and `run script`.
    internal static let arguments = "Positional arguments, for the text of the skill or for the script."
}

extension OperationDefinition {
    /// This operation's `Generable` schema.
    ///
    /// Declared with no properties for every hand-conformed operation in
    /// this package: schema fusion (`SchemaFusion.fuse`) builds the fused
    /// tool's actual model-facing schema from `parameterMetadata`, not from
    /// this property, so it carries no independent meaning beyond
    /// satisfying `Generable`'s requirement. A single default here (rather
    /// than one hand-written copy per operation) keeps `SearchSkill`,
    /// `ListSkill`, and `UseSkill` from repeating the identical boilerplate.
    public static var generationSchema: GenerationSchema {
        GenerationSchema(type: Self.self, description: operationDescription, properties: [])
    }

    /// The op that a model gives for this operation in the `skills` tool: the
    /// form of the `op` choices of the tool. It is the verb alone for an
    /// operation on the noun of the tool, for example `use` for `use skill`,
    /// and the verb and the noun for another noun, for example `read
    /// resource`.
    ///
    /// Each text that a model reads names an operation with this op, thus
    /// the model can send it also with constrained output. `opString` stays
    /// the name of the operation for the command line, the GraphQL marks and
    /// the descriptors.
    internal static var modelOp: String {
        ModelOperationName.of(verb: verb, noun: noun, toolNoun: SkillsTool.toolName).op
    }
}

extension String {
    /// Whether this string is empty once leading/trailing whitespace is
    /// trimmed.
    ///
    /// A blank `filter` is no filter: the tool and the endpoint both use this
    /// test.
    internal var isBlank: Bool {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Builds a `generatedContent` payload from one required property and one
/// optional property, omitting the optional key entirely when its value is
/// `nil`.
///
/// The shared round-trip encoding shape `SearchSkill.generatedContent`
/// (`query` required, `limit` optional) and `UseSkill.generatedContent`
/// (`id` required, `arguments` optional) both need, despite filling the
/// optional slot with different value types (`Int`, `[String]`) --
/// generic over that slot rather than duplicating the guard per operation.
internal enum GeneratedContentBuilder {
    /// Builds the payload.
    ///
    /// - Parameters:
    ///   - requiredKey: The always-present property's name.
    ///   - requiredValue: The always-present property's value.
    ///   - optionalKey: The possibly-absent property's name.
    ///   - optionalValue: The possibly-absent property's value; `nil` omits
    ///     `optionalKey` entirely.
    /// - Returns: The assembled payload.
    internal static func make<OptionalValue: ConvertibleToGeneratedContent>(
        requiredKey: String, requiredValue: any ConvertibleToGeneratedContent,
        optionalKey: String, optionalValue: OptionalValue?
    ) -> GeneratedContent {
        make(required: [(requiredKey, requiredValue)], optional: [(optionalKey, optionalValue)])
    }

    /// Builds a payload from any number of required properties plus any
    /// number of optional ones, omitting each optional key whose value is
    /// `nil`.
    ///
    /// The shared round-trip encoding shape `ReadResource.generatedContent`
    /// (`id`/`path` required, `start`/`end` optional) and
    /// `RunScript.generatedContent` (`id`/`path` required,
    /// `arguments`/`timeout` optional) both need, despite differing in how
    /// many required/optional slots they fill -- generic over the whole
    /// property list rather than a fixed one-required/one-optional shape.
    ///
    /// - Parameters:
    ///   - required: Always-present `(name, value)` pairs.
    ///   - optional: Possibly-absent `(name, value)` pairs; a `nil` value
    ///     omits that key entirely.
    /// - Returns: The assembled payload.
    internal static func make(
        required: [(String, any ConvertibleToGeneratedContent)],
        optional: [(String, (any ConvertibleToGeneratedContent)?)]
    ) -> GeneratedContent {
        var properties = required
        for (key, value) in optional {
            if let value { properties.append((key, value)) }
        }
        return GeneratedContent(properties: properties, uniquingKeysWith: { _, new in new })
    }
}

/// One operation's outcome: either a successful `Encodable` result or a
/// corrective message for the model.
///
/// Follows the sibling family's *return, don't throw* convention for a
/// recoverable, business-logic-level failure: `SearchSkill` (`SearchSkillOutput`)
/// and `UseSkill` (`UseSkillOutput`) both need this exact shape, so the
/// shared `encode(to:)` behind it lives here once instead of being
/// duplicated per operation.
public enum CorrectiveOutcome<Success: Encodable & Sendable & Equatable>: Encodable, Sendable, Equatable {
    /// A successful outcome, carrying the operation's typed result.
    case success(Success)

    /// A recoverable failure carrying a corrective message for the model.
    case corrective(String)

    /// Encodes the outcome.
    ///
    /// A `.success(_:)` outcome encodes `Success` inline; a
    /// `.corrective(_:)` outcome encodes the message as a bare JSON string
    /// -- a corrective message stays a plain string, because an operation
    /// returns it and does not throw it. This matches the resolver-level
    /// correctives of the upstream runtime.
    ///
    /// - Parameter encoder: The encoder to write the outcome into.
    /// - Throws: Whatever `encoder` throws while writing.
    public func encode(to encoder: Encoder) throws {
        switch self {
        case .success(let value):
            try value.encode(to: encoder)
        case .corrective(let message):
            var container = encoder.singleValueContainer()
            try container.encode(message)
        }
    }
}
