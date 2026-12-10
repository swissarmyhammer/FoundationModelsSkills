import Foundation
import FoundationModelsExtras
import ULID

/// The host of the tests: the values that a host states for each session
/// (the settle period, the retry cap, the receiver of the notices of a
/// person, the working directory), written one time. Each test context and each test mount site
/// comes from here, so a new value of a host goes into one place.
enum TestHost {
    /// The settle period of the host of the tests, in seconds: the time that
    /// a background call waits for its own run before it answers with a
    /// pending envelope. Extras has no default (the safety audit of the
    /// coordinator, 2026-12-09). The source of the number: the tests of this
    /// package ran with 6 seconds, the value of
    /// `ToolMount.defaultInlineSettleGrace` in Extras before the audit
    /// (deb1c52, ToolMount.swift:30). Thus the tests keep their behavior.
    static let settleGrace: TimeInterval = 6

    /// Makes the mount site of a root session of the test host: no retry
    /// cap, no receiver of the notices of a person, and no working
    /// directory (a test session has no folder of its own).
    ///
    /// - Parameters:
    ///   - sessionID: The id of the session.
    ///   - runPlane: The run plane of the session.
    ///   - sink: The session sink.
    /// - Returns: The mount site.
    static func site(sessionID: ULID, runPlane: RunPlane, sink: any OperationEventSink) -> MountSite {
        MountSite(
            sessionID: sessionID, runPlane: runPlane, sink: sink, inlineSettleGrace: settleGrace,
            correctiveRetryCap: nil, personNoticeSink: DroppingPersonNoticeSink(), workingDirectory: nil)
    }

    /// Makes the context of one tool call of a root session of the test
    /// host, with the values of ``site(sessionID:runPlane:sink:)``.
    ///
    /// - Parameters:
    ///   - sessionID: The id of the session.
    ///   - runPlane: The run plane of the session.
    ///   - sink: The session sink.
    ///   - tool: The tool name of the call.
    ///   - op: The op of the call.
    ///   - modelTextBudget: The room of the context of the model, or `nil`
    ///     for no limit.
    ///   - toolOutputFolder: The output folder of the host, or `nil`.
    /// - Returns: The context.
    static func context(
        sessionID: ULID, runPlane: RunPlane, sink: any OperationEventSink, tool: String, op: String,
        modelTextBudget: ModelTextBudget? = nil, toolOutputFolder: URL? = nil
    ) -> ToolContext {
        ToolContext(
            sessionID: sessionID, runPlane: runPlane, sink: sink, tool: tool, op: op,
            completionToken: RunPlane.makeCompletionToken(), isCancelled: { false }, inlineSettleGrace: settleGrace,
            correctiveRetryCap: nil, personNoticeSink: DroppingPersonNoticeSink(), workingDirectory: nil,
            modelTextBudget: modelTextBudget,
            toolOutputFolder: toolOutputFolder)
    }
}
