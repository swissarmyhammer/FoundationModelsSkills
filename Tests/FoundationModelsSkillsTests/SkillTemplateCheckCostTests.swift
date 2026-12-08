import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// The cost of the check of the templates of a load (3dd464c): the lexer of
/// Stencil runs only for a text with a tag, and one read of the contents and
/// the diagnostics, as the fingerprint of a rebuild reads them, checks each
/// body one time.
struct SkillTemplateCheckCostTests {
    /// The ids of the skills whose body has no tag.
    private static let plainIDs = ["plain-a", "plain-b", "plain-c"]

    /// The ids of the skills whose body has a tag.
    private static let taggedIDs = ["tagged-a", "tagged-b"]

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

    /// A body with no tag is never lexed, and each body with a tag is lexed
    /// one time for one read of the contents and the diagnostics.
    @Test func oneReadLexesEachBodyWithATagOneTime() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = fixture.registry.syntaxLexCount

        let view = fixture.registry.catalogView()

        #expect(view.contents.count == Self.plainIDs.count + Self.taggedIDs.count)
        #expect(fixture.registry.syntaxLexCount - before == Self.taggedIDs.count)
    }

    /// The build of a registry checks no template: the fingerprint of the
    /// first catalog waits for the first rebuild, and a registry that never
    /// rebuilds never reads it. The first rebuild then checks each body with
    /// a tag two times (the catalog before and the catalog after), and each
    /// later rebuild with no change one time.
    @Test func eachRebuildLexesEachBodyWithATagOneTime() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let afterBuild = fixture.registry.syntaxLexCount

        fixture.registry.reload()
        let afterFirst = fixture.registry.syntaxLexCount
        fixture.registry.reload()
        let afterSecond = fixture.registry.syntaxLexCount

        #expect(afterBuild == 0)
        #expect(afterFirst - afterBuild == 2 * Self.taggedIDs.count)
        #expect(afterSecond - afterFirst == Self.taggedIDs.count)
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

    /// A body with a wrong tag still gives its finding after the precheck.
    @Test func aWrongTagStillGivesItsFinding() throws {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { LayerFixtureSupport.removeDirectories([root]) }
        try ReloadTestSupport.writeSkillFile(id: "broken", in: root, body: "Hello {% if %}.")
        let registry = SkillsRegistry(roots: [root], mode: .open)

        let findings = registry.catalogView().diagnostics

        #expect(findings.contains { $0.code == SkillDiagnostic.Code.failedRender.rawValue })
    }
}
