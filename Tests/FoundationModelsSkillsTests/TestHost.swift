import Foundation
import FoundationModelsExtras
import ULID

/// The host of the tests: the values that a host states for each session
/// (the settle period, the retry cap, the receiver of the notices of a
/// person, the working directory), written one time. Each test context, each
/// test mount site and each test child site comes from here, so a new value
/// of a host goes into one place.
enum TestHost {
    /// The settle period of the host of the tests, in seconds: the time that
    /// a background call waits for its own run before it answers with a
    /// pending envelope. Extras has no default (the safety audit of the
    /// coordinator, 2026-12-09). The source of the number: the tests of this
    /// package ran with 6 seconds, the value of
    /// `ToolMount.defaultInlineSettleGrace` in Extras before the audit
    /// (deb1c52, ToolMount.swift:30). Thus the tests keep their behavior.
    static let settleGrace: TimeInterval = 6

    /// The corrective retry cap of the test host: none.
    static let correctiveRetryCap: Int? = nil

    /// The receiver of the notices of a person: the test host drops each
    /// notice.
    static let personNoticeSink = DroppingPersonNoticeSink()

    /// The working directory of each test session: none, because a test
    /// session has no folder of its own.
    static let workingDirectory: URL? = nil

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
            correctiveRetryCap: correctiveRetryCap, personNoticeSink: personNoticeSink,
            workingDirectory: workingDirectory)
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
            correctiveRetryCap: correctiveRetryCap, personNoticeSink: personNoticeSink,
            workingDirectory: workingDirectory, modelTextBudget: modelTextBudget, toolOutputFolder: toolOutputFolder)
    }

    /// Makes the mount site of a child session of `parent`, the way a call of
    /// the parent starts a subagent, with the working directory of the test
    /// host.
    ///
    /// - Parameters:
    ///   - parent: The mount site of the parent session.
    ///   - sessionID: The id of the child session.
    ///   - runPlane: The run plane of the child session.
    ///   - sink: The session sink of the child session.
    /// - Returns: The mount site of the child session.
    static func childSite(
        of parent: MountSite, sessionID: ULID, runPlane: RunPlane, sink: any OperationEventSink
    ) -> MountSite {
        parent.childSite(sessionID: sessionID, runPlane: runPlane, sink: sink, workingDirectory: workingDirectory)
    }

    /// Makes the mount site of a child session of the session of `context`,
    /// the way a call starts a subagent, with the working directory of the
    /// test host.
    ///
    /// - Parameters:
    ///   - context: The context of the call of the parent session.
    ///   - sessionID: The id of the child session.
    ///   - runPlane: The run plane of the child session.
    ///   - sink: The session sink of the child session.
    /// - Returns: The mount site of the child session.
    static func childSite(
        of context: ToolContext, sessionID: ULID, runPlane: RunPlane, sink: any OperationEventSink
    ) -> MountSite {
        context.childSite(sessionID: sessionID, runPlane: runPlane, sink: sink, workingDirectory: workingDirectory)
    }
}
