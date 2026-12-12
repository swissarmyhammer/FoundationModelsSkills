import Foundation
import FoundationModelsExtras
import FoundationModelsSkills
import Testing

/// The full-real-pipeline matrix of the correct templating contract: a value that a pass
/// substitutes -- an argument of pass 1, the output of a shell command of pass 2 -- is data of
/// the template, and no later pass reads it again as template text or as a command.
///
/// Every test drives the three REAL passes, never an `IdentityRenderPass`.
struct RenderPipelineNoRescanTests {
    /// Text that Stencil, or a shell, would read as syntax if it read a value again: each one
    /// must come out of a render byte for byte.
    private static let syntaxLikeValues = ["{{ x }}", "{% if", "${#a[@]}", "${{ matrix.os }}"]

    /// A fresh, empty temporary directory: the skill directory of one test, the working
    /// directory of its shell commands.
    private func makeSkillDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("RenderPipelineNoRescanTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Builds a render request over `skillDirectory`.
    private func request(
        text: String, arguments: [String] = [], argumentNames: [String] = [], skillDirectory: URL
    ) -> RenderRequest {
        RenderRequest(
            text: text, arguments: arguments, argumentNames: argumentNames, skillDirectory: skillDirectory,
            winningLayer: DotfolderStack.Layer(source: .project, root: skillDirectory),
            policy: RenderPolicy())
    }

    /// The fully wired pipeline of every test below.
    private func realPipeline(environment: [String: String] = [:]) -> RenderPipeline {
        RenderPipeline(
            argumentSubstitution: ArgumentSubstitution(), shellInjection: ShellInjection(mode: .open),
            stencil: StencilPass(environment: environment))
    }

    // MARK: - Syntax-like values come out byte for byte

    @Test(arguments: syntaxLikeValues)
    func anArgumentValueComesOutByteForByte(value: String) async throws {
        let skillDirectory = try makeSkillDirectory()

        let result = try await realPipeline().renderBody(
            request(text: "Value: $ARGUMENTS", arguments: [value], skillDirectory: skillDirectory))

        #expect(result == "Value: \(value)")
    }

    @Test(arguments: syntaxLikeValues)
    func theOutputOfAShellCommandComesOutByteForByte(value: String) async throws {
        let skillDirectory = try makeSkillDirectory()

        let result = try await realPipeline().renderBody(
            request(text: "Output: !`printf '%s' '\(value)'`", skillDirectory: skillDirectory))

        #expect(result == "Output: \(value)")
    }

    @Test func aBlockWithTagsAroundAValueRendersTheTagsAndKeepsTheValue() async throws {
        let skillDirectory = try makeSkillDirectory()
        let body = "{% if true %}$ARGUMENTS{% endif %} !`echo '{% if'`"

        let result = try await realPipeline().renderBody(
            request(text: body, arguments: ["{{ x }}"], skillDirectory: skillDirectory))

        #expect(result == "{{ x }} {% if")
    }

    // MARK: - A value is never read as a command

    @Test func anArgumentHoldingAShellCommandComesOutAsTextAndTheCommandDoesNotRun() async throws {
        let skillDirectory = try makeSkillDirectory()
        let marker = skillDirectory.appendingPathComponent("pwned.txt")
        let argument = "!`touch pwned.txt`"

        let result = try await realPipeline().renderBody(
            request(text: "Argument: $ARGUMENTS", arguments: [argument], skillDirectory: skillDirectory))

        #expect(result == "Argument: \(argument)")
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    @Test func anArgumentHoldingAFencedShellBlockComesOutAsTextAndTheBlockDoesNotRun() async throws {
        let skillDirectory = try makeSkillDirectory()
        let marker = skillDirectory.appendingPathComponent("fenced-pwned.txt")
        let argument = "```!\ntouch fenced-pwned.txt\n```"

        let result = try await realPipeline().renderBody(
            request(text: "$ARGUMENTS", arguments: [argument], skillDirectory: skillDirectory))

        #expect(result == argument)
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    @Test func theOutputOfAShellCommandIsNotScannedForAnotherCommand() async throws {
        let skillDirectory = try makeSkillDirectory()
        let marker = skillDirectory.appendingPathComponent("second-order.txt")
        let output = "!`touch second-order.txt`"
        try output.write(
            to: skillDirectory.appendingPathComponent("output.txt"), atomically: true, encoding: .utf8)

        let result = try await realPipeline().renderBody(
            request(text: "Output: !`cat output.txt`", skillDirectory: skillDirectory))

        #expect(result == "Output: \(output)")
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    // MARK: - Pass 1 scans the text of the skill once

    @Test func aTokenInsideAnArgumentIsNotSubstitutedAgain() async throws {
        let skillDirectory = try makeSkillDirectory()

        let result = try await realPipeline().renderBody(
            request(text: "Value: $ARGUMENTS", arguments: ["$1"], skillDirectory: skillDirectory))

        #expect(result == "Value: $1")
    }

    // MARK: - The text of the skill still renders as a template

    @Test func theTemplateOfTheSkillRendersAroundTheValues() async throws {
        let skillDirectory = try makeSkillDirectory()

        let result = try await realPipeline().renderBody(
            request(
                text: "Hello {{ name }}: $ARGUMENTS", arguments: ["Ada"], argumentNames: ["name"],
                skillDirectory: skillDirectory))

        #expect(result == "Hello Ada: Ada")
    }

    @Test func theAutoAppendedArgumentsBlockKeepsTheValueAsItIs() async throws {
        let skillDirectory = try makeSkillDirectory()

        let result = try await realPipeline().renderBody(
            request(text: "Body", arguments: ["{% if"], skillDirectory: skillDirectory))

        #expect(result == "Body\n\nARGUMENTS: {% if")
    }

    @Test func aSkillThatWritesTheSpellingOfAReferenceRendersAsItWroteIt() async throws {
        let skillDirectory = try makeSkillDirectory()
        let environment = ["__substituted_0": "from the template"]

        let result = try await realPipeline(environment: environment).renderBody(
            request(text: "{{ __substituted_0 }}|$ARGUMENTS", arguments: ["value"], skillDirectory: skillDirectory))

        #expect(result == "from the template|value")
    }

    // MARK: - A declared argument name branches inside a tag

    private static let modeBranch = #"{% if mode == "fast" %}FAST{% else %}SLOW{% endif %}"#

    @Test(arguments: [("fast", "FAST"), ("careful", "SLOW")])
    func aDeclaredArgumentNameBranchesInsideATag(argument: String, expected: String) async throws {
        let skillDirectory = try makeSkillDirectory()

        let result = try await realPipeline().renderBody(
            request(
                text: "\(Self.modeBranch) $ARGUMENTS", arguments: [argument], argumentNames: ["mode"],
                skillDirectory: skillDirectory))

        #expect(result == "\(expected) \(argument)")
    }

    @Test func aDeclaredArgumentHoldingSyntaxComesOutAsTextBesideATagThatBranchesOnIt() async throws {
        let skillDirectory = try makeSkillDirectory()

        let result = try await realPipeline().renderBody(
            request(
                text: "{{ mode }}|$0|\(Self.modeBranch)\n$ARGUMENTS", arguments: [#""{{ x }}""#],
                argumentNames: ["mode"], skillDirectory: skillDirectory))

        #expect(result == "{{ x }}|{{ x }}|SLOW\n\"{{ x }}\"")
    }

    // MARK: - A command of the skill still receives the value that its text names

    @Test func aTokenInTheCommandOfTheSkillReachesTheShell() async throws {
        let skillDirectory = try makeSkillDirectory()

        let result = try await realPipeline().renderBody(
            request(
                text: "Said: !`printf '%s' $ARGUMENTS` $ARGUMENTS", arguments: ["hello"],
                skillDirectory: skillDirectory))

        #expect(result == "Said: hello hello")
    }

    // MARK: - A metadata render keeps the values too, and runs no process

    @Test func aMetadataRenderKeepsAnArgumentValueAndRunsNoCommand() throws {
        let skillDirectory = try makeSkillDirectory()
        let marker = skillDirectory.appendingPathComponent("metadata-pwned.txt")
        let argument = "!`touch metadata-pwned.txt` {{ x }}"

        let result = try realPipeline().renderMetadata(
            request(text: "Description: $ARGUMENTS", arguments: [argument], skillDirectory: skillDirectory))

        #expect(result == "Description: \(argument)")
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }
}
