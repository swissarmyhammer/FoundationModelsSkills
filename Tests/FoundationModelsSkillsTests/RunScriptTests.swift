import Darwin
import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Operations
import Testing

@testable import FoundationModelsSkills

/// Tests for the `run script` operation: the triple gate,
/// unknown/model-hidden id correctives, the two path guards (`scripts/`
/// prefix, then confinement), the absolute paths, the direct-exec
/// eligibility check (executable bit + shebang), process-group timeout kill, the
/// failed-to-start branch of `RunScript`, the `generatedContent`
/// round trip, and a golden result against the static `release-notes`
/// fixture.
struct RunScriptTests {
    /// The `timeout` of the round-trip tests.
    private static let sampleTimeoutSeconds = 5

    /// Builds a `SkillsToolContext` over `roots` in `mode`, via the shared
    /// `ResourceTestSupport.makeContext(roots:mode:policy:)` --
    /// `ResourceOpsTests` builds one the identical way, minus this `mode`
    /// parameter.
    ///
    /// - Parameters:
    ///   - roots: The registry roots to build over. Defaults to the
    ///     fixture library.
    ///   - mode: The tool mode of the registry and the context. Defaults to
    ///     `ToolMode.open`.
    /// - Returns: The assembled context.
    /// - Throws: Whatever `SkillsToolContext.init` throws.
    private static func makeContext(
        roots: [URL] = [ResourceTestSupport.projectSkillsRoot], mode: ToolMode = .open
    ) throws -> SkillsToolContext {
        try ResourceTestSupport.makeContext(roots: roots, mode: mode)
    }

    // MARK: - Gate matrix

    @Test func runScriptSucceedsWhenGranted() async throws {
        let output = try await RunScript(id: "release-notes", path: "scripts/build.sh").execute(in: Self.makeContext())

        guard case .success(let result) = output else {
            Issue.record("expected a success outcome, got \(output)")
            return
        }
        #expect(result.status == "completed")
        #expect(result.exitCode == 0)
    }

    @Test func runScriptRefusesInTheSandboxedMode() async throws {
        let context = try Self.makeContext(mode: .sandboxed)
        let output = try await RunScript(id: "release-notes", path: "scripts/build.sh").execute(in: context)

        guard case .corrective(let message) = output else {
            Issue.record("expected a corrective outcome, got \(output)")
            return
        }
        #expect(message.contains(ToolMode.sandboxed.rawValue))
    }

    // MARK: - Mode-first ordering: gate 1 precedes id lookup/path resolution

    @Test(
        "in the sandboxed mode, ANY path (valid, unknown id, escaping) draws the identical mode corrective",
        arguments: [
            (name: "a valid id and path", id: "release-notes", path: "scripts/build.sh"),
            (name: "an unknown id", id: "does-not-exist", path: "scripts/build.sh"),
            (name: "a path not under scripts/", id: "release-notes", path: "references/changelog.md"),
            (name: "a path confinement escape", id: "release-notes", path: "../../etc/passwd"),
            (name: "an absolute path outside the skill", id: "release-notes", path: ResourceTestSupport.systemFilePath),
            (
                name: "an absolute path in the skill", id: "release-notes",
                path: RunScriptTests.absoluteFixtureScriptPath
            ),
        ])
    func modeGateFiresBeforeAnyIDOrPathResolution(name: String, id: String, path: String) async throws {
        let context = try Self.makeContext(mode: .sandboxed)

        let output = try await RunScript(id: id, path: path).execute(in: context)

        guard case .corrective(let message) = output else {
            Issue.record("expected a corrective outcome, got \(output)")
            return
        }
        #expect(message == "Script execution is not available in the sandboxed mode.", "\(name)")
    }

    @Test func runScriptRefusesWithNoGrantAtAll() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ResourceTestSupport.writeMinimalSkillFile(id: "no-grant", in: root, allowedTools: nil)
        try ResourceTestSupport.writeExecutableShebangScript(named: "run.sh", inSkillID: "no-grant", under: root)

        let output = try await RunScript(id: "no-grant", path: "scripts/run.sh").execute(
            in: Self.makeContext(roots: [root]))

        guard case .corrective(let message) = output else {
            Issue.record("expected a corrective outcome, got \(output)")
            return
        }
        #expect(message.contains("not pre-approved"))
    }

    @Test func runScriptRefusesWithANonMatchingGlob() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ResourceTestSupport.writeMinimalSkillFile(
            id: "narrow-grant", in: root, allowedTools: "Script(scripts/other/*)")
        try ResourceTestSupport.writeExecutableShebangScript(named: "run.sh", inSkillID: "narrow-grant", under: root)

        let output = try await RunScript(id: "narrow-grant", path: "scripts/run.sh").execute(
            in: Self.makeContext(roots: [root]))

        guard case .corrective(let message) = output else {
            Issue.record("expected a corrective outcome, got \(output)")
            return
        }
        #expect(message.contains("not pre-approved"))
    }

    // MARK: - The combined view of the layer directories

    /// The id of the skill that the two layer directories of the combined-view
    /// tests give.
    private static let overlaySkillID = "overlay-script"

    /// The file name of the script of the combined-view tests.
    private static let overlayScriptName = "report.sh"

    /// The skill-relative path of that script.
    private static let overlayScriptPath = "scripts/\(overlayScriptName)"

    /// The word the copy of the lower layer writes.
    private static let lowerLayerWord = "lower-layer"

    /// The word the copy of the higher layer writes.
    private static let higherLayerWord = "higher-layer"

    /// A script that writes `word` and stops.
    ///
    /// The two copies of one path write different words, thus the output of a
    /// run names the layer that gave the copy that ran.
    ///
    /// - Parameter word: The word the script writes.
    /// - Returns: The whole text of the script, the shebang line included.
    private static func script(writing word: String) -> String {
        "#!/bin/sh\necho \(word)\n"
    }

    /// The one output line a script of `script(writing:)` gives.
    ///
    /// - Parameter word: The word the script wrote.
    /// - Returns: The line as `RunScriptResult.output` numbers it.
    private static func onlyOutputLine(of word: String) -> String {
        "1: \(word)"
    }

    /// The unit of override is the file, thus a script that only a lower layer
    /// holds runs, although a higher layer gives the `SKILL.md` of the skill.
    @Test func aScriptThatOnlyALowerLayerHoldsRuns() async throws {
        let directories = try LayerFixtureSupport.makeLayerDirectories(count: 2)
        defer { LayerFixtureSupport.removeDirectories(directories) }
        let (lower, higher) = (directories[0], directories[1])
        try ResourceTestSupport.writeExecutableShebangScript(
            named: Self.overlayScriptName, inSkillID: Self.overlaySkillID, under: lower,
            contents: Self.script(writing: Self.lowerLayerWord))
        try ResourceTestSupport.writeMinimalSkillFile(
            id: Self.overlaySkillID, in: higher, allowedTools: ResourceTestSupport.everyScriptGrant)

        let output = try await RunScript(id: Self.overlaySkillID, path: Self.overlayScriptPath)
            .execute(in: Self.makeContext(roots: [lower, higher]))

        let result = try #require(
            ResourceTestSupport.successResult(of: output), "expected a success outcome, got \(output)")
        #expect(result.status == "completed")
        #expect(result.output == [Self.onlyOutputLine(of: Self.lowerLayerWord)])
    }

    /// Two layers hold one script path, thus the copy of the higher layer
    /// runs, although the lower layer gives the `SKILL.md` of the skill.
    @Test func aScriptThatTwoLayersHoldRunsTheCopyOfTheHigherLayer() async throws {
        let directories = try LayerFixtureSupport.makeLayerDirectories(count: 2)
        defer { LayerFixtureSupport.removeDirectories(directories) }
        let (lower, higher) = (directories[0], directories[1])
        try ResourceTestSupport.writeMinimalSkillFile(
            id: Self.overlaySkillID, in: lower, allowedTools: ResourceTestSupport.everyScriptGrant)
        try ResourceTestSupport.writeExecutableShebangScript(
            named: Self.overlayScriptName, inSkillID: Self.overlaySkillID, under: lower,
            contents: Self.script(writing: Self.lowerLayerWord))
        try ResourceTestSupport.writeExecutableShebangScript(
            named: Self.overlayScriptName, inSkillID: Self.overlaySkillID, under: higher,
            contents: Self.script(writing: Self.higherLayerWord))

        let output = try await RunScript(id: Self.overlaySkillID, path: Self.overlayScriptPath)
            .execute(in: Self.makeContext(roots: [lower, higher]))

        let result = try #require(
            ResourceTestSupport.successResult(of: output), "expected a success outcome, got \(output)")
        #expect(result.status == "completed")
        #expect(result.output == [Self.onlyOutputLine(of: Self.higherLayerWord)])
    }

    // MARK: - Unknown / model-hidden id

    @Test func runScriptOnAnUnknownIDDrawsACorrective() async throws {
        let output = try await RunScript(id: "nonexistent", path: "scripts/build.sh").execute(in: Self.makeContext())

        guard case .corrective(let message) = output else {
            Issue.record("expected a corrective outcome, got \(output)")
            return
        }
        #expect(message.contains("not currently usable"))
    }

    @Test func runScriptOnAModelHiddenIDDrawsACorrective() async throws {
        // `deploy` carries `disable-model-invocation: true` -- present on
        // the user `/` menu but not usable via this model-only operation.
        let output = try await RunScript(id: "deploy", path: "scripts/build.sh").execute(in: Self.makeContext())

        guard case .corrective(let message) = output else {
            Issue.record("expected a corrective outcome, got \(output)")
            return
        }
        #expect(message.contains("deploy"))
    }

    // MARK: - Path guards: the `scripts/` prefix check precedes confinement

    /// Both guards sit past gate 1 (host policy), the id lookup, and before
    /// the grant check, so the fixture enables script execution (the default
    /// `RenderPolicy()`) and grants every script via a bare `Script`. Each
    /// guard reads the `path` string before any filesystem access, so no
    /// script file needs to exist for either corrective to fire.
    @Test(
        "under a full grant, a path outside scripts/ draws the not-runnable corrective, and a scripts/-prefixed escape draws the confinement one",
        arguments: [
            (
                name: "a script at the skill root, not under scripts/",
                path: "hello.sh",
                expected: "The path `hello.sh` is not runnable: `run script` only executes files under `scripts/`."
            ),
            (
                name: "a scripts/-prefixed path that escapes the skill directory",
                path: "scripts/../../outside.sh",
                expected:
                    "The path `scripts/../../outside.sh` is not accessible: it must resolve to a location inside the skill directory."
            ),
        ])
    func pathGuardsFireInOrderUnderAFullGrant(name: String, path: String, expected: String) async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ResourceTestSupport.writeMinimalSkillFile(id: "path-guards", in: root, allowedTools: "Script")

        let output = try await RunScript(id: "path-guards", path: path).execute(in: Self.makeContext(roots: [root]))

        guard case .corrective(let message) = output else {
            Issue.record("expected a corrective outcome, got \(output)")
            return
        }
        #expect(message == expected, "\(name)")
    }

    // MARK: - Absolute paths

    /// The id of the fixture skill that holds a script.
    private static let fixtureSkillID = "release-notes"

    /// The path of the script of the fixture skill, relative to the skill
    /// directory.
    private static let fixtureScriptPath = "scripts/build.sh"

    /// The absolute path of the script of the fixture skill.
    private static var absoluteFixtureScriptPath: String {
        ResourceTestSupport.absoluteSkillFilePath(
            root: ResourceTestSupport.projectSkillsRoot, id: fixtureSkillID, path: fixtureScriptPath)
    }

    /// The model can give the absolute path of a script of the skill. The
    /// script runs, and the result names the relative path.
    @Test func anAbsoluteScriptPathInTheSkillRuns() async throws {
        let output = try await RunScript(id: Self.fixtureSkillID, path: Self.absoluteFixtureScriptPath)
            .execute(in: Self.makeContext())

        let result = try #require(
            ResourceTestSupport.successResult(of: output), "expected a success outcome, got \(output)")
        #expect(result.status == "completed")
        #expect(result.path == Self.fixtureScriptPath)
    }

    /// The denied corrective names the path that the model gave.
    @Test func anAbsolutePathOutsideTheSkillDrawsTheDeniedCorrective() async throws {
        let path = ResourceTestSupport.systemFilePath

        let output = try await RunScript(id: Self.fixtureSkillID, path: path).execute(in: Self.makeContext())

        #expect(ResourceTestSupport.correctiveMessage(of: output) == ResourcePathRules.deniedMessage(path: path))
    }

    // MARK: - Direct-exec eligibility: executable bit + shebang

    @Test func runScriptRefusesANonExecutableFile() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ResourceTestSupport.writeMinimalSkillFile(id: "not-executable", in: root, allowedTools: "Script")
        let scriptURL = try ResourceTestSupport.scriptsDirectory(inSkillID: "not-executable", under: root)
            .appendingPathComponent("run.sh")
        try "#!/bin/sh\necho hi\n".write(to: scriptURL, atomically: true, encoding: .utf8)
        // Deliberately not marked executable.

        let output = try await RunScript(id: "not-executable", path: "scripts/run.sh").execute(
            in: Self.makeContext(roots: [root]))

        guard case .corrective(let message) = output else {
            Issue.record("expected a corrective outcome, got \(output)")
            return
        }
        #expect(message.contains("executable bit"))
    }

    @Test func runScriptRefusesAFileWithNoShebang() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ResourceTestSupport.writeMinimalSkillFile(id: "no-shebang", in: root, allowedTools: "Script")
        let scriptURL = try ResourceTestSupport.scriptsDirectory(inSkillID: "no-shebang", under: root)
            .appendingPathComponent("run.sh")
        try "echo hi\n".write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let output = try await RunScript(id: "no-shebang", path: "scripts/run.sh").execute(
            in: Self.makeContext(roots: [root]))

        guard case .corrective(let message) = output else {
            Issue.record("expected a corrective outcome, got \(output)")
            return
        }
        #expect(message.contains("shebang"))
    }

    // MARK: - Timeout + process-group kill

    @Test func runScriptTimesOutAndKillsTheWholeProcessGroup() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ResourceTestSupport.writeMinimalSkillFile(id: "sleeper", in: root, allowedTools: "Script")
        let scriptURL = try ResourceTestSupport.scriptsDirectory(inSkillID: "sleeper", under: root)
            .appendingPathComponent("sleep-and-background.sh")
        try """
        #!/bin/sh
        sleep 100 &
        echo "child pid: $!"
        wait
        """.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let output = try await RunScript(id: "sleeper", path: "scripts/sleep-and-background.sh", timeout: 1).execute(
            in: Self.makeContext(roots: [root]))

        guard case .success(let result) = output else {
            Issue.record("expected a success outcome carrying a timed_out status, got \(output)")
            return
        }
        #expect(result.status == "timed_out")
        #expect(result.exitCode == nil)

        let childPIDLine = try #require(result.output.first { $0.contains("child pid:") })
        let childPIDText = childPIDLine.split(separator: ":").last?.trimmingCharacters(in: .whitespaces)
        let childPID = try #require(childPIDText.flatMap(pid_t.init))

        // The direct child (the `#!/bin/sh` interpreter) and everything it
        // spawned share its process group. Thus the group-wide SIGKILL ends
        // the grandchild, and the kernel tells it.
        try await ProcessExitSignal.wait(for: childPID)
    }

    // MARK: - No timeout and no output limit

    /// The number of lines that the script of the output cases writes: more
    /// than the 32 lines that the result had before.
    private static let outputLineCount = 100

    /// Writes a skill with the script `scripts/writer.sh`, which writes
    /// `outputLineCount` lines.
    ///
    /// - Returns: The layer root. The caller removes it.
    private static func makeWriterSkill() throws -> URL {
        let root = try HotReloadTestSupport.makeTempDirectory()
        try ResourceTestSupport.writeMinimalSkillFile(id: "writer", in: root, allowedTools: "Script")
        try ResourceTestSupport.writeExecutableShebangScript(
            named: "writer.sh", inSkillID: "writer", under: root,
            contents: "#!/bin/sh\nseq -f 'line %g' 1 \(outputLineCount)\n")
        return root
    }

    /// The full output of the script of `makeWriterSkill()`, as the result
    /// gives it.
    private static let fullOutput = (1...outputLineCount).map { "\($0): line \($0)" }

    @Test func runScriptGivesEachLineOfTheOutput() async throws {
        let root = try Self.makeWriterSkill()
        defer { try? FileManager.default.removeItem(at: root) }

        let context = try Self.makeContext(roots: [root])

        let output = try await RunScript(id: "writer", path: "scripts/writer.sh").execute(in: context)

        let result = try #require(ResourceTestSupport.successResult(of: output))
        #expect(result.lines == Self.outputLineCount)
        #expect(result.output == Self.fullOutput)
        #expect(try FileManager.default.contentsOfDirectory(atPath: context.outputFolder.url.path).isEmpty)
    }

    /// An output that does not fit in the context of the model is cut, and the
    /// mark names a file that has the full output.
    @Test func runScriptCutsTheOutputToTheBudgetAndNamesTheFileWithTheFullOutput() async throws {
        let root = try Self.makeWriterSkill()
        defer { try? FileManager.default.removeItem(at: root) }
        let room = 700
        var context: SkillsToolContext? = try Self.makeContext(roots: [root])
        let folder = try #require(context?.outputFolder.url)

        let output = try await BudgetedCall.run(op: RunScript.opString, room: room) { [context] in
            try await RunScript(id: "writer", path: "scripts/writer.sh").execute(in: #require(context))
        }

        let result = try #require(ResourceTestSupport.successResult(of: output))
        #expect(try BudgetedCall.encodedCount(of: result) <= room)
        #expect(result.lines == Self.outputLineCount)
        #expect(result.output.first == Self.fullOutput.first)
        let mark = try #require(result.output.last)
        let path = try #require(mark.split(separator: "`").dropFirst().first.map(String.init))
        #expect(URL(fileURLWithPath: path).deletingLastPathComponent().path == folder.path)
        #expect(try Self.permissions(atPath: folder.path) == 0o700)
        #expect(try Self.permissions(atPath: path) == 0o600)
        let file = try String(contentsOfFile: path, encoding: .utf8)
        #expect(file == (1...Self.outputLineCount).map { "line \($0)\n" }.joined())

        context = nil
        #expect(!FileManager.default.fileExists(atPath: folder.path), "the release of the context deletes the folder")
    }

    /// With a folder of the host, the file is there, and the release of the
    /// context does not delete it.
    @Test func theFullOutputIsInTheFolderOfTheHost() async throws {
        let root = try Self.makeWriterSkill()
        defer { try? FileManager.default.removeItem(at: root) }
        let parent = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let folder = parent.appendingPathComponent("session-output", isDirectory: true)

        // The context goes away with the call.
        let output = try await BudgetedCall.run(op: RunScript.opString, room: 700, outputFolder: folder) {
            try await RunScript(id: "writer", path: "scripts/writer.sh").execute(in: Self.makeContext(roots: [root]))
        }

        let result = try #require(ResourceTestSupport.successResult(of: output))
        let name = try #require(FileManager.default.contentsOfDirectory(atPath: folder.path).first)
        #expect(result.output.last?.contains("\(folder.lastPathComponent)/\(name)") == true)
        #expect(try Self.permissions(atPath: folder.path) == 0o700)
        #expect(try Self.permissions(atPath: folder.appendingPathComponent(name).path) == 0o600)
    }

    /// Reads the permission bits of a file or a folder.
    ///
    /// - Parameter path: The path.
    /// - Returns: The bits.
    /// - Throws: The error of the read, or a failed requirement.
    private static func permissions(atPath path: String) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        return try #require(attributes[.posixPermissions] as? Int)
    }

    /// A run that cannot start leaves no file.
    @Test func aRunThatCannotStartLeavesNoFile() async throws {
        let folder = ProcessOutputFolder()
        let missing = URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString)")

        await #expect(throws: ProcessRunner.Failure.self) {
            try await CapturedProcess.run(
                executable: missing, arguments: [], workingDirectory: FileManager.default.temporaryDirectory,
                timeout: nil, folder: folder, label: "missing")
        }

        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path).isEmpty)
    }

    /// A cancel of a call with no timeout kills the script, and the call
    /// throws the cancel. It does not give a failed result.
    ///
    /// The case has no time limit. Each wait ends on an event: the pid in
    /// the pipe, the throw of the call, and the exit of the script. The
    /// script opens a second pipe that has no writer, thus the script has
    /// no natural end, and only the kill ends it. A cancel that does not
    /// kill the script thus never ends the case, and cannot look correct.
    @Test func aCancelOfARunWithNoTimeoutKillsTheScriptAndThrows() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ResourceTestSupport.writeMinimalSkillFile(id: "sleeper", in: root, allowedTools: "Script")
        let pidPipe = root.appendingPathComponent("pid-pipe")
        #expect(mkfifo(pidPipe.path, S_IRUSR | S_IWUSR) == 0)
        let holdPipe = root.appendingPathComponent("hold-pipe")
        #expect(mkfifo(holdPipe.path, S_IRUSR | S_IWUSR) == 0)
        try ResourceTestSupport.writeExecutableShebangScript(
            named: "sleeper.sh", inSkillID: "sleeper", under: root,
            contents: "#!/bin/sh\necho $$ > \"$1\"\nexec cat \"$2\"\n")

        let context = try Self.makeContext(roots: [root])

        let call = Task {
            try await RunScript(id: "sleeper", path: "scripts/sleeper.sh", arguments: [pidPipe.path, holdPipe.path])
                .execute(in: context)
        }
        // The read of the pipe returns when the script wrote its pid.
        let pidBytes = try await Task.detached {
            try FileHandle(forReadingFrom: pidPipe).readToEnd() ?? Data()
        }.value
        let pidText = String(decoding: pidBytes, as: UTF8.self)
        let pid = try #require(pid_t(pidText.trimmingCharacters(in: .whitespacesAndNewlines)))
        call.cancel()

        await #expect(throws: CancellationError.self) { try await call.value }
        #expect(try FileManager.default.contentsOfDirectory(atPath: context.outputFolder.url.path).isEmpty)
        try await ProcessExitSignal.wait(for: pid)
    }

    // MARK: - RunScript: the failed-to-start branch

    /// `RunScript` examines the executable bit and the shebang line before
    /// it starts the script. Thus a script that passes both of these checks
    /// and still does not start is the only condition that reaches the
    /// failed-to-start branch of `RunScript`. A shebang that names an
    /// interpreter that does not exist makes the kernel refuse the start.
    /// Thus `RunScript`, which uses the `ProcessRunner` of
    /// `FoundationModelsExtras`, gives back a failed result.
    ///
    /// The case has no time limit and no timeout: the failed start is the
    /// event that ends the call.
    @Test func runScriptReportsAFailedResultWhenTheInterpreterDoesNotExist() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ResourceTestSupport.writeMinimalSkillFile(id: "no-interpreter", in: root, allowedTools: "Script")
        try ResourceTestSupport.writeExecutableShebangScript(
            named: "no-interpreter.sh", inSkillID: "no-interpreter", under: root,
            contents: "#!/nonexistent/interpreter\necho hi\n")

        let output = try await RunScript(id: "no-interpreter", path: "scripts/no-interpreter.sh")
            .execute(in: Self.makeContext(roots: [root]))

        let result = try #require(
            ResourceTestSupport.successResult(of: output), "expected a success outcome, got \(output)")
        #expect(result.status == "failed")
        #expect(result.exitCode == nil)
        #expect(result.durationMs == 0)
        #expect(result.lines == 0)
        #expect(result.output.isEmpty)
    }

    // MARK: - Golden result

    @Test func goldenRunScriptResultAgainstTheReleaseNotesFixture() async throws {
        let output = try await RunScript(id: "release-notes", path: "scripts/build.sh").execute(in: Self.makeContext())

        guard case .success(let result) = output else {
            Issue.record("expected a success outcome, got \(output)")
            return
        }
        #expect(result.id == "release-notes")
        #expect(result.path == "scripts/build.sh")
        #expect(result.status == "completed")
        #expect(result.exitCode == 0)
        #expect(result.lines == 1)
        #expect(result.output == ["1: building release notes"])
        // No upper bound here: a wall-clock ceiling is a hard-coded time
        // budget, and the load of the host must never decide a pass or a
        // fail. This proves only the shape of the result: `durationMs` is
        // a real, non-negative measurement. The specific truncation bug
        // that would silently drop the sub-second remainder is pinned in
        // `durationMsReportsTheSubSecondRemainderNotJustWholeSeconds`
        // below, with an assertion that does not depend on wall-clock
        // speed either.
        #expect(result.durationMs >= 0)
    }

    // MARK: - durationMs sub-second precision

    /// `RunScript` previously converted its duration via
    /// `Int(elapsed.components.seconds * 1000)` alone, silently discarding
    /// the `.attoseconds` remainder -- a genuinely ~300ms run would report
    /// `durationMs == 0`. A `sleep 0.3` fixture pins the fix. No wall-clock
    /// window is asserted -- the load of the host must never decide a pass
    /// or a fail. Instead this proves the remainder itself survived: the
    /// truncating conversion always lands on a whole multiple of 1000 (in
    /// fact exactly 0 for a sub-second sleep), while a duration that keeps
    /// its sub-second term essentially never does, on any host speed.
    @Test func durationMsReportsTheSubSecondRemainderNotJustWholeSeconds() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try ResourceTestSupport.writeMinimalSkillFile(id: "sub-second-sleeper", in: root, allowedTools: "Script")
        try ResourceTestSupport.writeExecutableShebangScript(
            named: "sleep-a-bit.sh", inSkillID: "sub-second-sleeper", under: root,
            contents: "#!/bin/sh\nsleep 0.3\necho done\n")

        let output = try await RunScript(id: "sub-second-sleeper", path: "scripts/sleep-a-bit.sh").execute(
            in: Self.makeContext(roots: [root]))

        guard case .success(let result) = output else {
            Issue.record("expected a success outcome, got \(output)")
            return
        }
        #expect(result.status == "completed")
        // A whole-seconds-only conversion of a sub-second sleep always
        // reports an exact multiple of 1000 (0, here). A duration that
        // keeps its sub-second remainder does not, regardless of how fast
        // or slow the host actually ran the sleep.
        #expect(result.durationMs % 1000 != 0)
    }

    // MARK: - generatedContent / init(_:) round trips

    @Test func roundTripsThroughGeneratedContentWithArgumentsAndTimeoutPresent() throws {
        let original = RunScript(
            id: "release-notes", path: "scripts/build.sh", arguments: ["--verbose", "v2"],
            timeout: Self.sampleTimeoutSeconds)

        let decoded = try RunScript(original.generatedContent)

        #expect(decoded.id == original.id)
        #expect(decoded.path == original.path)
        #expect(decoded.arguments == original.arguments)
        #expect(decoded.timeout == original.timeout)
    }

    @Test func roundTripsThroughGeneratedContentWithNoArgumentsOrTimeout() throws {
        let original = RunScript(id: "release-notes", path: "scripts/build.sh")

        let content = original.generatedContent
        let decoded = try RunScript(content)

        #expect(decoded.id == original.id)
        #expect(decoded.path == original.path)
        #expect(decoded.arguments == nil)
        #expect(decoded.timeout == nil)
        #expect(!content.jsonString.contains("\"arguments\""))
        #expect(!content.jsonString.contains("\"timeout\""))
    }
}
