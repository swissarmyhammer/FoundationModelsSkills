import Foundation
import FoundationModelsExtras
import ULID

@testable import FoundationModelsSkills

/// Runs an operation in a call that has a `ModelTextBudget`, as a session of a
/// host does.
enum BudgetedCall {
    /// Runs `operation` with a budget of `room` tokens. One character is one
    /// token.
    ///
    /// - Parameters:
    ///   - op: The op string of the call.
    ///   - room: The free tokens of the context, or `nil` when the host does
    ///     not know them.
    ///   - outputFolder: The output folder of the host, or `nil` for none.
    ///   - operation: The operation to run.
    /// - Returns: The output of `operation`.
    /// - Throws: Whatever `operation` throws.
    static func run<Output: Sendable>(
        op: String, room: Int?, outputFolder: URL? = nil,
        operation: nonisolated(nonsending) () async throws -> Output
    ) async throws -> Output {
        let call = ToolContext(
            sessionID: ULID(), runPlane: RunPlane(userPresence: .interactive), sink: SilentSink(), tool: SkillsTool.toolName, op: op,
            completionToken: RunPlane.makeCompletionToken(), isCancelled: { false },
            inlineSettleGrace: GraphQLTestSupport.hostSettleGrace, correctiveRetryCap: nil, personNoticeSink: DroppingPersonNoticeSink(), modelTextBudget: ModelTextBudget(tokensLeft: { room }, countTokens: { $0.count }),
            toolOutputFolder: outputFolder)
        return try await ToolContext.$current.withValue(call, operation: operation)
    }

    /// Counts the characters of the JSON that the model reads.
    ///
    /// - Parameter result: The result.
    /// - Returns: The number of characters.
    /// - Throws: The error of `JSONEncoder`.
    static func encodedCount(of result: some Encodable) throws -> Int {
        String(decoding: try JSONEncoder().encode(result), as: UTF8.self).count
    }

    /// A session sink that drops each event.
    struct SilentSink: OperationEventSink {
        /// Drops `event`.
        ///
        /// - Parameter event: The event.
        func post(event: OperationEvent) async {}
    }
}
