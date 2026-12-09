import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// The outcome of a `run script` operation: either the process's result or
/// a corrective message.
///
/// An unknown/stale/model-hidden `id`, a path confinement violation, a path
/// not under `scripts/`, a triple-gate refusal, or a missing executable
/// bit/shebang are the conditions `RunScript.execute(in:)` fails
/// correctively on.
public typealias RunScriptOutput = CorrectiveOutcome<RunScriptResult>

/// The noun `run script` acts on -- distinct from `resourceOperationNoun`
/// (`"resource"`, shared by `list resource`/`read resource`): the canonical
/// spelling of this op is `run script`, not `run resource`.
internal let scriptOperationNoun = "script"

/// Exec's a skill's script file directly, under the triple gate, in its own
/// process group, capturing merged stdout+stderr.
///
/// Sees only the model-visible catalog, like `ListResource`/`ReadResource`.
/// Never guesses an interpreter: the target file must already carry both
/// the executable bit and a shebang line, or the run is refused with a
/// corrective naming the fix.
public struct RunScript: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: the process's outcome, or a corrective
    /// message.
    public typealias Output = RunScriptOutput

    /// The skill id owning the script.
    public var id: String

    /// The script's path, relative to the skill directory, under `scripts/`,
    /// or an absolute path in a layer directory of the skill.
    public var path: String

    /// Positional arguments to pass to the script.
    public var arguments: [String]?

    /// Seconds to allow before killing the script's process group; `nil` for
    /// no timeout.
    public var timeout: Int?

    /// Creates a `RunScript` operation by directly assigning its
    /// parameters, bypassing `GeneratedContent` decoding.
    ///
    /// - Parameters:
    ///   - id: The skill id owning the script.
    ///   - path: The script's path, relative to the skill directory, or an
    ///     absolute path in a layer directory of the skill.
    ///   - arguments: Positional arguments to pass to the script.
    ///   - timeout: Seconds to allow before killing the script's process
    ///     group; `nil` for no timeout.
    public init(id: String, path: String, arguments: [String]? = nil, timeout: Int? = nil) {
        self.id = id
        self.path = path
        self.arguments = arguments
        self.timeout = timeout
    }

    /// What the operation does, for the deny rules: `OperationFact.allCases`. It runs a script that this package does not know, which can do anything, thus the operation declares each fact.
    public static let facts: [Fact] = OperationFact.allCases

    /// The action this operation performs: `"run"`.
    public static let verb = "run"

    /// The resource this operation acts on: `"script"`.
    public static let noun = scriptOperationNoun

    /// Where a caller reaches this operation: in the tool only. A model does
    /// this work, and the app never shows it, thus the group `skills` has no
    /// field for it.
    public static let exposure: Exposure = .tool

    /// This operation states its exposure.
    public static let statesExposure = true

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "Run a script of a skill with the rights of the user, thus it can change or delete files and start programs. "
        + "The skill must permit the script in its `allowed-tools`. The answer has the output and the errors together."

    /// This operation's parameters, as the resolver and schema fusion need
    /// them: `id`/`path` (required), `arguments`/`timeout` (optional).
    public static let parameterMetadata: [ParamMeta] = [
        SkillFileParameter.id(key: idKey),
        SkillFileParameter.path(key: pathKey),
        ParamMeta(
            name: argumentsKey, type: .array(of: .string), required: false,
            description: SharedParameterText.arguments),
        ParamMeta(
            name: timeoutKey, type: .integer, required: false,
            description:
                "Seconds to allow before killing the script's process group. With no value there is no timeout."
        ),
    ]

    /// The `GeneratedContent` property name for `id`.
    private static let idKey = "id"

    /// The `GeneratedContent` property name for `path`.
    private static let pathKey = "path"

    /// The `GeneratedContent` property name for `arguments`.
    private static let argumentsKey = "arguments"

    /// The `GeneratedContent` property name for `timeout`.
    private static let timeoutKey = "timeout"

    /// Decodes a `RunScript` from a resolved `GeneratedContent` payload.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   missing or mistyped `id`/`path`.
    public init(_ content: GeneratedContent) throws {
        id = try content.value(String.self, forProperty: Self.idKey)
        path = try content.value(String.self, forProperty: Self.pathKey)
        arguments = try? content.value([String].self, forProperty: Self.argumentsKey)
        timeout = try content.value(Int?.self, forProperty: Self.timeoutKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`, e.g. for
    /// the CLI driver's round trip back to the model-facing payload shape.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(
            required: [(Self.idKey, id), (Self.pathKey, path)],
            optional: [(Self.argumentsKey, arguments), (Self.timeoutKey, timeout)])
    }

    /// Runs `path` of the combined view of `id`, or returns a corrective
    /// message.
    ///
    /// The unit of override is the file, thus the script comes from the
    /// overlay of the layer directories of the skill: a script
    /// that only a lower layer holds runs, and the copy of the highest layer
    /// that holds the path wins. The working directory of the run is the
    /// layer directory that gave the winning copy, thus a script reaches the
    /// files beside it with a relative path.
    ///
    /// Evaluates gate 1 (tool mode) first, before any id lookup or path
    /// resolution ("triple-gated, every check at dispatch"):
    /// a sandboxed context returns the identical mode corrective for any
    /// `path` -- valid, unknown-id, or confinement-escaping alike -- never a
    /// path-shaped corrective ahead of the mode check.
    ///
    /// The value gate 1 reads is `context.mode`, which gates every layer: a
    /// skill of a marketplace layer is refused, and permitted, exactly as a
    /// skill of a `user` or a `project` layer is.
    ///
    /// - Parameter context: The shared context supplying the model-visible
    ///   registry.
    /// - Returns: `.success(_:)` carrying the process's outcome;
    ///   `.corrective(_:)` for the sandboxed mode, an unusable id, a
    ///   confinement/scripts-prefix violation, a gate refusal, or a missing
    ///   executable bit/shebang.
    /// - Throws: `CancellationError` when a cancel of the call killed a script
    ///   with no timeout, and the error of the token counter of the host.
    public func execute(in context: SkillsToolContext) async throws -> RunScriptOutput {
        switch try await outcome(in: context) {
        case .success(let result): .success(result)
        case .failure(let failure): .corrective(failure.message)
        }
    }

    /// Why a `run script` call gave no result, with the corrective message
    /// of the tool. The `runScript` field of the endpoint gives the code of
    /// each kind; the tool gives the message.
    internal enum Failure: Error, Equatable {
        /// No usable skill has the id, or no layer holds the script.
        case notFound(String)

        /// The path is outside the skill or outside `scripts/`, or the file
        /// has no execute bit or no shebang.
        case invalid(String)

        /// A gate refused the run: the tool mode or the grant of the skill.
        case refused(String)

        /// The corrective message of the failure.
        var message: String {
            switch self {
            case .notFound(let message), .invalid(let message), .refused(let message): message
            }
        }
    }

    /// Runs the script under each gate, or gives the failure.
    ///
    /// The mode gate comes first, before the id lookup and the path checks,
    /// thus a sandboxed context gives the same refusal for each `path`.
    ///
    /// - Parameter context: The shared context supplying the registry.
    /// - Returns: The result of the process, or the failure.
    /// - Throws: `CancellationError` when a cancel of the call killed a script
    ///   with no timeout, and the error of the token counter of the host.
    internal func outcome(in context: SkillsToolContext) async throws -> Result<RunScriptResult, Failure> {
        if case .corrective(let message) = ScriptGate.evaluateMode(context.mode) {
            return .failure(.refused(message))
        }
        guard ResourceIDLookup.isUsable(id: id, context: context) else {
            return .failure(.notFound(ResourceIDLookup.unusableMessage(id: id, context: context)))
        }
        let overlay = ResourceIDLookup.overlay(id: id, context: context)
        guard let relativePath = overlay.relativePath(for: path) else {
            return .failure(.invalid(ResourcePathRules.deniedMessage(path: path)))
        }
        return try await run(relativePath, in: overlay, context: context)
    }

    /// Runs the winning copy of `relativePath` under the path gates, the
    /// grant gate and the direct-exec check, or returns a corrective message.
    ///
    /// The mode gate ran before this, and `relativePath` is the path
    /// that `ResourceIDLookup.withResolvedPath(_:id:context:whenResolved:)`
    /// gave, thus an absolute path in a layer directory of the skill goes
    /// through the same gates, in the same order, as a relative path.
    ///
    /// - Parameters:
    ///   - relativePath: The script's path, relative to a layer directory of
    ///     the skill. The result and each corrective message name it.
    ///   - overlay: The combined view of the layer directories of the skill.
    ///   - context: The shared context supplying the registry.
    /// - Returns: The process's outcome, or the failure for a
    ///   confinement/scripts-prefix violation, a gate refusal, a missing
    ///   script, or a missing executable bit/shebang.
    /// - Throws: Whatever `result(ofRunning:at:in:outputFolder:)` throws.
    private func run(
        _ relativePath: String, in overlay: SkillOverlay, context: SkillsToolContext
    ) async throws -> Result<RunScriptResult, Failure> {
        guard relativePath.hasPrefix(scriptsDirectoryPrefix) else {
            return .failure(.invalid(Self.notUnderScriptsMessage(path: relativePath)))
        }
        guard overlay.confines(relativePath) else {
            return .failure(.invalid(ResourcePathRules.deniedMessage(path: relativePath)))
        }

        let allowedTools = context.registry.allowedTools(id: id) ?? []
        if case .corrective(let message) = ScriptGate.evaluateGrant(path: relativePath, allowedTools: allowedTools) {
            return .failure(.refused(message))
        }

        guard let winning = overlay.resolve(relativePath) else {
            return .failure(.notFound(Self.missingScriptMessage(path: relativePath)))
        }
        if let issue = Self.executabilityIssue(path: relativePath, in: overlay) {
            return .failure(.invalid(issue))
        }

        return .success(
            try await result(
                ofRunning: winning.url, at: relativePath, in: overlay.directories[winning.directoryIndex],
                outputFolder: .current(otherwise: context.outputFolder)))
    }

    // MARK: - Running the script

    /// One run's terminal state -- mirrors `RunScriptResult.status`'s three
    /// literal values, but as an enum internally so a typo'd status string
    /// can never compile, with the exact spelling of each value in
    /// `rawValue`.
    private enum Status: String {
        /// The process exited on its own, before the timeout.
        case completed

        /// The timeout fired; the process's whole group was `SIGKILL`ed.
        case timedOut = "timed_out"

        /// The spawn itself never reached exec.
        case failed
    }

    /// Runs `executableURL` directly, in its own process group, and shapes its
    /// outcome into a `RunScriptResult`.
    ///
    /// `CapturedProcess` starts the script, thus the operation has the full
    /// output. A script has no timeout, unless the caller gives one.
    ///
    /// A spawn that never reached exec gives `failedToSpawnResult(path:)`,
    /// which is the one shape that carries no duration, no output and no exit
    /// code.
    ///
    /// - Parameters:
    ///   - executableURL: The script file to exec, already resolved and
    ///     confined.
    ///   - relativePath: The script's path, relative to a layer directory of
    ///     the skill, which the result names.
    ///   - workingDirectory: The child's working directory -- the layer
    ///     directory that gave the winning copy of the script.
    ///   - outputFolder: The folder of the file with the output.
    /// - Returns: The result of the run.
    /// - Throws: `CancellationError` when a cancel killed a script with no
    ///   timeout, the error of the creation of `outputFolder`, the error of the
    ///   read of the output, and the error of the token counter of the host.
    private func result(
        ofRunning executableURL: URL, at relativePath: String, in workingDirectory: URL,
        outputFolder: ProcessOutputFolder
    ) async throws -> RunScriptResult {
        let process: CapturedProcess
        do {
            process = try await CapturedProcess.run(
                executable: executableURL, arguments: arguments ?? [], workingDirectory: workingDirectory,
                timeout: timeout.map { .seconds($0) }, folder: outputFolder, label: "run-script")
        } catch is ProcessRunner.Failure {
            return failedToSpawnResult(path: relativePath)
        }
        var keepsOutputFile = false
        defer { if !keepsOutputFile { process.deleteOutputFile() } }

        let outputLines = Self.numberedLines(of: try process.outputText())
        let full = RunScriptResult(
            id: id, path: relativePath,
            status: Self.status(of: process.outcome.termination).rawValue,
            exitCode: Self.exitCode(of: process.outcome.termination),
            durationMs: Self.milliseconds(of: process.outcome.duration),
            lines: outputLines.count, output: outputLines)
        let fitted = try await Self.fitted(
            full, in: ToolContext.current?.modelTextBudget, outputFile: process.outputFile)
        keepsOutputFile = fitted.isCut
        return fitted.result
    }

    /// Makes `result` fit in the budget of the call.
    ///
    /// A second run of a script can have another effect, thus the model cannot
    /// run it again to read the rest. Thus the mark of a cut names the file
    /// that has the full output, and the file stays until the host removes its
    /// folder, or, with no folder of the host, until the release of the tool
    /// context.
    ///
    /// - Parameters:
    ///   - result: The result with the full output.
    ///   - budget: The budget of the call, or `nil` for no cut.
    ///   - outputFile: The file with the full output.
    /// - Returns: `result` when it fits, or the result with the start of the
    ///   output and the mark of the cut; and whether there is a cut.
    /// - Throws: The error of the token counter of the host.
    private static func fitted(
        _ result: RunScriptResult, in budget: ModelTextBudget?, outputFile: URL
    ) async throws -> (result: RunScriptResult, isCut: Bool) {
        let encodedBudget = budget?.counting { text in result.replacing(output: text.components(separatedBy: "\n")) }
        let fitted = try await ModelText.fitted(result.output.joined(separator: "\n"), in: encodedBudget) { _ in
            "The full output is in the file `\(outputFile.path)`."
        }
        guard fitted.isCut else { return (result, false) }
        return (result.replacing(output: fitted.text.components(separatedBy: "\n")), true)
    }

    /// The result of a run the runner could not make: the spawn never reached
    /// exec, or the reap failed.
    ///
    /// There is no duration, no output and no exit code to report, thus each
    /// of those fields carries its empty value.
    ///
    /// - Parameter relativePath: The script's path, relative to a layer
    ///   directory of the skill, which the result names.
    /// - Returns: The result of the failed run.
    private func failedToSpawnResult(path relativePath: String) -> RunScriptResult {
        RunScriptResult(
            id: id, path: relativePath, status: Status.failed.rawValue, exitCode: nil, durationMs: 0, lines: 0,
            output: [])
    }

    /// The `RunScriptResult.status` value `termination` stands for.
    ///
    /// A process the kernel ended with a signal of its own reads as
    /// `completed`: it ran, and only the timeout gives `timed_out`.
    ///
    /// - Parameter termination: How the run ended.
    /// - Returns: The matching status.
    private static func status(of termination: ProcessRunner.Termination) -> Status {
        switch termination {
        case .exited, .signaled: return .completed
        case .timedOut: return .timedOut
        }
    }

    /// The exit code `termination` carries, or `nil` when the process never
    /// exited normally.
    ///
    /// - Parameter termination: How the run ended.
    /// - Returns: The exit code, or `nil`.
    private static func exitCode(of termination: ProcessRunner.Termination) -> Int? {
        guard case .exited(let code) = termination else { return nil }
        return Int(code)
    }

    /// The count of milliseconds in one second.
    private static let millisecondsPerSecond: Int64 = 1000

    /// The count of attoseconds (10^-18 s) in one millisecond.
    private static let attosecondsPerMillisecond: Int64 = 1_000_000_000_000_000

    /// The wall-clock length of `duration`, in milliseconds.
    ///
    /// The seconds alone drop the sub-second remainder -- a run of 400 ms
    /// would report 0 -- thus the attoseconds carry the rest of the term.
    ///
    /// - Parameter duration: The measured length of the run.
    /// - Returns: The length in milliseconds.
    private static func milliseconds(of duration: Duration) -> Int {
        let components = duration.components
        return Int(
            components.seconds * millisecondsPerSecond + components.attoseconds / attosecondsPerMillisecond)
    }

    /// Splits `text` into lines, each one formatted as `"{n}: {text}"`, with
    /// `n` the 1-based arrival order of the line.
    ///
    /// A line is a run of characters ended by a line feed. A line feed at the
    /// end of the output does not add an empty last line.
    ///
    /// - Parameter text: The full output.
    /// - Returns: The formatted lines.
    private static func numberedLines(of text: String) -> [String] {
        var lines = text.components(separatedBy: "\n")
        if lines.last?.isEmpty == true {
            lines.removeLast()
        }
        return lines.enumerated().map { offset, line in "\(offset + 1): \(line)" }
    }

    // MARK: - "must be under scripts/" corrective

    /// The corrective message for a `path` not under `scriptsDirectoryPrefix`.
    ///
    /// - Parameter path: The path that was rejected.
    /// - Returns: The corrective message.
    private static func notUnderScriptsMessage(path: String) -> String {
        "The path `\(path)` is not runnable: `\(modelOp)` only executes files under `\(scriptsDirectoryPrefix)`."
    }

    // MARK: - Direct-exec eligibility (executable bit + shebang)

    /// The first two bytes a shebang line starts with.
    private static let shebangPrefix = Data("#!".utf8)

    /// The fix for a missing executable bit, as it reads inside "must
    /// {requirement}.".
    private static let executableBitRequirement = "have the executable bit set (e.g. `chmod +x`)"

    /// The fix for a missing shebang line, as it reads inside "must
    /// {requirement}.".
    private static let shebangRequirement = "start with a shebang line (e.g. `#!/bin/sh`)"

    /// Whichever direct-exec requirement(s) the winning copy of `path` fails,
    /// or `nil` when all are satisfied.
    ///
    /// The overlay answers each of the two checks: it gives the execute bit of
    /// the winning copy, and it gives the first bytes of that same copy. Thus
    /// this operation opens no file, and the copy it examines is the copy it
    /// runs.
    ///
    /// - Parameters:
    ///   - path: The script's path, relative to the skill directory. The
    ///     corrective message carries it as well.
    ///   - overlay: The combined view of the layer directories of the skill.
    /// - Returns: A corrective message naming the missing requirement(s),
    ///   or `nil` when the file has both the executable bit and a shebang.
    private static func executabilityIssue(path: String, in overlay: SkillOverlay) -> String? {
        let requirements = [
            (isMet: overlay.isExecutable(path), text: Self.executableBitRequirement),
            (isMet: Self.hasShebang(of: path, in: overlay), text: Self.shebangRequirement),
        ]
        let unmet = requirements.filter { !$0.isMet }.map(\.text)
        guard !unmet.isEmpty else { return nil }
        return Self.requirementMessage(path: path, unmet: unmet)
    }

    /// The corrective message for a `path` the combined view holds no copy of,
    /// although the skill confines it.
    ///
    /// The file is not there, thus it carries neither the executable bit nor a
    /// shebang line, and the message names both fixes -- the same message a
    /// file that is there and carries neither one draws.
    ///
    /// - Parameter path: The script's path, relative to the skill directory.
    /// - Returns: The corrective message.
    private static func missingScriptMessage(path: String) -> String {
        Self.requirementMessage(
            path: path, unmet: [Self.executableBitRequirement, Self.shebangRequirement])
    }

    /// The corrective message that names each direct-exec requirement `path`
    /// does not meet.
    ///
    /// - Parameters:
    ///   - path: The script's path, relative to the skill directory.
    ///   - unmet: The requirements the script does not meet, in the order the
    ///     message names them.
    /// - Returns: The corrective message.
    private static func requirementMessage(path: String, unmet: [String]) -> String {
        "The script `\(path)` must \(unmet.joined(separator: " and "))."
    }

    /// The byte offset the first byte of a file stands at.
    private static let firstByteOffset = 0

    /// Whether the winning copy of `relativePath` starts with `shebangPrefix`.
    ///
    /// The overlay reads the first bytes, thus this operation opens no file. A
    /// copy that is shorter than the prefix gives fewer bytes, and a copy that
    /// cannot be read gives nothing; neither one matches the prefix.
    ///
    /// - Parameters:
    ///   - relativePath: The script's path, relative to the skill directory.
    ///   - overlay: The combined view of the layer directories of the skill.
    /// - Returns: `true` when the first two bytes of the copy are `"#!"`.
    private static func hasShebang(of relativePath: String, in overlay: SkillOverlay) -> Bool {
        let prefixRange = Self.firstByteOffset..<(Self.firstByteOffset + Self.shebangPrefix.count)
        return overlay.data(relativePath, in: prefixRange) == Self.shebangPrefix
    }
}
