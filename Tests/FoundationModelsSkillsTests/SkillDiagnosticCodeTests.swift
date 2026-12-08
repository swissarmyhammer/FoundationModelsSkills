import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import Testing

@testable import FoundationModelsSkills

/// The diagnostics of the catalog contract (D251): the code, the severity and
/// the path of each finding, in the registry, in the `skills` GraphQL
/// endpoint, and in `list diagnostics` of the `skills` tool.
struct SkillDiagnosticCodeTests {
    // MARK: - Constants

    /// The skill that each test writes.
    private static let skillID = "demo"

    /// The path of the `SKILL.md` of ``skillID``, relative to a layer root.
    private static let skillFilePath = "\(skillID)/\(SkillDiscovery.skillFileName)"

    /// A `SKILL.md` that gives no finding.
    private static let cleanText = text("description: Greets a person.")

    /// A `SKILL.md` that does not decode.
    private static let brokenText = "---\nname: [unterminated\n---\nBody.\n"

    /// A `SKILL.md` whose skill loads with one warning.
    private static let noDescriptionText = text("")

    /// A `SKILL.md` whose `enabled` value is not a bool.
    private static let invalidEnabledText = text("description: Greets a person.\nenabled: perhaps")

    /// A template that does not render: the render of an untrusted layer
    /// refuses the filter.
    private static let brokenTemplate = "Greets {{ working_directory | uppercase }}."

    /// The number of lines of a body that is over the limit of 500 lines.
    private static let longBodyLineCount = 600

    /// The number of characters of a value that is over each character
    /// limit.
    private static let longValueCount = 1_100

    /// The selection of each field of a `Diagnostic`.
    private static let diagnosticFields = "code severity id path message"

    /// Makes the text of a `SKILL.md` of ``skillID``.
    ///
    /// - Parameters:
    ///   - frontmatter: The frontmatter lines after `name`.
    ///   - body: The body.
    /// - Returns: The text.
    private static func text(_ frontmatter: String, body: String = "Say hello.") -> String {
        "---\nname: \(skillID)\n\(frontmatter)\n---\n\(body)\n"
    }

    // MARK: - The codes

    /// One `SKILL.md`, and the one finding that it gives.
    struct CodeCase: Sendable {
        /// The code of the finding.
        let code: SkillDiagnostic.Code

        /// The severity of the finding in the endpoint.
        let severity: CatalogDiagnostic.Severity

        /// The text of the `SKILL.md`.
        let text: String
    }

    /// Each code that the text of one `SKILL.md` gives. `FAILED_READ` and
    /// `HIDDEN_COPY` have their own tests.
    static let codeCases: [CodeCase] = [
        CodeCase(code: .decodeFailure, severity: .error, text: brokenText),
        CodeCase(code: .invalidEnabled, severity: .error, text: invalidEnabledText),
        CodeCase(
            code: .mismatchedName, severity: .warning,
            text: "---\nname: other\ndescription: Greets a person.\n---\nSay hello.\n"),
        CodeCase(code: .missingDescription, severity: .warning, text: noDescriptionText),
        CodeCase(
            code: .longDescription, severity: .warning,
            text: text("description: \(String(repeating: "d", count: longValueCount))")),
        CodeCase(
            code: .longCompatibility, severity: .warning,
            text: text(
                "description: Greets a person.\ncompatibility: \(String(repeating: "c", count: longValueCount))")),
        CodeCase(
            code: .emptyCompatibility, severity: .advisory,
            text: text("description: Greets a person.\ncompatibility: \"\"")),
        CodeCase(
            code: .retiredPartial, severity: .warning, text: text("description: Greets a person.\npartial: true")),
        CodeCase(
            code: .unknownKey, severity: .advisory, text: text("description: Greets a person.\nfrobnicate: yes")),
        CodeCase(
            code: .decodeNote, severity: .advisory,
            text: text("description: Greets a person.\nmetadata:\n  preload: \"true\"")),
        CodeCase(code: .invalidTags, severity: .advisory, text: text("description: Greets a person.\ntags: git")),
        CodeCase(code: .failedRender, severity: .warning, text: text("description: \(brokenTemplate)")),
        CodeCase(
            code: .longBody, severity: .advisory,
            text: text(
                "description: Greets a person.",
                body: Array(repeating: "Line.", count: longBodyLineCount).joined(separator: "\n"))),
        CodeCase(
            code: .mismatchedArguments, severity: .advisory,
            text: text(
                "description: Greets a person.\narguments: message channel urgency\n"
                    + "argument-hint: \"<message> [channel]\"")),
    ]

    /// Each finding has its code, its severity, its id and its path.
    @Test(arguments: codeCases)
    func eachFindingHasItsCode(codeCase: CodeCase) throws {
        let fixture = try Fixture(texts: [codeCase.text])
        defer { fixture.remove() }

        let findings = fixture.registry.diagnostics.map(\.catalogDiagnostic)

        #expect(findings.map(\.code) == [codeCase.code.rawValue])
        #expect(findings.first?.severity == codeCase.severity)
        #expect(findings.first?.id == ToolkitID(Self.skillID))
        #expect(findings.first?.path == fixture.skillFile(inLayer: 0).path)
    }

    /// A `SKILL.md` that is not UTF-8 text gives `FAILED_READ`.
    @Test func aFileThatIsNotTextGivesFailedRead() throws {
        let fixture = try Fixture(texts: [Self.cleanText])
        defer { fixture.remove() }
        try LayerFixtureSupport.writeBytesFile(at: Self.skillFilePath, in: fixture.directories[0])
        fixture.registry.reload()

        let finding = try #require(fixture.registry.diagnostics.first)

        #expect(finding.code == .failedRead)
        #expect(finding.catalogDiagnostic.severity == .error)
    }

    /// Two layers with the same id give `HIDDEN_COPY`, with the path of the
    /// copy that wins.
    @Test func aCopyInALowerLayerGivesHiddenCopy() throws {
        let fixture = try Fixture(texts: [Self.cleanText, Self.cleanText])
        defer { fixture.remove() }

        let diagnostics = fixture.registry.diagnostics

        #expect(diagnostics.map(\.code) == [.hiddenCopy])
        #expect(diagnostics.map(\.catalogDiagnostic.severity) == [.advisory])
        #expect(diagnostics.map(\.path) == [fixture.skillFile(inLayer: 1).path])
    }

    // MARK: - A text that does not render

    /// Each text that does not render gives one finding, which names the text,
    /// the cause, and what a reader gets.
    @Test(arguments: [
        ("description", text("description: \(brokenTemplate)")),
        ("metadata.note", text("description: Greets.\nmetadata:\n  note: \(brokenTemplate)")),
        ("metadata.deep.notes", text("description: Greets.\nmetadata:\n  deep:\n    notes: [Fine, \"\(brokenTemplate)\"]")),
    ])
    func aTextThatDoesNotRenderGivesAFinding(field: String, text: String) async throws {
        let fixture = try Fixture(texts: [text])
        defer { fixture.remove() }

        let findings = fixture.registry.diagnostics
        let contents = fixture.registry.skillContents()

        #expect(findings.map(\.code) == [.failedRender])
        let message = try #require(findings.first?.message)
        #expect(message.hasPrefix("The \(field) template can’t be rendered, so its raw text is used. "))
        #expect(message.contains("uppercase"), "the message must have the cause: \(message)")
        #expect(contents[Self.skillID]?.diagnostics.map(\.code) == ["FAILED_RENDER"])
        #expect(try await fixture.call(op: "list diagnostics").contains("WARNING FAILED_RENDER `\(Self.skillID)`"))
    }

    /// A body that does not render makes a call of the skill fail, thus the
    /// finding is an error. A preloaded body has its raw text in the
    /// instructions of the session, thus its finding is a warning.
    @Test(arguments: [brokenTemplate, "{% if a %} Not closed."], [false, true])
    func aBodyThatDoesNotRenderGivesAFinding(body: String, isPreloaded: Bool) async throws {
        let fixture = try Fixture(texts: [Self.text("description: Greets.\npreload: \(isPreloaded)", body: body)])
        defer { fixture.remove() }

        let finding = try #require(fixture.registry.diagnostics.first)

        #expect(fixture.registry.diagnostics.count == 1 && finding.code == .failedRender)
        #expect(finding.catalogDiagnostic.severity == (isPreloaded ? .warning : .error))
        let start = isPreloaded
            ? "The body template can’t be rendered. Its raw text is preloaded, and the skill won’t work when it’s used. "
            : "The body template can’t be rendered, so the skill won’t work when it’s used. "
        #expect(finding.message.hasPrefix(start))
        await #expect(throws: (any Error).self) { try await fixture.registry.call(id: Self.skillID) }
        #expect(await fixture.registry.preloadedBodies().contains(body) == isPreloaded)
    }

    /// The load of a body that is not preloaded checks only the syntax, thus it
    /// opens no partial.
    @Test func theCheckOfABodyThatIsNotPreloadedOpensNoPartial() throws {
        let fixture = try Fixture(texts: [Self.text("description: Greets.", body: #"{% include "nofile.md" %}"#)])
        defer { fixture.remove() }

        #expect(fixture.registry.diagnostics.isEmpty)
    }

    /// The check of a body starts no command, and does not read the text of a
    /// command as a template.
    @Test(arguments: [
        "Now: !`touch ran; echo '{{ a | uppercase }}'`", "```!\ntouch ran; echo '{{ a | uppercase }}'\n```",
    ], [false, true])
    func theCheckOfABodyReadsNoCommand(body: String, isPreloaded: Bool) throws {
        let fixture = try Fixture(texts: [Self.text("description: Greets.\npreload: \(isPreloaded)", body: body)])
        defer { fixture.remove() }

        #expect(fixture.registry.diagnostics.isEmpty)
        let marker = fixture.skillFile(inLayer: 0).deletingLastPathComponent().appendingPathComponent("ran")
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    /// The tests of this suite give each code, thus a new code needs a case.
    @Test func eachCodeHasATest() {
        let tested = Self.codeCases.map(\.code.rawValue)
            + [SkillDiagnostic.Code.failedRead.rawValue, SkillDiagnostic.Code.hiddenCopy.rawValue]
            // `SkillTagWriteTests.aFactsEnabledValueOfAWritableSkillGivesAnAdvisory` gives this code: it needs
            // a facts file, which the fixture of this suite does not have.
            + [SkillDiagnostic.Code.ignoredFactsEnabled.rawValue]

        #expect(tested.sorted() == SkillDiagnostic.Code.allCases.map(\.rawValue).sorted())
    }

    /// The codes of the tags design are the code constants of Extras. A raw
    /// value of an enum must be a literal, thus this test keeps the two equal.
    @Test(arguments: [
        (SkillDiagnostic.Code.invalidTags, CatalogTags.Code.invalidTags),
        (SkillDiagnostic.Code.ignoredFactsEnabled, CatalogTags.Code.ignoredFactsEnabled),
    ])
    func theTagCodesAreTheCodesOfExtras(code: SkillDiagnostic.Code, constant: String) {
        #expect(code.rawValue == constant)
    }

    /// The initializer with no code gives `DECODE_NOTE`.
    @Test func theInitializerWithNoCodeGivesDecodeNote() {
        let diagnostic = SkillDiagnostic(
            severity: .warning, skillID: Self.skillID,
            provenance: SkillDiagnostic.Provenance(rootIndex: 0, root: URL(fileURLWithPath: "/skills")),
            message: "A finding of a host.")

        #expect(diagnostic.code == .decodeNote)
    }

    // MARK: - The endpoint

    /// The root query and its alias give a finding of a skill that does not
    /// load, and the skill has no `Skill` object.
    @Test(arguments: ["diagnostics", "listDiagnostics"])
    func theRootQueryGivesTheFindingOfASkillThatDoesNotLoad(field: String) async throws {
        let fixture = try Fixture(texts: [Self.brokenText])
        defer { fixture.remove() }

        let data = try await fixture.data(of: "{ found: \(field) { items { \(Self.diagnosticFields) } } skills { items { id } } }")
        let findings = try #require((data["found"] as? [String: Any])?["items"] as? [[String: Any]])

        #expect(findings.count == 1)
        #expect(findings.first?["code"] as? String == "DECODE_FAILURE")
        #expect(findings.first?["severity"] as? String == "ERROR")
        #expect(findings.first?["id"] as? String == Self.skillID)
        #expect(findings.first?["path"] as? String == fixture.skillFile(inLayer: 0).path)
        #expect(((data["skills"] as? [String: Any])?["items"] as? [Any])?.isEmpty == true)
    }

    /// `Skill.diagnostics` gives the findings of the skill. A skill that an
    /// `enabled` value turns off has its one finding too.
    @Test(arguments: [
        (cleanText, []), (noDescriptionText, ["MISSING_DESCRIPTION"]), (invalidEnabledText, ["INVALID_ENABLED"]),
    ] as [(String, [String])])
    func aSkillGivesItsFindings(text: String, codes: [String]) async throws {
        let fixture = try Fixture(texts: [text])
        defer { fixture.remove() }

        let data = try await fixture.data(of: "{ skill(id: \"\(Self.skillID)\") { diagnostics { code } } }")
        let skill = try #require(data["skill"] as? [String: Any])
        let findings = try #require(skill["diagnostics"] as? [[String: Any]])

        #expect(findings.compactMap { $0["code"] as? String } == codes)
    }

    /// A new copy in a lower layer changes only the diagnostics of the skill,
    /// and that is a change of the skill.
    @Test func aChangeOfOnlyTheDiagnosticsChangesTheSkill() throws {
        let fixture = try Fixture(texts: [nil, Self.cleanText])
        defer { fixture.remove() }
        let before = fixture.registry.skillContents()

        try LayerFixtureSupport.writeTextFile(Self.cleanText, at: Self.skillFilePath, in: fixture.directories[0])
        fixture.registry.reload()
        let after = fixture.registry.skillContents()

        #expect(SkillChangeFeed.changes(from: before, to: after) == ChangedIDs(changed: [Self.skillID]))
    }

    // MARK: - The tool

    /// `list diagnostics` gives one line for each finding, for each spelling
    /// of the op.
    @Test(arguments: ["list diagnostics", "all diagnostics", "list diagnostic", "list_diagnostics"])
    func listDiagnosticsGivesOneLineForEachFinding(op: String) async throws {
        let fixture = try Fixture(texts: [Self.brokenText])
        defer { fixture.remove() }

        let answer = try await fixture.call(op: op)

        #expect(
            answer.hasPrefix("- ERROR DECODE_FAILURE `\(Self.skillID)` (`\(fixture.skillFile(inLayer: 0).path)`): "))
        #expect(answer.split(whereSeparator: \.isNewline).count == 1)
    }

    /// `list diagnostics` with no finding gives one sentence.
    @Test func listDiagnosticsWithNoFindingGivesOneSentence() async throws {
        let fixture = try Fixture(texts: [Self.cleanText])
        defer { fixture.remove() }

        #expect(try await fixture.call(op: "list diagnostics") == "The load of the skills found no problem.")
    }

    /// `list` with the noun of a skill still lists the skills.
    @Test(arguments: ["list skill", "list skills", "all skills"])
    func listSkillStillListsTheSkills(op: String) async throws {
        let fixture = try Fixture(texts: [Self.cleanText])
        defer { fixture.remove() }

        #expect(try await fixture.call(op: op).contains("Greets a person."))
    }

    // MARK: - Fixture

    /// One temporary layer for each text, and a registry over the layers that
    /// does not watch them.
    private struct Fixture {
        /// The layer roots, lowest precedence first.
        let directories: [URL]

        /// The registry over the layers.
        let registry: SkillsRegistry

        /// Writes the `SKILL.md` of each layer, and builds the registry.
        ///
        /// - Parameter texts: The text of the `SKILL.md` of each layer, lowest
        ///   precedence first, or `nil` for an empty layer.
        /// - Throws: Whatever a file write throws.
        init(texts: [String?]) throws {
            directories = try LayerFixtureSupport.makeLayerDirectories(count: texts.count)
            for (text, directory) in zip(texts, directories) {
                guard let text else { continue }
                try LayerFixtureSupport.writeTextFile(
                    text, at: SkillDiagnosticCodeTests.skillFilePath, in: directory)
            }
            registry = SkillsRegistry(roots: directories, mode: .open)
        }

        /// The `SKILL.md` of one layer.
        ///
        /// - Parameter index: The index of the layer.
        /// - Returns: The file.
        func skillFile(inLayer index: Int) -> URL {
            directories[index].appendingPathComponent(SkillDiagnosticCodeTests.skillFilePath)
        }

        /// Runs one document on the endpoint, and checks that it has no error.
        ///
        /// - Parameter query: The document.
        /// - Returns: The `data` object.
        /// - Throws: An error of the endpoint, or a failure of `#require`.
        func data(of query: String) async throws -> [String: Any] {
            let reply = try await GraphQLTestSupport.reply(to: query, of: SkillsGraph(registry: registry), viewer: nil)
            #expect(reply.codes.isEmpty)
            return try #require(reply.data)
        }

        /// Calls one operation of the tool with no parameter.
        ///
        /// - Parameter op: The op string.
        /// - Returns: The answer.
        /// - Throws: An error of the tool.
        func call(op: String) async throws -> String {
            let tool = try await SkillsTool.make(registry: registry, sandboxProbe: .fixed(false))
            return try await tool.call(arguments: GeneratedContent(properties: ["op": op]))
        }

        /// Deletes the layer roots.
        func remove() {
            LayerFixtureSupport.removeDirectories(directories)
        }
    }
}
