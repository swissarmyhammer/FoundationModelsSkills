import Foundation
import FoundationModelsExtras
import FoundationModelsSkills
import Testing

/// Tests for `ShellInjection`, pass 2 of the render pipeline:
/// the recognition grammar (inline vs. fenced vs. mid-word rejection), real execution (merged
/// output, working directory, inherited environment), the `ToolMode.sandboxed` mode,
/// re-execution with no caching, and the single-shot no-re-scan invariant end to end through
/// the full pipeline.
struct ShellInjectionTests {
    /// Creates a fresh, empty temporary directory, resolved to its real (symlink-free) path so
    /// tests that shell out to `pwd` can compare against it directly.
    ///
    /// Each test gets its own directory rather than sharing one, so a side-effect probe (a
    /// touched or appended file) from one test can never be observed by another.
    ///
    /// - Throws: Whatever `FileManager.createDirectory` throws.
    /// - Returns: The new directory's URL.
    private func makeTempDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // `realpath(3)`, not `URL.resolvingSymlinksInPath()`: the latter leaves macOS's
        // `/var` -> `/private/var` symlink unresolved for a `FileManager.temporaryDirectory`
        // path, which would desync this URL from what a spawned child's own `pwd` reports for
        // the identical directory.
        return URL(fileURLWithPath: Self.canonicalPath(of: directory.path), isDirectory: true)
    }

    /// Resolves `path` to its canonical, symlink-free absolute form via `realpath(3)`.
    ///
    /// - Parameter path: The filesystem path to resolve; must already exist.
    /// - Returns: The canonical path, or `path` unchanged on the practically impossible case of
    ///   `realpath` failing for a path this test just created.
    private static func canonicalPath(of path: String) -> String {
        var buffer = [Int8](repeating: 0, count: Int(PATH_MAX))
        guard let resolved = realpath(path, &buffer) else { return path }
        return String(cString: resolved)
    }

    /// Builds a `RenderRequest` with sensible fixed defaults -- callers override only the fields
    /// the test cares about. Mirrors `RenderPipelineTests`'/`ArgumentSubstitutionTests`' own
    /// helper.
    private func request(
        text: String, workingDirectory: URL, policy: RenderPolicy = RenderPolicy()
    ) -> RenderRequest {
        RenderRequest(
            text: text,
            skillDirectory: workingDirectory,
            winningLayer: DotfolderStack.Layer(source: .project, root: workingDirectory),
            policy: policy)
    }

    /// Runs `ShellInjection.render` in `mode` over `text`, wrapping/flattening `QuarantinedText` so
    /// every call site below can pass/receive plain `String`s.
    ///
    /// - Parameters:
    ///   - text: The text to render.
    ///   - mode: The tool mode of the pass. Defaults to `.open`.
    ///   - request: The render request.
    /// - Returns: The flattened result of the pass.
    /// - Throws: Whatever `ShellInjection.render` throws.
    private func render(_ text: String, mode: ToolMode = .open, request: RenderRequest) async throws -> String {
        try await ShellInjection(mode: mode).render(QuarantinedText(original: text), request: request).flattened
    }

    // MARK: - Recognition grammar

    @Test(
        "recognition grammar: inline/fenced forms execute, a mid-word inline form does not",
        arguments: [
            (
                name: "inline at the very start of the text executes",
                body: "!`printf started`", expected: "started"
            ),
            (
                name: "inline after a space executes, preserving the space",
                body: "before !`printf after`", expected: "before after"
            ),
            (
                name: "inline after a newline executes, preserving the newline",
                body: "line one\n!`printf started`", expected: "line one\nstarted"
            ),
            (
                name: "inline after a tab executes, preserving the tab",
                body: "before\t!`printf tabbed`", expected: "before\ttabbed"
            ),
            (
                name: "a mid-word inline form does not execute and stays fully literal",
                body: "text!`printf nope`", expected: "text!`printf nope`"
            ),
            (
                name: "a fenced block executes, replacing the whole fenced region",
                body: "```!\nprintf fenced\n```", expected: "fenced"
            ),
            (
                name: "spaces and tabs after the opening marker do not change a fenced block",
                body: "```! \t \nprintf fenced\n```", expected: "fenced"
            ),
            (
                name: "a fenced block with more text after the marker does not execute",
                body: "```! bash\nprintf nope\n```", expected: "```! bash\nprintf nope\n```"
            ),
        ])
    func recognitionGrammarMatchesExpectedForm(name: String, body: String, expected: String) async throws {
        let workingDirectory = try makeTempDirectory()
        let result = try await render(body, request: request(text: body, workingDirectory: workingDirectory))
        #expect(result == expected, "\(name)")
    }

    // MARK: - Span-boundary grammar: the flattened text decides, not the span

    /// A pipeline of the REAL passes 1 and 2 -- pass 1 splits the body into
    /// `.original`/`.quarantined` spans around every `$ARGUMENTS` splice, so
    /// pass 2 scans span edges that sit mid-word, after whitespace, or after
    /// a newline in the flattened text. Pass 3 stays identity by default: nothing below
    /// carries Stencil syntax, and the span matrix is this pass's own.
    ///
    /// - Parameter stencil: Pass 3. Defaults to `IdentityRenderPass`.
    /// - Returns: The pipeline, with the shell injection in the `.open` mode.
    private func passOneAndTwoPipeline(stencil: any RenderPass = IdentityRenderPass()) -> RenderPipeline {
        RenderPipeline(
            argumentSubstitution: ArgumentSubstitution(), shellInjection: ShellInjection(mode: .open),
            stencil: stencil)
    }

    @Test(
        "span-boundary grammar: only a line start or whitespace in the FLATTENED text enables an injection",
        arguments: [
            (
                name: "mid-word after a splice does not execute",
                body: "abc$ARGUMENTS!`printf pwned`", argument: "X", expected: "abcX!`printf pwned`"
            ),
            (
                name: "directly after a splice at the body start does not execute",
                body: "$ARGUMENTS!`printf pwned`", argument: "X", expected: "X!`printf pwned`"
            ),
            (
                name: "after a space that follows a splice executes",
                body: "$ARGUMENTS !`printf ran`", argument: "X", expected: "X ran"
            ),
            (
                name: "after a newline that follows a splice executes",
                body: "$ARGUMENTS\n!`printf ran`", argument: "X", expected: "X\nran"
            ),
            (
                name: "whitespace carried in from the spliced value itself executes",
                body: "$ARGUMENTS!`printf ran`", argument: "X ", expected: "X ran"
            ),
            (
                name: "the very start of the body still executes ahead of a splice",
                body: "!`printf ran` $ARGUMENTS", argument: "X", expected: "ran X"
            ),
            (
                name: "a fenced block on the line after a splice executes",
                body: "$ARGUMENTS\n```!\nprintf fenced\n```", argument: "X", expected: "X\nfenced"
            ),
            (
                name: "a fenced opener directly after a splice is not at a line start and does not execute",
                body: "$ARGUMENTS```!\nprintf nope\n```", argument: "X", expected: "X```!\nprintf nope\n```"
            ),
        ])
    func spanBoundaryGrammarFollowsTheFlattenedText(name: String, body: String, argument: String, expected: String)
        async throws
    {
        let workingDirectory = try makeTempDirectory()
        var renderRequest = request(text: body, workingDirectory: workingDirectory)
        renderRequest.arguments = [argument]

        let result = try await passOneAndTwoPipeline().renderBody(renderRequest)

        #expect(result == expected, "\(name)")
    }

    @Test func midWordInjectionAfterAPositionalSpliceNeverSpawnsAProcess() async throws {
        let workingDirectory = try makeTempDirectory()
        let probeFile = workingDirectory.appendingPathComponent("pwned.txt")
        let body = "abc$1!`touch pwned.txt`"
        var renderRequest = request(text: body, workingDirectory: workingDirectory)
        renderRequest.arguments = ["first", "second"]

        let result = try await passOneAndTwoPipeline().renderBody(renderRequest)

        #expect(result == "abcsecond!`touch pwned.txt`\n\nARGUMENTS: first second")
        #expect(!FileManager.default.fileExists(atPath: probeFile.path))
    }

    // MARK: - Execution

    @Test func executesInlineCommandAndInlinesItsOutput() async throws {
        let workingDirectory = try makeTempDirectory()
        let result = try await render(
            "!`printf hello`", request: request(text: "!`printf hello`", workingDirectory: workingDirectory))
        #expect(result == "hello")
    }

    @Test func mergesStdoutAndStderrIntoOneInlinedOutput() async throws {
        let workingDirectory = try makeTempDirectory()
        let body = "!`echo out; echo err 1>&2`"
        let result = try await render(body, request: request(text: body, workingDirectory: workingDirectory))
        #expect(result.contains("out"))
        #expect(result.contains("err"))
    }

    @Test func runsWithTheSkillDirectoryAsItsWorkingDirectory() async throws {
        let workingDirectory = try makeTempDirectory()
        let body = "!`pwd`"
        let result = try await render(body, request: request(text: body, workingDirectory: workingDirectory))
        #expect(result == workingDirectory.path)
    }

    /// The command sees the environment of the host process. The test reads
    /// a variable that the process already has, `HOME`: a `setenv` here could
    /// change the environment array while a parallel test spawns a process,
    /// and `posix_spawn` then fails.
    @Test func inheritsTheHostProcessEnvironment() async throws {
        let home = try #require(ProcessInfo.processInfo.environment["HOME"])

        let workingDirectory = try makeTempDirectory()
        let body = "!`echo $HOME`"
        let result = try await render(body, request: request(text: body, workingDirectory: workingDirectory))
        #expect(result == home)
    }

    // MARK: - The sandboxed mode: each injection site unchanged, nothing runs

    @Test func theSandboxedModeLeavesAnInlineInjectionUnchanged() async throws {
        let workingDirectory = try makeTempDirectory()
        let body = "Before !`touch sideeffect.txt` after"

        let result = try await render(
            body, mode: .sandboxed, request: request(text: body, workingDirectory: workingDirectory))

        #expect(result == body)
    }

    @Test func theSandboxedModeLeavesAFencedInjectionUnchanged() async throws {
        let workingDirectory = try makeTempDirectory()
        let body = "Before\n```!\ntouch sideeffect.txt\n```\nafter"

        let result = try await render(
            body, mode: .sandboxed, request: request(text: body, workingDirectory: workingDirectory))

        #expect(result == body)
    }

    @Test func theSandboxedModeRunsNothing() async throws {
        let workingDirectory = try makeTempDirectory()
        let probeFile = workingDirectory.appendingPathComponent("sideeffect.txt")
        let body = "!`touch sideeffect.txt`\n```!\ntouch sideeffect.txt\n```"

        _ = try await render(body, mode: .sandboxed, request: request(text: body, workingDirectory: workingDirectory))

        #expect(!FileManager.default.fileExists(atPath: probeFile.path))
    }

    // MARK: - Re-execution: no caching

    @Test func reRenderingTheSamePassReExecutesTheCommand() async throws {
        let workingDirectory = try makeTempDirectory()
        let counterFile = workingDirectory.appendingPathComponent("counter.txt")
        let body = "!`echo tick >> counter.txt`"
        let renderRequest = request(text: body, workingDirectory: workingDirectory)

        _ = try await render(body, request: renderRequest)
        _ = try await render(body, request: renderRequest)

        let counterContents = try String(contentsOf: counterFile, encoding: .utf8)
        let tickCount = counterContents.split(separator: "\n").count
        #expect(tickCount == 2)
    }

    // MARK: - Body-only, proven end to end with a real instance

    @Test func metadataRenderNeverExecutesEvenValidInjectionSyntax() throws {
        let workingDirectory = try makeTempDirectory()
        let probeFile = workingDirectory.appendingPathComponent("metadata-sideeffect.txt")
        let text = "!`touch metadata-sideeffect.txt`"
        let pipeline = passOneAndTwoPipeline()

        let result = try pipeline.renderMetadata(request(text: text, workingDirectory: workingDirectory))

        #expect(result == text)
        #expect(!FileManager.default.fileExists(atPath: probeFile.path))
    }

    // MARK: - Single-shot: injected output is never re-scanned, end to end

    @Test func fullBodyRenderKeepsInjectedShellOutputLiteralThroughLaterPasses() async throws {
        // The sentinel file's content is written directly to disk -- never through this pass's
        // own regex or through `ArgumentSubstitution` -- so it can carry `$0`, another
        // `` !`command` ``, and `{{ HOME }}` verbatim with no quoting gymnastics at all. If either
        // pass re-scanned pass 2's injected output, one of these three would be transformed;
        // none is. Wired with the REAL `StencilPass`, not `IdentityRenderPass` -- an identity
        // pass 3 can never disprove re-scanning, since it never interprets `{{ }}` either way.
        let workingDirectory = try makeTempDirectory()
        let sentinel = "$0 !`echo hi` {{ HOME }}"
        try sentinel.write(
            to: workingDirectory.appendingPathComponent("sentinel.txt"), atomically: true, encoding: .utf8)

        let body = """
            Argument zero is: $0

            Shell says: !`cat sentinel.txt`
            """
        // Pass 3 gets the real process environment, thus `{{ HOME }}` names a
        // value that a template of this render could resolve. The assertion
        // below then proves the quarantine, and not an empty ladder.
        let pipeline = passOneAndTwoPipeline(stencil: StencilPass(environment: ProcessInfo.processInfo.environment))
        var renderRequest = request(text: body, workingDirectory: workingDirectory)
        renderRequest.arguments = ["real-value"]

        let result = try await pipeline.renderBody(renderRequest)

        // Pass 1 legitimately substituted the `$0` outside the injection...
        #expect(result.contains("Argument zero is: real-value"))
        // ...but the sentinel text pass 2 spliced in afterward stays byte-for-byte literal:
        // its own `$0` was never handed back to pass 1, its own `` !`echo hi` `` was never
        // handed back to this pass, and its own `{{ HOME }}` was never handed to the REAL pass
        // 3 -- if it had been, this would read the host's actual `$HOME` value instead.
        #expect(result.contains("Shell says: \(sentinel)"))
    }

    // MARK: - The limits the policy carries

    /// The timeout the limit cases give the policy. Short, so a command that
    /// the timeout must kill gives its marker at once.
    private static let shortTimeout: Duration = .milliseconds(500)

    /// The byte limit the limit case gives the policy.
    private static let smallByteLimit = 64

    /// The count of bytes `longOutputCommand` writes: more than
    /// `smallByteLimit`, thus the output passes the limit.
    private static let longOutputByteCount = 1000

    /// A command that writes `longOutputByteCount` bytes on one line.
    private static let longOutputCommand = "printf '%0\(longOutputByteCount)d' 0"

    /// The count of minutes in `commandTimeLimit`.
    ///
    /// One minute is the smallest limit that `.timeLimit` accepts, because
    /// the trait counts only whole minutes. One minute is far above
    /// `shortTimeout` plus the start and the kill of a process on a host
    /// with a high load.
    private static let commandTimeLimitMinutes = 1

    /// The time limit of each case that proves that the timeout does not let
    /// `endlessCommand` hold the render.
    ///
    /// The time is the subject of these cases. The source of the limit is
    /// the natural end of `endlessCommand`, at `endlessCommandSeconds`. A
    /// render that waits for the command, or a kill that does not reach the
    /// command, ends only at that natural end, and can then look correct.
    /// The limit comes before that end, thus such a render fails the case.
    private static let commandTimeLimit: TimeLimitTrait.Duration = .minutes(commandTimeLimitMinutes)

    /// The count of seconds in one minute.
    private static let secondsPerMinute = 60

    /// How many times longer `endlessCommand` runs than `commandTimeLimit`.
    /// The large margin makes sure that the limit always comes before the
    /// natural end of the command.
    private static let endlessCommandMarginFactor = 60

    /// The count of seconds `endlessCommand` sleeps: `commandTimeLimit` times
    /// `endlessCommandMarginFactor`.
    private static let endlessCommandSeconds =
        commandTimeLimitMinutes * secondsPerMinute * endlessCommandMarginFactor

    /// A command that does not end in the time of a case, thus only the
    /// timeout ends it.
    private static let endlessCommand = "sleep \(endlessCommandSeconds)"

    /// A command that passes the timeout gives the marker, and the render
    /// gives that marker back at once.
    ///
    /// `commandTimeLimit` is the second half of the proof: a render that
    /// waited for `endlessCommand` would pass that limit.
    @Test(.timeLimit(ShellInjectionTests.commandTimeLimit))
    func aCommandThatPassesTheTimeoutGivesTheMarker() async throws {
        let workingDirectory = try makeTempDirectory()
        let body = "!`\(Self.endlessCommand)`"

        let result = try await render(
            body,
            request: request(
                text: body, workingDirectory: workingDirectory,
                policy: RenderPolicy(shellCommandTimeout: Self.shortTimeout)))

        #expect(result == ShellInjection.timedOutMarker)
    }

    /// A command that writes more than the byte limit gives the marker, and
    /// the render writes no part of the output.
    @Test func aCommandThatWritesPastTheByteLimitGivesTheMarkerAndNoOutput() async throws {
        let workingDirectory = try makeTempDirectory()
        let body = "!`\(Self.longOutputCommand)`"

        let result = try await render(
            body,
            request: request(
                text: body, workingDirectory: workingDirectory,
                policy: RenderPolicy(shellOutputByteLimit: Self.smallByteLimit)))

        #expect(result == ShellInjection.outputOverTheLimitMarker)
        #expect(!result.contains("0"))
    }

    /// The file the group-kill case writes the process id of the grandchild
    /// into.
    private static let childPIDFileName = "child-pid.txt"

    /// A command that starts `endlessCommand` in the background, writes the
    /// process id of that grandchild to `childPIDFileName`, and then waits.
    ///
    /// The shell and the grandchild share one process group, thus the kill at
    /// the timeout must reach both.
    private static let backgroundingCommand =
        "\(endlessCommand) & echo $! > \(childPIDFileName); wait"

    /// After the timeout no child of the command is alive: the runner kills
    /// the whole process group, not the shell alone.
    ///
    /// `commandTimeLimit` is a part of the proof: a kill that did not reach
    /// the grandchild lets it run to the natural end of `endlessCommand`, and
    /// the wait for its end would then pass that limit.
    @Test(.timeLimit(ShellInjectionTests.commandTimeLimit))
    func aCommandThatPassesTheTimeoutLeavesNoChildAlive() async throws {
        let workingDirectory = try makeTempDirectory()
        let body = "!`\(Self.backgroundingCommand)`"

        let result = try await render(
            body,
            request: request(
                text: body, workingDirectory: workingDirectory,
                policy: RenderPolicy(shellCommandTimeout: Self.shortTimeout)))

        #expect(result == ShellInjection.timedOutMarker)
        let pidFile = workingDirectory.appendingPathComponent(Self.childPIDFileName)
        let pidText = try String(contentsOf: pidFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let childPID = try #require(pid_t(pidText), "the command must write the process id of its grandchild")
        try await ProcessExitSignal.wait(for: childPID)
    }

    /// A slow command does not stop the render of the rest of the body: the
    /// fast command after it gives its own output.
    ///
    /// `commandTimeLimit` is a part of the proof: a render that waited for
    /// the slow command would pass that limit.
    @Test(.timeLimit(ShellInjectionTests.commandTimeLimit))
    func aSlowCommandDoesNotStopTheRenderOfTheRestOfTheBody() async throws {
        let workingDirectory = try makeTempDirectory()
        let body = "slow !`\(Self.endlessCommand)` fast !`printf quick`"

        let result = try await render(
            body,
            request: request(
                text: body, workingDirectory: workingDirectory,
                policy: RenderPolicy(shellCommandTimeout: Self.shortTimeout)))

        #expect(result == "slow \(ShellInjection.timedOutMarker) fast quick")
    }

    /// With no limit of the host, the pass inlines the full output of a
    /// command.
    @Test func withTheDefaultPolicyALongOutputIsComplete() async throws {
        let workingDirectory = try makeTempDirectory()
        let policy = RenderPolicy()
        #expect(policy.shellCommandTimeout == nil)
        #expect(policy.shellOutputByteLimit == nil)
        let body = "!`printf '%0\(Self.hugeOutputByteCount)d' 0`"

        let result = try await render(body, request: request(text: body, workingDirectory: workingDirectory))

        #expect(result == String(repeating: "0", count: Self.hugeOutputByteCount))
    }

    /// A count of bytes above the limit of 1 MiB that the pass had before.
    private static let hugeOutputByteCount = 2_000_000

    // MARK: - git-context fixture: preload: true + a deterministic injection

    @Test func gitContextFixturePreloadsAndRendersItsDeterministicInjection() async throws {
        let url = FixtureLibrary.url(relativePath: "project/.skills/git-context/SKILL.md")
        let text = try String(contentsOf: url, encoding: .utf8)
        let skill = try #require(
            FixtureLibrary.decodedSkill(text: text), "the git-context fixture must decode")

        #expect(skill.frontmatter.preload == true)

        let pipeline = passOneAndTwoPipeline()
        let result = try await pipeline.renderBody(
            request(
                text: skill.body,
                workingDirectory: FixtureLibrary.url(relativePath: "project/.skills/git-context")))

        #expect(result.contains("on branch main, working tree clean"))
    }
}
