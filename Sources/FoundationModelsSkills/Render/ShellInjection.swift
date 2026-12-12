import Foundation
import FoundationModelsExtras

/// Pass 2 of the render pipeline: shell-command injection, body renders only.
///
/// Recognizes two forms, both single-shot over the text of the skill (a command's own output is
/// never scanned again, and neither is a value that pass 1 substituted: a command runs only where
/// the text of the skill writes it): inline `` !`command` ``, matched only when the `!` sits at the very start of the
/// text or immediately after a whitespace character (a mid-word `` foo!`cmd` `` never matches, so it
/// is left untouched, verbatim); and fenced ` ```! ` blocks, whose entire fenced region -- opening
/// fence line through closing fence line -- is replaced by its contents' execution. Every match is
/// resolved from one left-to-right scan (`Self.injectionPattern.matches(in:options:range:)`)
/// computed once against the pass's input, so a shell command's own output -- even output shaped
/// like `$0`, another `` !`command` ``, or `{{ HOME }}` -- is bound as a variable of the render
/// after matching has already finished (`TemplateText.bind(_:)`), thus it can never trigger a
/// second match, and Stencil reads it as data and not as template text. A value of pass 1 inside
/// the command of the skill -- `` !`echo $1` `` -- is written into the command line for the
/// shell, as the text of the command says.
///
/// Each recognized command runs via `/bin/sh -c`, with `RenderRequest.skillDirectory` as its
/// working directory and the host process's environment fully inherited. A scrubbed
/// environment would protect nothing while `` !`env` `` runs unscrubbed. Merged stdout+stderr is captured
/// and inlined as plain text at the
/// injection site, with trailing newlines trimmed (matching POSIX `$(...)` command-substitution
/// semantics, the shell convention this syntax otherwise mirrors). Commands re-execute on every
/// `render(_:request:)` call -- this pass holds no cache, so "dynamic at render, static in
/// transcript" falls out of `ShellRenderPass`'s per-call contract with no extra
/// bookkeeping here.
///
/// **The limits.** `CapturedProcess` starts every command, thus each one runs in a process group
/// of its own, and stands in `ProcessRegistry.global` while it runs. A command has no timeout and
/// no output limit, unless the host gives one with `RenderPolicy.shellCommandTimeout` and
/// `RenderPolicy.shellOutputByteLimit`. A cancel of the render kills the whole group of the
/// command. A command that passes a limit of the host writes no output into the body: this pass
/// writes the inert marker of that limit in its place, and the render of the rest of the body goes
/// on.
///
/// **Body only.** `RenderPipeline.renderMetadata` never includes this pass in its pass-set
/// (`description`/`metadata.*` values render at metadata-build/reload/list time, where shell
/// execution would fire on every watcher event rather than once per call) -- enforced entirely
/// by pipeline composition, since `RenderRequest` carries no body-vs-metadata flag for this pass
/// to check itself.
///
/// **Only in the open mode.** In `ToolMode.sandboxed` the pass starts no process: it returns its input
/// with each injection site unchanged, thus a body keeps its `` !`command` `` and ` ```! ` text as
/// the author wrote it. A process that the App Sandbox holds cannot run the commands of a skill, thus
/// the pass does not try.
///
/// **macOS only** -- this package's platform floor already excludes iOS at the
/// manifest level, so no `#if os(macOS)` guard is needed in this file itself.
public struct ShellInjection: ShellRenderPass {
    /// The inert text an injection site is replaced with instead of the output of its command,
    /// naming the reason.
    ///
    /// One shape serves every reason, thus a body reads the same whichever limit stopped the
    /// command, and a host that scans a rendered body reads one form.
    ///
    /// - Parameter reason: Why the site carries no output.
    /// - Returns: The marker text.
    private static func marker(reason: String) -> String {
        "[shell execution \(reason)]"
    }

    /// The inert text an injection site carries when its command passed
    /// `RenderPolicy.shellCommandTimeout` and the runner killed its whole process group.
    ///
    /// The partial output of the command never reaches the body, and the render of the rest of
    /// the body goes on.
    public static let timedOutMarker = marker(reason: "timed out")

    /// The inert text an injection site carries when its command wrote more than
    /// `RenderPolicy.shellOutputByteLimit`.
    ///
    /// No part of the output reaches the body, and the render of the rest of the
    /// body goes on.
    public static let outputOverTheLimitMarker = marker(reason: "output over the limit")

    /// The mode of the tools of the host. In `ToolMode.sandboxed` the pass starts no process.
    ///
    /// Immutable: `SkillsRegistry` builds the pass one time, with its own mode, thus each render
    /// of one registry honors the same mode.
    public let mode: ToolMode

    /// Creates a `ShellInjection` pass.
    ///
    /// - Parameter mode: The mode of the tools of the host. In `ToolMode.open` the pass runs
    ///   each command; in `ToolMode.sandboxed` it leaves each injection site unchanged.
    public init(mode: ToolMode) {
        self.mode = mode
    }

    /// Executes every recognized `` !`command` ``/fenced ` ```! ` injection in `text`, binding
    /// each command's merged, trimmed output as the variable of its injection site.
    ///
    /// - Parameters:
    ///   - text: The input to scan -- pass 1's output, since this pass always runs second
    ///     in the body pass-set (`RenderPipeline.renderBody`). Only its `text` is scanned: the
    ///     values that pass 1 bound are never read for a command.
    ///   - request: The render request this pass runs under; `skillDirectory` supplies the
    ///     working directory every command runs in, and `policy` supplies the limits of each
    ///     command.
    /// - Returns: In `ToolMode.open`, `text` with every recognized injection replaced by the
    ///   reference of its command's output (or, for a limit the command passed, of the matching
    ///   marker). In `ToolMode.sandboxed`, `text` unchanged.
    /// - Throws: `ProcessRunner.Failure` when a command never reached exec -- for example when
    ///   `request.skillDirectory` does not exist.
    public func render(_ text: TemplateText, request: RenderRequest) async throws -> TemplateText {
        guard mode == .open else { return text }
        var result = text
        var injected = ""
        for part in Self.parts(of: text.text) {
            switch part {
            case .literal(let literal):
                injected += literal
            case .command(let command):
                let output = try await Self.run(
                    command: text.resolving(command), workingDirectory: request.skillDirectory,
                    policy: request.policy)
                injected += result.bind(output)
            }
        }
        result.text = injected
        return result
    }

    /// Gives `text` with a placeholder for each injection site, and starts no process.
    ///
    /// The check of a body uses it: Stencil then reads the same template text as in a
    /// render, and not the text of a command. In `ToolMode.sandboxed`, `text` stays unchanged, as
    /// in a render.
    ///
    /// - Parameter text: The output of pass 1.
    /// - Returns: The text for the check of pass 3.
    func skippingCommands(in text: TemplateText) -> TemplateText {
        guard mode == .open else { return text }
        var skipped = ""
        for part in Self.parts(of: text.text) {
            switch part {
            case .literal(let literal): skipped += literal
            case .command: skipped += Self.skippedCommandPlaceholder
            }
        }
        var result = text
        result.text = skipped
        return result
    }

    /// The text in place of a command that `skippingCommands(in:)` does not start.
    private static let skippedCommandPlaceholder = " "

    /// One part of the scanned text.
    private enum Part {
        /// Text with no injection.
        case literal(Substring)

        /// The command of one injection site.
        case command(String)
    }

    /// Scans `text` left to right for every recognized injection.
    ///
    /// - Parameter text: The text to scan.
    /// - Returns: The parts of `text`, in order.
    private static func parts(of text: String) -> [Part] {
        var parts: [Part] = []
        var lastEnd = text.startIndex
        let range = NSRange(text.startIndex..<text.endIndex, in: text)

        for match in injectionPattern.matches(in: text, range: range) {
            guard let matchRange = Range(match.range, in: text) else { continue }
            parts.append(.literal(text[lastEnd..<matchRange.lowerBound]))
            parts.append(.command(command(from: match, in: text)))
            lastEnd = matchRange.upperBound
        }
        return parts + [.literal(text[lastEnd...])]
    }

    // MARK: - Injection classification

    /// The named capture group names `injectionPattern`'s regex string and `command(from:in:)`'s
    /// `NamedCaptureGroup.text(from:name:in:)` lookups share.
    ///
    /// Defined once here so the group names embedded in the regex pattern and the strings used
    /// to look those groups back up can never drift out of sync.
    private enum GroupName {
        static let inlineCommand = "inlineCommand"
        static let fencedCommand = "fencedCommand"
    }

    /// Extracts the command text from one `injectionPattern` match, whichever alternative's
    /// named capture group participated.
    ///
    /// Both alternatives replace their entire match with the command's output -- the inline
    /// form's anchor is a zero-width lookbehind, so no prefix text is ever consumed -- which is
    /// why the two need no further discrimination here.
    ///
    /// - Parameters:
    ///   - match: One match produced by `injectionPattern` against `text`.
    ///   - text: The text `match` was matched against, needed to extract named-group substrings.
    /// - Returns: The command text `match` captured.
    private static func command(from match: NSTextCheckingResult, in text: String) -> String {
        for groupName in [GroupName.inlineCommand, GroupName.fencedCommand] {
            if let command = NamedCaptureGroup.text(from: match, name: groupName, in: text) {
                return command
            }
        }
        preconditionFailure("ShellInjection.injectionPattern matched but no known alternative captured.")
    }

    /// The single-pass injection grammar.
    ///
    /// Two alternatives: inline `` !`command` `` -- whose leading `(?<![^\s])` lookbehind
    /// requires that no non-whitespace character precede the `!`, i.e. that it sit at the very
    /// start of the text or immediately after whitespace (a mid-word `` foo!`cmd` `` has
    /// a letter immediately before its `!`, so it never matches either alternative) -- and a
    /// fenced ` ```! ` block, anchored to its own lines via `.anchorsMatchLines` so `^`/`$` bind
    /// per line rather than only at the whole text's start and end. The fenced content capture
    /// (`[\s\S]*?`) matches across newlines without needing `.dotMatchesLineSeparators`, and its
    /// opening and closing fences each permit spaces and tabs before the end of the line, as
    /// CommonMark does.
    private static let injectionPattern = try! NSRegularExpression(
        pattern:
            #"(?<![^\s])!`(?<\#(GroupName.inlineCommand)>[^`\n]+)`|^```![ \t]*\n(?<\#(GroupName.fencedCommand)>[\s\S]*?)\n```[ \t]*$"#,
        options: [.anchorsMatchLines])

    // MARK: - Execution

    /// The shell every recognized command runs under.
    private static let shellURL = URL(fileURLWithPath: "/bin/sh")

    /// The option that tells the shell to read its command from the argument that follows.
    private static let shellCommandOption = "-c"

    /// Runs `command` via `/bin/sh -c` with `workingDirectory` as its current directory and the
    /// host process's environment fully inherited, capturing merged stdout+stderr.
    ///
    /// The run ends when the shell ends. A process that the command left in the background
    /// continues, and its later output is not in the body. The exit code of the command decides
    /// nothing: a command that failed inlines whatever it wrote, exactly
    /// as `$(...)` of a shell does.
    ///
    /// - Parameters:
    ///   - command: The command string passed to `sh -c`.
    ///   - workingDirectory: The child process's working directory -- the skill's own directory,
    ///     the same working directory rule as the sibling `run script` path.
    ///   - policy: The policy of the render, which carries the timeout and the byte limit.
    /// - Returns: The command's merged stdout+stderr, decoded as UTF-8 with trailing newlines
    ///   trimmed, or the marker of the limit the command passed.
    /// - Throws: `ProcessRunner.Failure` when the shell never reached exec -- for example when
    ///   `workingDirectory` does not exist. `CancellationError` when a cancel of the render
    ///   killed a command with no timeout.
    private static func run(command: String, workingDirectory: URL, policy: RenderPolicy) async throws -> String {
        let process = try await CapturedProcess.run(
            executable: shellURL, arguments: [shellCommandOption, command], workingDirectory: workingDirectory,
            timeout: policy.shellCommandTimeout, folder: .current(otherwise: ProcessOutputFolder()),
            label: "shell-command")
        defer { process.deleteOutputFile() }

        guard process.outcome.termination != .timedOut else { return timedOutMarker }
        if let limit = policy.shellOutputByteLimit, process.outcome.outputLength > limit {
            return outputOverTheLimitMarker
        }
        return trimmingTrailingNewlines(try process.outputText())
    }

    /// Strips every trailing `"\n"` from `text`, mirroring POSIX `$(...)` command-substitution
    /// semantics.
    ///
    /// - Parameter text: The text to trim.
    /// - Returns: `text` with every trailing newline removed; unchanged when `text` has none.
    private static func trimmingTrailingNewlines(_ text: String) -> String {
        var trimmed = Substring(text)
        while trimmed.hasSuffix("\n") {
            trimmed.removeLast()
        }
        return String(trimmed)
    }
}
