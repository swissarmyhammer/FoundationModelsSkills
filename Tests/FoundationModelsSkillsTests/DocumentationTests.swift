import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// Holds every document of this package to the override rule that the code
/// realizes.
///
/// The unit of override is the file. For one path of a skill, the copy in the
/// highest layer directory that holds it wins, and a file that only a lower
/// directory holds stays visible. `SkillDiscovery` reads that combined view
/// over the layer directories, `DiscoveredSkill` carries each of them, and
/// `RunScript` runs a script in the layer directory that gave the winning
/// copy.
///
/// The suite reads each document from the disk, found from this file's
/// `#filePath`. Thus a document that states the rule that shipped before
/// fails a case here, and a document that states no rule at all fails one
/// too.
///
/// Each name of the public API comes from the type itself. Thus a rename
/// makes this suite fail until each document names the new field.
@Suite("Override rule docs")
struct DocumentationTests {
    // MARK: - The documents

    /// The host guide of the operations, relative to the package root.
    private static let operationsPath = "docs/operations.md"

    /// The README of the package, relative to the package root.
    private static let readmePath = "README.md"

    /// The host guide of the marketplaces, relative to the package root.
    private static let marketplaceGuidePath = "docs/marketplaces.md"

    /// The security posture, relative to the package root.
    private static let securityPath = "docs/security.md"

    /// The guide for a person who changes this package, relative to the
    /// package root.
    private static let developmentPath = "docs/development.md"

    /// The lower copy of the fixture skill that shows the override, relative
    /// to the package root.
    private static let defaultsBaseStylePath =
        "Examples/skill-library/defaults/base-style/SKILL.md"

    /// The higher copy of the same fixture skill, relative to the package
    /// root.
    private static let userBaseStylePath = "Examples/skill-library/user/base-style/SKILL.md"

    /// Every document that a reader takes the override rule from.
    private static let documents = [
        operationsPath, readmePath, marketplaceGuidePath, securityPath,
        developmentPath, defaultsBaseStylePath, userBaseStylePath,
    ]

    /// Every document that must state the override rule in its own words.
    ///
    /// `docs/development.md` tells how to change this package. It does not
    /// describe the stack to a reader.
    private static let ruleStatingDocuments = documents.filter { $0 != developmentPath }

    // MARK: - The rule that shipped before

    /// Each wording of the rule that shipped before: a higher layer hid every
    /// file of a lower layer of the same skill.
    ///
    /// The comparison ignores case, thus each wording also stops the same
    /// words with a capital letter.
    private static let earlierRuleWordings = [
        "full-replace",
        "full replace",
        "fully replace",
        "replaces the full",
        "replaces the whole",
        "replaces the defaults copy",
        "there is no merge",
        "field-by-field merge",
    ]

    /// The name of the `DiscoveredSkill` field that carried the copies that
    /// lost. The field is gone, thus no document may give it as a field of
    /// today.
    private static let removedShadowedCandidatesFieldName = "shadowedCandidates"

    /// A working-directory claim that is not exact any more. One skill has
    /// more than one layer directory.
    private static let earlierWorkingDirectoryClaim = "cwd = the skill directory"

    // MARK: - The rule of today

    /// The sentence that each document must state.
    private static let overrideRuleSentence = "The unit of override is the file"

    /// The working directory of a `run script` run, spelled as
    /// `RunScript.execute` spells it.
    private static let winningLayerWorkingDirectory =
        "the layer directory that gave the winning copy"

    /// The name of what `SkillDiscovery` reads over the layer directories.
    private static let combinedViewPhrase = "combined view"

    /// The file paths of the layer example that the host guide of the
    /// operations must give.
    ///
    /// The example shows one file from each of the three layers, thus a
    /// reader sees that a lower layer still gives the files that no higher
    /// layer holds.
    private static let layerExamplePaths = [
        "defaults/review/scripts/report.sh",
        "user/review/scripts/lint.sh",
        "project/review/references/house-style.md",
    ]

    /// The phrases of the host guide of the operations that say which
    /// absolute path `read resource` and `run script` accept, and that each
    /// other absolute path is refused, spelled as `SkillOverlay` applies the
    /// rule.
    private static let absolutePathPhrases = [
        "an absolute path in a layer directory of the skill",
        "each other absolute path finds no file",
    ]

    /// The phrase that says what `read resource` gives for a file that is not
    /// UTF-8 text. The host guide of the operations and the development notes
    /// each state it.
    private static let binaryResultPhrase = "a binary file gives its absolute path and its size"

    /// The name of the refusal that `read resource` gave for a binary file
    /// before. The operation gives the binary result now, thus no document
    /// names that refusal.
    private static let removedNonUTF8CorrectiveName = "non-UTF-8 corrective"

    // MARK: - The names the code gives

    /// A `DiscoveredSkill` that stands for nothing, read for the names of its
    /// fields.
    ///
    /// Discovery opens no file to make one, thus the URL carries no meaning
    /// here.
    private static let sampleSkill: DiscoveredSkill = {
        let placeholder = URL(fileURLWithPath: "/")
        return DiscoveredSkill(
            id: "", skillDirectory: placeholder, skillFileURL: placeholder, rootIndex: 0,
            root: placeholder)
    }()

    /// The name of the type that carries one layer directory of a skill,
    /// taken from the type itself.
    private static let contributingDirectoryTypeName =
        String(describing: DiscoveredSkill.ContributingDirectory.self)

    /// The name of the `DiscoveredSkill` field that carries the layer
    /// directories, taken from the value and not from a copy of the spelling.
    ///
    /// `nil` when no field of the type holds that list any more, which
    /// ``theDiscoveredSkillTypeCarriesItsLayerDirectories()`` reports.
    private static let contributingDirectoriesFieldName: String? =
        Mirror(reflecting: sampleSkill)
        .children
        .first { $0.value is [DiscoveredSkill.ContributingDirectory] }?
        .label

    /// Every claim that a document must make.
    private static let claims: [DocumentClaim] =
        ruleStatingDocuments.map { DocumentClaim(document: $0, text: overrideRuleSentence) }
        + layerExamplePaths.map { DocumentClaim(document: operationsPath, text: $0) }
        + absolutePathPhrases.map { DocumentClaim(document: operationsPath, text: $0) }
        + [
            DocumentClaim(document: operationsPath, text: winningLayerWorkingDirectory),
            DocumentClaim(document: operationsPath, text: combinedViewPhrase),
            DocumentClaim(document: operationsPath, text: binaryResultPhrase),
            DocumentClaim(document: developmentPath, text: binaryResultPhrase),
        ]
        + (contributingDirectoriesFieldName.map { field in
            [readmePath, operationsPath].map { DocumentClaim(document: $0, text: field) }
        } ?? [])

    /// One row for each document and each wording of the rule that shipped
    /// before.
    private static let earlierRuleRows: [DocumentClaim] = documents.flatMap { document in
        earlierRuleWordings.map { DocumentClaim(document: document, text: $0) }
    }

    // MARK: - The sandbox of the security document

    /// Each wording of the operating system sandbox that shipped before. The
    /// `ToolMode` of the host is the containment now, thus the security
    /// document names no other sandbox.
    ///
    /// The comparison ignores case, thus each wording also stops the same
    /// words with a capital letter.
    private static let removedSandboxWordings = [
        "sandbox-exec",
        "Seatbelt",
        "OS sandbox in v1",
    ]

    /// One row for each wording of the operating system sandbox that shipped
    /// before.
    private static let removedSandboxRows: [DocumentClaim] = removedSandboxWordings.map {
        DocumentClaim(document: securityPath, text: $0)
    }

    /// One row for each name that the security document must give: the name
    /// of the mode type, and the raw value of each mode. Each name comes from
    /// the type itself, thus a rename or a new mode makes this suite fail
    /// until the security document names it.
    private static let toolModeRows: [DocumentClaim] =
        ([String(describing: ToolMode.self)] + ToolMode.allCases.map(\.rawValue)).map {
            DocumentClaim(document: securityPath, text: $0)
        }

    // MARK: - The cases

    @Test(arguments: earlierRuleRows)
    func noDocumentStatesTheRuleThatShippedBefore(row: DocumentClaim) throws {
        try row.expectAbsent(
            because: """
                the unit of override is the file, thus a lower layer still gives each file \
                that no higher layer holds
                """)
    }

    @Test(arguments: documents)
    func noDocumentGivesTheRemovedFieldAsAFieldOfToday(document: String) throws {
        try DocumentClaim(document: document, text: Self.removedShadowedCandidatesFieldName)
            .expectAbsent(because: "DiscoveredSkill has no such field any more")
    }

    @Test(arguments: documents)
    func noDocumentGivesTheEarlierWorkingDirectoryOfAScriptRun(document: String) throws {
        try DocumentClaim(document: document, text: Self.earlierWorkingDirectoryClaim)
            .expectAbsent(
                because: """
                    one skill has more than one layer directory, thus a script runs in \
                    \(Self.winningLayerWorkingDirectory)
                    """)
    }

    @Test(arguments: documents)
    func noDocumentGivesTheRemovedNonUTF8Corrective(document: String) throws {
        try DocumentClaim(document: document, text: Self.removedNonUTF8CorrectiveName)
            .expectAbsent(because: "read resource gives the binary result for a file that is not UTF-8 text")
    }

    @Test(arguments: claims)
    func theDocumentationMakesEveryClaim(claim: DocumentClaim) throws {
        try claim.expectPresent()
    }

    @Test func theDiscoveredSkillTypeCarriesItsLayerDirectories() {
        #expect(
            Self.contributingDirectoriesFieldName != nil,
            """
            DiscoveredSkill carries no [\(Self.contributingDirectoryTypeName)] field, thus the \
            cases that hold the documents to naming that field prove nothing
            """)
    }

    @Test(arguments: removedSandboxRows)
    func theSecurityDocumentNamesNoOperatingSystemSandbox(row: DocumentClaim) throws {
        try row.expectAbsent(
            because: """
                the ToolMode of the host is the containment: the sandboxed mode starts no \
                process, and the App Sandbox is the sandbox
                """)
    }

    @Test(arguments: toolModeRows)
    func theSecurityDocumentNamesEachToolMode(row: DocumentClaim) throws {
        try row.expectPresent()
    }
}
