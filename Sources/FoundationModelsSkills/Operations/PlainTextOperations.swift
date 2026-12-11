import Foundation
import FoundationModels
import Logging
import Operations

/// The operations of the fused `skills` tool whose answer the model reads as
/// plain text, not as JSON.
///
/// The `Operations` runtime encodes the output of each operation as JSON.
/// The output of `search skills`, `list skills`, `use skill`, `show skill`,
/// `add skill`, `edit skill`, `trash skill`, `restore skill`, `empty trash`, `enable skill`, `disable skill`,
/// `tag skill`, `untag skill` and `list diagnostics` is one string: the lines of the skills with the
/// load instruction, the rendered body, the fields of a skill, the sentence
/// of a write, the lines of the diagnostics, or a corrective sentence. Thus
/// its JSON is a quoted string with
/// escapes. The model must read the text as text, thus `SkillsCatalogTool`
/// gives it the decoded text.
///
/// To find the operation of a payload, this type holds a second
/// `OperationTool`, the matcher, with the resolver of the fused tool and one
/// marker for each operation of the fused tool. A marker has the verb, the
/// noun, and the parameters of its operation, and its work is to give the op
/// of that operation. Thus the matcher resolves each payload to the same op
/// as the real dispatch does, by every rule of the resolver: the verb
/// aliases, the "noun verb" order, the separators, the unwrap of a lone
/// `arguments` object, and the inference of a missing `op` from the keys,
/// with the `defaultOp` tie-break (^vm78pnz). The answer is plain text when
/// that op is one of `plainTextOpStrings`.
///
/// The markers mirror every operation, not only the plain-text ones, because
/// the inference of an op depends on the whole set: each operation is
/// inferable unless it opts out, `{"id": …}` fits `use skill`, `show skill`,
/// `list resource`, `trash skill`, `restore skill`, `enable skill` and `disable skill`, and `defaultOp` settles the tie only
/// among the operations that fit. A marker reads no field and does no work, thus the
/// match never runs an operation and never counts against the retry cap of
/// the fused tool.
internal struct PlainTextOperations: Sendable {
    /// The op of each operation whose answer is plain text.
    private static let plainTextOpStrings: Set<String> = [
        SearchSkill.opString,
        ListSkill.opString,
        UseSkill.opString,
        ShowSkill.opString,
        AddSkill.opString,
        EditSkill.opString,
        TrashSkill.opString,
        RestoreSkill.opString,
        EmptyTrash.opString,
        EnableSkill.opString,
        DisableSkill.opString,
        TagSkill.opString,
        UntagSkill.opString,
        ListDiagnostics.opString,
    ]

    /// The tool that resolves a payload against the markers only.
    private let matcher: OperationTool<PlainTextMarkerContext>

    /// Builds the matcher over one marker for each operation of the fused
    /// tool.
    ///
    /// The matcher has the name of the fused tool. The resolver reads the
    /// name as the noun of the tool, and a one-word op prefers the
    /// operations on that noun. Thus `run` and `start` resolve to `use
    /// skill` in the matcher, as they do in the fused tool.
    ///
    /// - Parameters:
    ///   - operations: The operations of the fused tool.
    ///   - toolName: The name of the fused tool.
    ///   - resolver: The resolver of the fused tool.
    /// - Throws: Whatever `OperationTool.init` throws for the markers.
    internal init<Context>(
        mirroring operations: [AnyOperation<Context>], inTool toolName: String, resolver: OperationResolver
    ) throws {
        matcher = try OperationTool(
            name: toolName,
            description: Self.matcherDescription,
            context: PlainTextMarkerContext(),
            operations: operations.map { Self.marker(of: $0.definitionType) },
            resolver: resolver
        )
    }

    /// The marker of `target`.
    ///
    /// - Parameter target: The operation type that the marker mirrors.
    /// - Returns: The type-erased marker.
    private static func marker<Target: OperationDefinition>(
        of target: Target.Type
    ) -> AnyOperation<PlainTextMarkerContext> {
        AnyOperation(PlainTextMarker<Target>.self)
    }

    /// Gives the answer that the model reads for `arguments`.
    ///
    /// - Parameters:
    ///   - answer: The answer of the fused tool for `arguments`.
    ///   - arguments: The payload that the fused tool dispatched.
    /// - Returns: The decoded text when `arguments` names a plain-text
    ///   operation and `answer` is one JSON string. Otherwise `answer` as it
    ///   is: the JSON of another operation, or a resolver corrective, which
    ///   is plain text already.
    internal func text(of answer: String, for arguments: GeneratedContent) async -> String {
        guard await isPlainTextOperation(arguments), let text = Self.decodedString(from: answer) else {
            return answer
        }
        return text
    }

    /// Whether `arguments` resolves to an operation whose answer is plain
    /// text.
    ///
    /// - Parameter arguments: The payload that the fused tool dispatched.
    /// - Returns: `true` when the matcher resolves the payload to an op of
    ///   `plainTextOpStrings`. `false` when the payload resolves to no
    ///   operation, and `false` with an assertion failure and an error log
    ///   when the matcher throws an error that it must not throw.
    private func isPlainTextOperation(_ arguments: GeneratedContent) async -> Bool {
        let opJSON: String
        do {
            opJSON = try await matcher.perform(arguments)
        } catch {
            if !Self.isResolutionFailure(error) {
                Self.reportUnexpected(error)
            }
            return false
        }
        return Self.decodedString(from: opJSON).map(Self.plainTextOpStrings.contains) ?? false
    }

    /// Whether `error` means that the matcher resolved no operation for a
    /// payload.
    ///
    /// `perform` throws `OperationError.unknownOperation` for an `op` that
    /// names no operation, `OperationError.unnamedOperation` for a payload
    /// with no `op` that the resolver cannot infer,
    /// `OperationError.missingRequired` for a payload that lacks a required
    /// parameter, and `OperationError.conflictingParameter` for a payload
    /// whose keys give one parameter different values. The fused tool answers
    /// each one with a corrective, which is plain text already, thus each one
    /// is expected.
    ///
    /// A marker decodes each payload, does no work, and throws nothing. Thus
    /// a decoding, encoding or execution failure is not expected, and an error
    /// of another type, also a `CancellationError`, is not expected.
    ///
    /// Each other `OperationError` is a resolution failure, also a case that a
    /// later version of `Operations` adds: the matcher has the resolver of the
    /// fused tool, thus the fused tool refuses the same payload with a
    /// corrective.
    ///
    /// - Parameter error: The error that the matcher threw.
    /// - Returns: `true` for an error that resolves no operation.
    internal static func isResolutionFailure(_ error: any Error) -> Bool {
        guard let operationError = error as? OperationError else {
            return false
        }
        switch operationError {
        case .decodingFailed, .encodingFailed, .executionFailed:
            return false
        default:
            return true
        }
    }

    /// Makes an error that the matcher must not throw visible: an assertion
    /// failure stops a debug build, and an error log records the error in a
    /// release build. The answer then stays as the fused tool gave it.
    ///
    /// The log names the type of the error and never its description,
    /// because the description can hold content of the user (see
    /// `SkillsTracing`).
    ///
    /// - Parameter error: The error that the matcher threw.
    private static func reportUnexpected(_ error: any Error) {
        let errorType = String(reflecting: type(of: error))
        assertionFailure("\(unexpectedErrorMessage): \(errorType)")
        Logger(label: SkillsTracing.LoggerLabel.operations).error(
            "\(unexpectedErrorMessage)", metadata: [SkillsTracing.MetadataKey.errorType: "\(errorType)"])
    }

    /// The message of the assertion and of the log for an error that the
    /// matcher must not throw.
    private static let unexpectedErrorMessage =
        "The plain-text matcher threw an unexpected error; the answer of the fused tool stays as it is"

    /// Decodes `json` when it is one JSON string. The tests read a JSON
    /// answer with this one decode too.
    ///
    /// - Parameter json: The answer of the fused tool.
    /// - Returns: The string value, or `nil` when `json` is not one JSON
    ///   string, for example a plain resolver corrective.
    internal static func decodedString(from json: String) -> String? {
        try? JSONDecoder().decode(String.self, from: Data(json.utf8))
    }

    /// The description of the matcher tool. No model and no host sees the
    /// matcher.
    private static let matcherDescription = "plain-text-operations"
}

/// The context of a `PlainTextMarker`: nothing, because a marker does no
/// work.
internal struct PlainTextMarkerContext: Sendable {}

/// A marker with the verb, the noun, and the parameters of `Target`, whose
/// work is to give the op of `Target`.
///
/// `PlainTextOperations` resolves a payload against markers to find the
/// operation that the payload names or that its keys fit, and it never runs
/// `Target`.
internal struct PlainTextMarker<Target: OperationDefinition>: OperationDefinition {
    /// A marker does no work, thus it needs no context.
    internal typealias Context = PlainTextMarkerContext

    /// The verb of `Target`.
    internal static var verb: String { Target.verb }

    /// The noun of `Target`.
    internal static var noun: String { Target.noun }

    /// The description of `Target`.
    internal static var operationDescription: String { Target.operationDescription }

    /// The exposure of `Target`, thus a marker is in the same views as its
    /// operation.
    internal static var exposure: Exposure { Target.exposure }

    /// The parameters of `Target`, thus the resolver infers a missing `op`
    /// over the markers as it does over the operations, and reports the same
    /// missing parameters.
    internal static var parameterMetadata: [ParamMeta] { Target.parameterMetadata }

    /// The `isInferable` of `Target`, thus the matcher infers a missing `op`
    /// over the same operations as the fused tool. An operation is
    /// inferable unless it opts out, and a marker of an operation that opts
    /// out also opts out. Thus the matcher never gives the op of an
    /// operation that the fused tool does not run.
    internal static var isInferable: Bool { Target.isInferable }

    /// The `isReadOnly` of `Target`.
    internal static var isReadOnly: Bool { Target.isReadOnly }

    /// The `facts` of `Target`.
    internal static var facts: [Fact] { Target.facts }

    /// Creates a marker from any payload. A marker reads no field.
    ///
    /// - Parameter content: The payload, which the marker does not read.
    internal init(_ content: GeneratedContent) {}

    /// An empty payload, because a marker stores no field.
    internal var generatedContent: GeneratedContent {
        GeneratedContent(properties: [:])
    }

    /// Gives the op of `Target`.
    ///
    /// - Parameter context: The empty context.
    /// - Returns: `Target.opString`, the op that the payload resolved to.
    internal func execute(in context: PlainTextMarkerContext) async -> String {
        Target.opString
    }
}
