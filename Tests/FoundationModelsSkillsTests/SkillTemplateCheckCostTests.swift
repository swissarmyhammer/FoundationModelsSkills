import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The cost of the check of the templates (3dd464c): the lexer of Stencil
/// runs only for a text with a tag, and only when a caller asks for the
/// diagnostics. A rebuild, its fingerprint, a list of the contents and the
/// change feed check no template.
struct SkillTemplateCheckCostTests {
    /// The ids of the skills whose body has no tag.
    private static let plainIDs = ["plain-a", "plain-b", "plain-c"]

    /// The ids of the skills whose body has a tag.
    private static let taggedIDs = ["tagged-a", "tagged-b"]

    /// The id of the skill with a wrong tag.
    private static let brokenID = "broken"

    /// A registry over three plain bodies and two bodies with a tag.
    private struct Fixture {
        let root: URL
        let registry: SkillsRegistry

        init() throws {
            root = try HotReloadTestSupport.makeTempDirectory()
            for id in SkillTemplateCheckCostTests.plainIDs {
                try ReloadTestSupport.writeSkillFile(id: id, in: root, body: "Do the work. A brace { is text.")
            }
            for id in SkillTemplateCheckCostTests.taggedIDs {
                try ReloadTestSupport.writeSkillFile(id: id, in: root, body: "Hello {{ hostname }}.")
            }
            registry = SkillsRegistry(roots: [root], mode: .open)
        }

        func remove() {
            LayerFixtureSupport.removeDirectories([root])
        }
    }

    /// A read of the contents checks no template; a read of the diagnostics
    /// lexes each body with a tag one time.
    @Test func onlyAReadOfTheDiagnosticsChecksTheTemplates() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = fixture.registry.syntaxLexCount

        let contents = fixture.registry.skillContents()
        let afterContents = fixture.registry.syntaxLexCount
        _ = fixture.registry.catalogDiagnostics

        #expect(contents.count == Self.plainIDs.count + Self.taggedIDs.count)
        #expect(afterContents == before)
        #expect(fixture.registry.syntaxLexCount - afterContents == Self.taggedIDs.count)
    }

    /// The build of a registry and each rebuild, with its fingerprint, check
    /// no template.
    @Test func aRebuildAndItsFingerprintCheckNoTemplate() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        fixture.registry.reload()
        try ReloadTestSupport.writeSkillFile(id: "tagged-c", in: fixture.root, body: "Bye {{ hostname }}.")
        fixture.registry.reload()

        #expect(fixture.registry.syntaxLexCount == 0)
        #expect(fixture.registry.reloadPublicationCount == 1)
    }

    /// The precheck: only the source text of an `.original` span counts, and
    /// each of the three tag starts counts.
    @Test(arguments: [
        (QuarantinedText(original: "Plain text, { and } and %."), false),
        (QuarantinedText(original: "A {{ value }}."), true),
        (QuarantinedText(original: "A {% if x %}y{% endif %}."), true),
        (QuarantinedText(original: "A {# note #}."), true),
        (QuarantinedText(spans: [.original("Out: "), .quarantined("{{ not a tag }}")]), false),
    ])
    func theTagPrecheck(text: QuarantinedText, holdsTag: Bool) {
        #expect(StencilPass.holdsTagStart(text) == holdsTag)
    }

    /// A body with a wrong tag still gives FAILED_RENDER: in `list
    /// diagnostics` (`catalogDiagnostics`), in the content of the skill, and
    /// in `Skill.diagnostics` of the endpoint.
    @Test func aWrongTagStillGivesItsFindingWhenAsked() async throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { LayerFixtureSupport.removeDirectories([root]) }
        try ReloadTestSupport.writeSkillFile(id: Self.brokenID, in: root, body: "Hello {% if %}.")
        let registry = SkillsRegistry(roots: [root], mode: .open)
        let failedRender = SkillDiagnostic.Code.failedRender.rawValue

        let listed = registry.catalogDiagnostics
        let content = try #require(registry.skillContents()[Self.brokenID])
        let reply = try await GraphQLTestSupport.reply(
            to: "{ skill(id: \"\(Self.brokenID)\") { diagnostics { code } } }", of: try SkillsGraph(registry: registry),
            viewer: nil)
        let endpointCodes = ((reply.data?["skill"] as? [String: Any])?["diagnostics"] as? [[String: Any]])?
            .compactMap { $0["code"] as? String }

        #expect(listed.contains { $0.code == failedRender })
        #expect(content.diagnostics.contains { $0.code == failedRender })
        #expect(endpointCodes == [failedRender])
    }

    /// A partial is a source of a render: a change of only a `_partials/`
    /// file gives one `onReload`, with no check of a template.
    @Test func aChangeOfOnlyAPartialGivesOneReload() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let partials = fixture.root.appendingPathComponent("_partials", isDirectory: true)
        try FileManager.default.createDirectory(at: partials, withIntermediateDirectories: true)
        let header = partials.appendingPathComponent("header.md")
        try Data("One.".utf8).write(to: header)
        fixture.registry.reload()
        let before = fixture.registry.reloadPublicationCount

        try Data("Two.".utf8).write(to: header)
        fixture.registry.reload()

        #expect(fixture.registry.reloadPublicationCount - before == 1)
        #expect(fixture.registry.syntaxLexCount == 0)
    }
}
