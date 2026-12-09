import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// Tests for `SkillWriter`: `add`, `edit`, `trash`, `restore` and
/// `emptyTrash` of a skill in the `.user` or `.project` layer of a registry,
/// the refusals of each, and the reload after each write.
///
/// Each test makes a stack of layer directories in temporary folders with
/// `LayerFixtureSupport`. The default stack holds a defaults, a user and a
/// project layer, lowest precedence first.
struct SkillWriterTests {
    /// The name of the skill that a test writes.
    private static let skillName = "new-skill"

    /// The name of a second skill.
    private static let otherSkillName = "other-skill"

    /// A time of a trash, in seconds after 1970: a fixed value, thus a test
    /// can compare it.
    private static let trashTime: TimeInterval = 1_800_000_000

    /// The body of a skill that the root session preloads.
    private static let preloadedBody = "Preloaded body text."

    /// A trash id that no trash gives: a ULID text of the right form.
    private static let unknownTrashID = "01ARZ3NDEKTSV4RRFFQ69G5FAV"

    /// The file name of the skill file.
    private static let skillFileName = "SKILL.md"

    /// The path of a file of a skill that is not the skill file.
    private static let referencePath = "references/guide.md"

    /// The text of a file of a skill that is not the skill file.
    private static let referenceText = "Guide text.\n"

    /// The text of a skill file whose frontmatter YAML does not parse.
    private static let unparseableMarkdown = "---\nname: [unclosed\n---\nBody.\n"

    /// The text of a skill file that has no `description`, which the
    /// validator gives a warning for.
    private static let noDescriptionMarkdown = "---\nname: \(skillName)\n---\nBody.\n"

    /// The text of a skill file whose `enabled` value is not a bool.
    private static let badEnabledMarkdown = ReloadTestSupport.skillFileContents(
        id: skillName, extraFrontmatter: "enabled: sometimes\n")

    /// The names that are not one safe path component.
    private static let badNames = ["", ".", "..", "a/b", "../escape", "/absolute"]

    /// The paths that leave the skill folder, or that are not relative.
    private static let escapingPaths = ["../other-skill/SKILL.md", "/etc/hosts", "", "~/notes.md"]

    // MARK: - add

    @Test func addWritesTheSkillFileInTheUserLayerByDefault() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        _ = try fixture.writer.add(name: Self.skillName, skillMarkdown: Self.markdown())

        #expect(fixture.fileExists(Self.skillFileName, of: Self.skillName, in: .user))
    }

    @Test func addWritesTheSkillFileInTheProjectLayerWithProject() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        _ = try fixture.writer.add(name: Self.skillName, skillMarkdown: Self.markdown(), layer: .project)

        #expect(fixture.fileExists(Self.skillFileName, of: Self.skillName, in: .project))
    }

    @Test func addWithProjectWritesNothingInTheUserLayer() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        _ = try fixture.writer.add(name: Self.skillName, skillMarkdown: Self.markdown(), layer: .project)

        #expect(!fixture.folderExists(Self.skillName, in: .user))
    }

    @Test func addWritesTheGivenMarkdown() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        _ = try fixture.writer.add(name: Self.skillName, skillMarkdown: Self.markdown())

        #expect(try fixture.text(of: Self.skillFileName, of: Self.skillName, in: .user) == Self.markdown())
    }

    @Test func addGivesTheNameTheLayerAndThePathOfTheFile() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        let outcome = try fixture.writer.add(name: Self.skillName, skillMarkdown: Self.markdown())

        let expected = SkillWriteResult(
            name: Self.skillName, layer: .user,
            path: fixture.url(of: Self.skillFileName, of: Self.skillName, in: .user).path)
        #expect(outcome == expected)
    }

    @Test func addRefusesAFolderThatIsAlreadyInThatLayer() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user, descriptionSuffix: "first")

        let refusal = Self.refusal { try fixture.writer.add(name: Self.skillName, skillMarkdown: Self.markdown()) }

        #expect(refusal != nil)
    }

    @Test func addOfAFolderThatIsAlreadyInThatLayerKeepsTheOldFile() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user, descriptionSuffix: "first")

        _ = try? fixture.writer.add(name: Self.skillName, skillMarkdown: Self.markdown(descriptionSuffix: "second"))

        #expect(
            try fixture.text(of: Self.skillFileName, of: Self.skillName, in: .user)
                == Self.markdown(descriptionSuffix: "first"))
    }

    /// A skill of the defaults layer is overridden with `add` of the same
    /// name in the user layer.
    @Test func addInTheUserLayerOverridesASkillOfTheDefaultsLayer() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .defaults, descriptionSuffix: "built in")
        fixture.registry.reload()

        _ = try fixture.writer.add(name: Self.skillName, skillMarkdown: Self.markdown(descriptionSuffix: "override"))

        #expect(Self.description(of: Self.skillName, in: fixture.registry)?.contains("override") == true)
    }

    @Test(arguments: SkillWriterTests.badNames)
    func addRefusesABadName(name: String) throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        let refusal = Self.refusal { try fixture.writer.add(name: name, skillMarkdown: Self.markdown()) }

        #expect(refusal != nil)
    }

    @Test(arguments: SkillWriterTests.badNames)
    func addOfABadNameWritesNothing(name: String) throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        _ = try? fixture.writer.add(name: name, skillMarkdown: Self.markdown())

        #expect(fixture.allFiles() == [])
    }

    @Test func addRefusesMarkdownWhoseFrontmatterDoesNotParse() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        let refusal = Self.refusal {
            try fixture.writer.add(name: Self.skillName, skillMarkdown: Self.unparseableMarkdown)
        }

        #expect(refusal != nil)
    }

    @Test func addOfMarkdownWhoseFrontmatterDoesNotParseWritesNothing() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        _ = try? fixture.writer.add(name: Self.skillName, skillMarkdown: Self.unparseableMarkdown)

        #expect(!fixture.folderExists(Self.skillName, in: .user))
    }

    /// The corrective of a warning gives the text of the warning, thus the
    /// model can correct the file.
    @Test func addRefusesMarkdownThatTheValidatorWarnsAbout() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        let refusal = Self.refusal {
            try fixture.writer.add(name: Self.skillName, skillMarkdown: Self.noDescriptionMarkdown)
        }

        #expect(refusal?.correction?.contains("description") == true)
    }

    @Test func addOfMarkdownThatTheValidatorWarnsAboutWritesNothing() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        _ = try? fixture.writer.add(name: Self.skillName, skillMarkdown: Self.noDescriptionMarkdown)

        #expect(!fixture.folderExists(Self.skillName, in: .user))
    }

    /// A value of `enabled` that is not a bool turns the skill off, thus such
    /// a file does not load.
    @Test func addRefusesMarkdownWhoseEnabledValueIsNotABool() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        _ = try? fixture.writer.add(name: Self.skillName, skillMarkdown: Self.badEnabledMarkdown)

        #expect(!fixture.folderExists(Self.skillName, in: .user))
    }

    @Test func addToALayerThatTheRegistryDoesNotHaveGivesACorrectiveThatNamesIt() throws {
        let fixture = try WriterFixture(sources: [.defaults, .project])
        defer { fixture.remove() }

        let refusal = Self.refusal { try fixture.writer.add(name: Self.skillName, skillMarkdown: Self.markdown()) }

        #expect(refusal?.correction?.contains("user") == true)
    }

    @Test func addToALayerThatTheRegistryDoesNotHaveWritesNothing() throws {
        let fixture = try WriterFixture(sources: [.defaults, .project])
        defer { fixture.remove() }

        _ = try? fixture.writer.add(name: Self.skillName, skillMarkdown: Self.markdown())

        #expect(fixture.allFiles() == [])
    }

    /// `init(roots:)` labels each root `.project`, thus a registry over bare
    /// roots has no user layer.
    @Test func addInTheUserLayerOfARegistryOverBareRootsGivesACorrective() throws {
        let root = try WatcherTestSupport.makeTempDirectory()
        defer { LayerFixtureSupport.removeDirectories([root]) }
        let writer = SkillWriter(registry: SkillsRegistry(roots: [root], mode: .open, watch: .none))

        let refusal = Self.refusal { try writer.add(name: Self.skillName, skillMarkdown: Self.markdown()) }

        #expect(refusal?.correction?.hasPrefix("This registry has no user layer.") == true)
    }

    @Test func addPutsTheNewSkillIntoMetadata() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        _ = try fixture.writer.add(name: Self.skillName, skillMarkdown: Self.markdown())

        #expect(fixture.registry.metadata().map(\.id) == [Self.skillName])
    }

    @Test func addPublishesExactlyOneReload() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        let baseline = fixture.registry.reloadPublicationCount

        _ = try fixture.writer.add(name: Self.skillName, skillMarkdown: Self.markdown())

        ReloadTestSupport.expectPublications(baseline + 1, of: fixture.registry)
    }

    // MARK: - edit

    @Test func editWritesTheSkillFileInTheUserLayerByDefault() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user, descriptionSuffix: "before")

        _ = try fixture.writer.edit(
            name: Self.skillName, path: Self.skillFileName, content: Self.markdown(descriptionSuffix: "after"))

        #expect(
            try fixture.text(of: Self.skillFileName, of: Self.skillName, in: .user)
                == Self.markdown(descriptionSuffix: "after"))
    }

    @Test func editWritesTheSkillFileInTheProjectLayerWithProject() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .project, descriptionSuffix: "before")

        _ = try fixture.writer.edit(
            name: Self.skillName, path: Self.skillFileName, content: Self.markdown(descriptionSuffix: "after"),
            layer: .project)

        #expect(
            try fixture.text(of: Self.skillFileName, of: Self.skillName, in: .project)
                == Self.markdown(descriptionSuffix: "after"))
    }

    @Test func editOfTheProjectLayerKeepsTheCopyOfTheUserLayer() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user, descriptionSuffix: "user copy")
        try fixture.writeSkill(Self.skillName, in: .project, descriptionSuffix: "project copy")

        _ = try fixture.writer.edit(
            name: Self.skillName, path: Self.skillFileName, content: Self.markdown(descriptionSuffix: "after"),
            layer: .project)

        #expect(
            try fixture.text(of: Self.skillFileName, of: Self.skillName, in: .user)
                == Self.markdown(descriptionSuffix: "user copy"))
    }

    @Test func editWritesAFileOfTheSkillThatIsNotTheSkillFile() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)

        _ = try fixture.writer.edit(name: Self.skillName, path: Self.referencePath, content: Self.referenceText)

        #expect(try fixture.text(of: Self.referencePath, of: Self.skillName, in: .user) == Self.referenceText)
    }

    @Test func editGivesTheNameTheLayerAndThePathOfTheFile() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .project)

        let outcome = try fixture.writer.edit(
            name: Self.skillName, path: Self.referencePath, content: Self.referenceText, layer: .project)

        let expected = SkillWriteResult(
            name: Self.skillName, layer: .project,
            path: fixture.url(of: Self.referencePath, of: Self.skillName, in: .project).path)
        #expect(outcome == expected)
    }

    @Test(arguments: SkillWriterTests.escapingPaths)
    func editRefusesAPathOutOfTheSkillFolder(path: String) throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)

        let refusal = Self.refusal {
            try fixture.writer.edit(name: Self.skillName, path: path, content: Self.referenceText)
        }

        #expect(refusal != nil)
    }

    @Test(arguments: SkillWriterTests.escapingPaths)
    func editOfAPathOutOfTheSkillFolderWritesNothing(path: String) throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        let before = fixture.allFiles()

        _ = try? fixture.writer.edit(name: Self.skillName, path: path, content: Self.referenceText)

        #expect(fixture.allFiles() == before)
    }

    @Test func editRefusesASkillThatIsOnlyInTheDefaultsLayerWithACorrectiveThatNamesTheLayer() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .defaults)

        let refusal = Self.refusal { try fixture.writer.edit(
            name: Self.skillName, path: Self.skillFileName, content: Self.markdown(descriptionSuffix: "after")) }

        #expect(refusal?.correction?.contains("defaults") == true)
    }

    @Test func editOfASkillThatIsOnlyInAReadOnlyLayerTellsTheModelToUseAdd() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .defaults)

        let refusal = Self.refusal { try fixture.writer.edit(
            name: Self.skillName, path: Self.skillFileName, content: Self.markdown(descriptionSuffix: "after")) }

        #expect(refusal?.correction?.contains("`add`") == true)
    }

    @Test func editRefusesASkillThatIsOnlyInAMarketplaceLayerWithACorrectiveThatNamesTheLayer() throws {
        let fixture = try WriterFixture(sources: [.marketplace, .user, .project])
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .marketplace)

        let refusal = Self.refusal { try fixture.writer.edit(
            name: Self.skillName, path: Self.skillFileName, content: Self.markdown(descriptionSuffix: "after")) }

        #expect(refusal?.correction?.contains("marketplace") == true)
    }

    @Test func editOfASkillThatIsOnlyInAMarketplaceLayerWritesNothing() throws {
        let fixture = try WriterFixture(sources: [.marketplace, .user, .project])
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .marketplace)
        let before = fixture.allFiles()

        _ = try? fixture.writer.edit(
            name: Self.skillName, path: Self.skillFileName, content: Self.markdown(descriptionSuffix: "after"))

        #expect(fixture.allFiles() == before)
    }

    /// The corrective names the other writable layer that holds the skill,
    /// thus the model can give that layer.
    @Test func editRefusesASkillThatIsOnlyInTheOtherWritableLayer() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .project)

        let refusal = Self.refusal { try fixture.writer.edit(
            name: Self.skillName, path: Self.skillFileName, content: Self.markdown(descriptionSuffix: "after")) }

        #expect(refusal?.correction?.contains("project") == true)
    }

    @Test func editOfASkillThatIsOnlyInTheOtherWritableLayerWritesNothing() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .project)

        _ = try? fixture.writer.edit(
            name: Self.skillName, path: Self.skillFileName, content: Self.markdown(descriptionSuffix: "after"))

        #expect(!fixture.folderExists(Self.skillName, in: .user))
    }

    @Test func editRefusesASkillFileThatTheValidatorWarnsAbout() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user, descriptionSuffix: "before")

        let refusal = Self.refusal {
            try fixture.writer.edit(name: Self.skillName, path: Self.skillFileName, content: Self.noDescriptionMarkdown)
        }

        #expect(refusal?.correction?.contains("This skill has no description") == true)
        #expect(
            try fixture.text(of: Self.skillFileName, of: Self.skillName, in: .user)
                == Self.markdown(descriptionSuffix: "before"))
    }

    @Test(arguments: SkillWriterTests.badNames)
    func editRefusesABadName(name: String) throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        let refusal = Self.refusal {
            try fixture.writer.edit(name: name, path: Self.referencePath, content: Self.referenceText)
        }

        #expect(refusal != nil)
    }

    @Test func editOfALayerThatTheRegistryDoesNotHaveGivesACorrectiveThatNamesIt() throws {
        let fixture = try WriterFixture(sources: [.defaults, .user])
        defer { fixture.remove() }

        let refusal = Self.refusal { try fixture.writer.edit(
            name: Self.skillName, path: Self.skillFileName, content: Self.markdown(), layer: .project) }

        #expect(refusal?.correction?.contains("project") == true)
    }

    @Test func editPutsTheChangeIntoMetadata() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user, descriptionSuffix: "before")
        fixture.registry.reload()

        _ = try fixture.writer.edit(
            name: Self.skillName, path: Self.skillFileName, content: Self.markdown(descriptionSuffix: "after"))

        #expect(Self.description(of: Self.skillName, in: fixture.registry)?.contains("after") == true)
    }

    @Test func editPublishesExactlyOneReload() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user, descriptionSuffix: "before")
        fixture.registry.reload()
        let baseline = fixture.registry.reloadPublicationCount

        _ = try fixture.writer.edit(
            name: Self.skillName, path: Self.skillFileName, content: Self.markdown(descriptionSuffix: "after"))

        ReloadTestSupport.expectPublications(baseline + 1, of: fixture.registry)
    }

    // MARK: - trash

    @Test func trashTakesTheFolderOutOfTheUserLayerByDefault() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)

        _ = try fixture.writer.trash(name: Self.skillName)

        #expect(!fixture.folderExists(Self.skillName, in: .user))
    }

    @Test func trashKeepsTheFilesOfTheSkillInTheTrash() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        let before = try fixture.text(of: Self.skillFileName, of: Self.skillName, in: .user)

        let outcome = try fixture.writer.trash(name: Self.skillName)

        let trashed = outcome.trashed
        let fileURL = URL(fileURLWithPath: trashed.path).appendingPathComponent(Self.skillFileName)
        #expect(try String(contentsOf: fileURL, encoding: .utf8) == before)
    }

    @Test func trashPutsTheFolderInTheTrashOfItsOwnLayer() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .project)

        let outcome = try fixture.writer.trash(name: Self.skillName, layer: .project)

        let trashed = outcome.trashed
        let trashFolder = fixture.root(of: .project).appendingPathComponent(Trash.folderName).path
        #expect(trashed.layer == .project && trashed.path.hasPrefix(trashFolder))
    }

    @Test func trashGivesTheNameAndTheTimeOfTheTrash() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        let date = Date(timeIntervalSince1970: Self.trashTime)

        let outcome = try fixture.writer.trash(name: Self.skillName, layer: .user, at: date)

        let trashed = outcome.trashed
        #expect(trashed.name == Self.skillName && trashed.trashedAt == date)
    }

    @Test func trashOfTheProjectLayerNamesTheCopyOfTheUserLayerThatAppliesNow() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        try fixture.writeSkill(Self.skillName, in: .project)
        fixture.registry.reload()

        let outcome = try fixture.writer.trash(name: Self.skillName, layer: .project)

        #expect(outcome.visibleCopyLayer == "user")
    }

    @Test func trashOfTheOnlyCopyNamesNoCopy() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)

        let outcome = try fixture.writer.trash(name: Self.skillName)

        let result = outcome
        #expect(result.visibleCopyLayer == nil)
    }

    @Test func trashRefusesAFolderThatIsNotInThatLayer() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        let refusal = Self.refusal { try fixture.writer.trash(name: Self.skillName) }

        #expect(refusal != nil)
    }

    /// The correction names the path to hide the skill that a model can
    /// take: `enabled: false` of `update`, in the group `skills`, through the
    /// `graphql` tool. `disable skill` is in the GraphQL group only.
    @Test func trashOfASkillThatIsOnlyInTheDefaultsLayerGivesTheCorrectiveThatNamesTheGroup() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .defaults)

        let refusal = Self.refusal { try fixture.writer.trash(name: Self.skillName) }

        let corrective = "\(Self.skillName) is read-only, so it cannot go to the Trash. To hide it, use "
            + "`enabled: false` of `update` in the group `skills`, through the `graphql` tool."
        #expect(refusal?.correction?.hasSuffix(corrective) == true)
    }

    @Test(arguments: SkillWriterTests.badNames)
    func trashRefusesABadName(name: String) throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        let refusal = Self.refusal { try fixture.writer.trash(name: name) }

        #expect(refusal != nil)
    }

    /// A name of `.` names the layer root itself, thus a writer that did not
    /// check the name would move the whole layer.
    @Test func trashOfTheNameDotKeepsTheLayerRoot() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)

        _ = try? fixture.writer.trash(name: ".")

        #expect(fixture.folderExists(Self.skillName, in: .user))
    }

    @Test func trashOfALayerThatTheRegistryDoesNotHaveGivesACorrectiveThatNamesIt() throws {
        let fixture = try WriterFixture(sources: [.defaults, .project])
        defer { fixture.remove() }

        let refusal = Self.refusal { try fixture.writer.trash(name: Self.skillName) }

        #expect(refusal?.correction?.contains("user") == true)
    }

    @Test func trashTakesTheSkillOutOfMetadata() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        fixture.registry.reload()

        _ = try fixture.writer.trash(name: Self.skillName)

        #expect(fixture.registry.metadata().isEmpty)
    }

    @Test func trashTakesTheSkillOutOfTheSlashCommands() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        fixture.registry.reload()

        _ = try fixture.writer.trash(name: Self.skillName)

        #expect(!fixture.registry.commandListing().contains { $0.id == Self.skillName })
    }

    @Test func trashTakesTheSkillOutOfThePreload() async throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try ReloadTestSupport.writeSkillFile(
            id: Self.skillName, in: fixture.root(of: .user), extraFrontmatter: "preload: true\n",
            body: Self.preloadedBody)
        fixture.registry.reload()

        _ = try fixture.writer.trash(name: Self.skillName)

        #expect(!(await fixture.registry.preloadedBodies()).contains(Self.preloadedBody))
    }

    @Test func trashPublishesExactlyOneReload() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        fixture.registry.reload()
        let baseline = fixture.registry.reloadPublicationCount

        _ = try fixture.writer.trash(name: Self.skillName)

        ReloadTestSupport.expectPublications(baseline + 1, of: fixture.registry)
    }

    // MARK: - restore

    @Test func restorePutsTheSkillBackInItsLayer() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .project)
        _ = try fixture.writer.trash(name: Self.skillName, layer: .project)

        _ = try fixture.writer.restore(name: Self.skillName)

        #expect(fixture.fileExists(Self.skillFileName, of: Self.skillName, in: .project))
    }

    @Test func restorePutsTheSkillBackInMetadata() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        _ = try fixture.writer.trash(name: Self.skillName)

        _ = try fixture.writer.restore(name: Self.skillName)

        #expect(fixture.registry.metadata().map(\.id) == [Self.skillName])
    }

    @Test func restoreWithNoTrashIDPutsBackTheNewestCopy() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.trashTwoCopies(of: Self.skillName, oldSuffix: "old", newSuffix: "new")

        _ = try fixture.writer.restore(name: Self.skillName)

        #expect(try fixture.text(of: Self.skillFileName, of: Self.skillName, in: .user).contains("new"))
    }

    @Test func restoreWithATrashIDInAnyCasePutsBackThatCopy() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.trashTwoCopies(of: Self.skillName, oldSuffix: "old", newSuffix: "new")
        let oldest = try #require(try fixture.writer.trashedSkills().last)

        _ = try fixture.writer.restore(name: Self.skillName, trashID: oldest.trashID.lowercased())

        #expect(try fixture.text(of: Self.skillFileName, of: Self.skillName, in: .user).contains("old"))
    }

    @Test func restoreWithALayerReadsOnlyTheTrashOfThatLayer() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        _ = try fixture.writer.trash(name: Self.skillName, layer: .user)

        let refusal = Self.refusal { try fixture.writer.restore(name: Self.skillName, trashID: nil, layer: .project) }

        #expect(refusal?.correction?.contains("is not in the Trash") == true)
    }

    @Test func restoreNamesTheCopiesThatStayInTheTrash() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.trashTwoCopies(of: Self.skillName, oldSuffix: "old", newSuffix: "new")
        let oldest = try #require(try fixture.writer.trashedSkills().last)

        let outcome = try fixture.writer.restore(name: Self.skillName)

        #expect(outcome.otherTrashIDs == [oldest.trashID])
    }

    @Test func restoreOfANameThatAWritableLayerHoldsLiveChangesNothing() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user, descriptionSuffix: "trashed")
        _ = try fixture.writer.trash(name: Self.skillName)
        try fixture.writeSkill(Self.skillName, in: .user, descriptionSuffix: "live")
        let before = try fixture.contents(of: .user)

        let refusal = Self.refusal { try fixture.writer.restore(name: Self.skillName) }

        #expect(refusal?.correction?.contains("already in the user layer") == true)
        #expect(try fixture.contents(of: .user) == before)
    }

    /// A live copy in another writable layer does not refuse a restore: only
    /// the layer that the restore writes to can refuse it.
    @Test func restoreOfANameThatAnotherWritableLayerHoldsLivePutsTheCopyBack() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        try fixture.writeSkill(Self.skillName, in: .project)
        _ = try fixture.writer.trash(name: Self.skillName, layer: .project)

        _ = try fixture.writer.restore(name: Self.skillName)

        #expect(fixture.folderExists(Self.skillName, in: .project))
    }

    @Test func trashOfTheUserCopyUnderALiveProjectCopyNamesNoCopy() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        try fixture.writeSkill(Self.skillName, in: .project)
        fixture.registry.reload()

        let outcome = try fixture.writer.trash(name: Self.skillName, layer: .user)

        #expect(outcome.visibleCopyLayer == nil)
    }

    @Test func emptyTrashCountsEachDeletedCopy() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.trashTwoCopies(of: Self.skillName, oldSuffix: "old", newSuffix: "new")

        let outcome = try fixture.writer.emptyTrash(ids: nil, layer: nil)

        #expect(outcome.count == 2)
    }

    /// A read-only copy of the same name does not refuse a restore: the
    /// restored copy covers it again, as before the trash.
    @Test func restoreOfANameThatOnlyTheDefaultsLayerHoldsLivePutsTheCopyBack() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .defaults)
        try fixture.writeSkill(Self.skillName, in: .user)
        _ = try fixture.writer.trash(name: Self.skillName)

        _ = try fixture.writer.restore(name: Self.skillName)

        #expect(fixture.folderExists(Self.skillName, in: .user))
    }

    @Test func restoreOfANameThatTheTrashDoesNotHoldGivesACorrective() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        let refusal = Self.refusal { try fixture.writer.restore(name: Self.skillName) }

        #expect(refusal?.correction?.contains("is not in the Trash") == true)
    }

    @Test func restoreWithAnUnknownTrashIDNamesTheTrashIDsOfTheName() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        let trashed = try fixture.writer.trash(name: Self.skillName)

        let refusal = Self.refusal { try fixture.writer.restore(name: Self.skillName, trashID: Self.unknownTrashID) }

        #expect(refusal?.correction?.contains(trashed.trashed.trashID) == true)
    }

    // MARK: - emptyTrash

    @Test func emptyTrashDeletesEachTrashedSkillForGood() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.trashTwoCopies(of: Self.skillName, oldSuffix: "old", newSuffix: "new")

        _ = try fixture.writer.emptyTrash(ids: nil, layer: nil)

        #expect(try fixture.writer.trashedSkills().isEmpty)
    }

    @Test func emptyTrashGivesEachDeletedCopy() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.trashTwoCopies(of: Self.skillName, oldSuffix: "old", newSuffix: "new")
        let trashed = try fixture.writer.trashedSkills()

        let outcome = try fixture.writer.emptyTrash(ids: nil, layer: nil)

        #expect(outcome.deleted == trashed)
    }

    @Test func emptyTrashWithTheIDOfASkillKeepsTheOtherTrashedSkills() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        for name in [Self.skillName, Self.otherSkillName] {
            try fixture.writeSkill(name, in: .user)
            _ = try fixture.writer.trash(name: name)
        }

        _ = try fixture.writer.emptyTrash(ids: [Self.skillName], layer: nil)

        #expect(try fixture.writer.trashedSkills().map(\.name) == [Self.otherSkillName])
    }

    @Test func emptyTrashWithATrashIDDeletesOnlyThatCopy() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.trashTwoCopies(of: Self.skillName, oldSuffix: "old", newSuffix: "new")
        let copies = try fixture.writer.trashedSkills()
        let newest = try #require(copies.first)

        _ = try fixture.writer.emptyTrash(ids: [newest.trashID], layer: nil)

        #expect(try fixture.writer.trashedSkills() == Array(copies.dropFirst()))
    }

    @Test func emptyTrashOfOneLayerKeepsTheTrashOfTheOtherLayer() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        for layer in [SkillWriteLayer.user, .project] {
            try fixture.writeSkill(Self.skillName, in: layer.source)
            _ = try fixture.writer.trash(name: Self.skillName, layer: layer)
        }

        _ = try fixture.writer.emptyTrash(ids: nil, layer: .project)

        #expect(try fixture.writer.trashedSkills().map(\.layer) == [.user])
    }

    @Test func emptyTrashNamesTheIDsThatSelectNoCopy() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        _ = try fixture.writer.trash(name: Self.skillName)

        let outcome = try fixture.writer.emptyTrash(ids: [Self.skillName, Self.otherSkillName], layer: nil)

        #expect(outcome.missingIDs == [Self.otherSkillName])
    }

    @Test func emptyTrashWithAnEmptyListOfIDsDeletesNothing() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .user)
        _ = try fixture.writer.trash(name: Self.skillName)

        let refusal = Self.refusal { try fixture.writer.emptyTrash(ids: [], layer: nil) }

        #expect(refusal != nil)
        #expect(try fixture.writer.trashedSkills().count == 1)
    }

    @Test func emptyTrashOfIDsThatSelectNoCopyGivesACorrective() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }

        let refusal = Self.refusal { try fixture.writer.emptyTrash(ids: [Self.skillName], layer: nil) }

        #expect(refusal?.correction?.contains(Self.skillName) == true)
    }

    @Test func emptyTrashDoesNotChangeTheLiveSkills() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.otherSkillName, in: .user)
        try fixture.writeSkill(Self.skillName, in: .user)
        _ = try fixture.writer.trash(name: Self.skillName)
        fixture.registry.reload()

        _ = try fixture.writer.emptyTrash(ids: nil, layer: nil)

        #expect(fixture.registry.metadata().map(\.id) == [Self.otherSkillName])
    }

    // MARK: - The defaults layer is never written

    /// Each operation on a skill that the defaults layer also holds leaves
    /// the defaults folder byte for byte as it was.
    @Test func theDefaultsFolderIsUnchangedAfterEachOperation() throws {
        let fixture = try WriterFixture()
        defer { fixture.remove() }
        try fixture.writeSkill(Self.skillName, in: .defaults, descriptionSuffix: "built in")
        let before = try fixture.contents(of: .defaults)

        _ = try fixture.writer.add(name: Self.skillName, skillMarkdown: Self.markdown(descriptionSuffix: "override"))
        #expect(try fixture.contents(of: .defaults) == before, "after add")

        _ = try fixture.writer.edit(name: Self.skillName, path: Self.referencePath, content: Self.referenceText)
        #expect(try fixture.contents(of: .defaults) == before, "after edit")

        _ = try fixture.writer.trash(name: Self.skillName)
        #expect(try fixture.contents(of: .defaults) == before, "after trash")

        _ = try fixture.writer.restore(name: Self.skillName)
        _ = try fixture.writer.trash(name: Self.skillName)
        _ = try fixture.writer.emptyTrash(ids: nil, layer: nil)
        #expect(try fixture.contents(of: .defaults) == before, "after restore and empty trash")
    }

    // MARK: - Helpers

    /// A valid skill file of `skillName`.
    ///
    /// - Parameter descriptionSuffix: Text at the end of the description, so
    ///   two versions of the file differ.
    /// - Returns: The text of the skill file.
    private static func markdown(descriptionSuffix: String = "") -> String {
        ReloadTestSupport.skillFileContents(id: skillName, descriptionSuffix: descriptionSuffix)
    }

    /// The description of the skill `id` in the metadata of `registry`.
    ///
    /// - Parameters:
    ///   - id: The skill id.
    ///   - registry: The registry to read.
    /// - Returns: The description, or `nil` when the metadata has no such
    ///   skill.
    private static func description(of id: String, in registry: SkillsRegistry) -> String? {
        registry.metadata().first { $0.id == id }?.description
    }
    /// The refusal of a write, or `nil` when the write returns.
    ///
    /// - Parameter write: The write.
    /// - Returns: The `SkillRefusal` that the write threw, or `nil`.
    private static func refusal<Result>(of write: () throws -> Result) -> SkillRefusal? {
        do {
            _ = try write()
            return nil
        } catch {
            return error as? SkillRefusal
        }
    }
}

/// A stack of layer directories in temporary folders, a registry over the
/// stack, and a writer of that registry.
private struct WriterFixture {
    /// The source of each layer, lowest precedence first.
    let sources: [DotfolderStack.Source]

    /// The root of each layer, in the order of `sources`.
    let directories: [URL]

    /// The registry over the layers.
    let registry: SkillsRegistry

    /// The writer under test.
    var writer: SkillWriter { SkillWriter(registry: registry) }

    /// Makes one temporary folder for each source, and a registry over them.
    ///
    /// - Parameter sources: The source of each layer, lowest precedence
    ///   first. The default is a defaults, a user and a project layer.
    /// - Throws: Whatever `LayerFixtureSupport.makeLayerDirectories(count:)`
    ///   throws.
    init(sources: [DotfolderStack.Source] = [.defaults, .user, .project]) throws {
        self.sources = sources
        directories = try LayerFixtureSupport.makeLayerDirectories(count: sources.count)
        registry = SkillsRegistry(
            layers: zip(sources, directories).map { DotfolderStack.Layer(source: $0, root: $1) }, mode: .open, watch: .none)
    }

    /// Removes each layer folder.
    func remove() {
        LayerFixtureSupport.removeDirectories(directories)
    }

    /// The time between the two trashes of `trashTwoCopies`, in seconds.
    private static let secondsBetweenTrashes: TimeInterval = 60

    /// Writes the skill `name` in the user layer and moves it to the Trash,
    /// two times, with a later time for the second trash.
    ///
    /// - Parameters:
    ///   - name: The skill name.
    ///   - oldSuffix: The description suffix of the first copy.
    ///   - newSuffix: The description suffix of the second copy.
    /// - Throws: Whatever a write or a trash throws.
    func trashTwoCopies(of name: String, oldSuffix: String, newSuffix: String) throws {
        let start = Date()
        for (index, suffix) in [oldSuffix, newSuffix].enumerated() {
            try writeSkill(name, in: .user, descriptionSuffix: suffix)
            let date = start.addingTimeInterval(Double(index) * Self.secondsBetweenTrashes)
            _ = try writer.trash(name: name, layer: .user, at: date)
        }
    }

    /// The root of the layer of `source`.
    ///
    /// - Parameter source: The source of the layer.
    /// - Returns: The root of the first layer of that source.
    func root(of source: DotfolderStack.Source) -> URL {
        let index = sources.firstIndex(of: source) ?? sources.startIndex
        return directories[index]
    }

    /// The folder of the skill `name` in the layer of `source`.
    ///
    /// - Parameters:
    ///   - name: The skill name.
    ///   - source: The source of the layer.
    /// - Returns: The URL of the folder.
    func folderURL(of name: String, in source: DotfolderStack.Source) -> URL {
        root(of: source).appendingPathComponent(name, isDirectory: true)
    }

    /// The file `path` of the skill `name` in the layer of `source`.
    ///
    /// - Parameters:
    ///   - path: The path of the file, relative to the skill folder.
    ///   - name: The skill name.
    ///   - source: The source of the layer.
    /// - Returns: The URL of the file.
    func url(of path: String, of name: String, in source: DotfolderStack.Source) -> URL {
        folderURL(of: name, in: source).appendingPathComponent(path)
    }

    /// Writes a valid skill file of `name` in the layer of `source`.
    ///
    /// - Parameters:
    ///   - name: The skill name.
    ///   - source: The source of the layer.
    ///   - descriptionSuffix: Text at the end of the description.
    /// - Throws: Whatever `ReloadTestSupport.writeSkillFile` throws.
    func writeSkill(_ name: String, in source: DotfolderStack.Source, descriptionSuffix: String = "") throws {
        try ReloadTestSupport.writeSkillFile(id: name, in: root(of: source), descriptionSuffix: descriptionSuffix)
    }

    /// Whether the file `path` of the skill `name` is in the layer of
    /// `source`.
    ///
    /// - Parameters:
    ///   - path: The path of the file, relative to the skill folder.
    ///   - name: The skill name.
    ///   - source: The source of the layer.
    /// - Returns: `true` when the file exists.
    func fileExists(_ path: String, of name: String, in source: DotfolderStack.Source) -> Bool {
        FileManager.default.fileExists(atPath: url(of: path, of: name, in: source).path)
    }

    /// Whether the folder of the skill `name` is in the layer of `source`.
    ///
    /// - Parameters:
    ///   - name: The skill name.
    ///   - source: The source of the layer.
    /// - Returns: `true` when the folder exists.
    func folderExists(_ name: String, in source: DotfolderStack.Source) -> Bool {
        FileManager.default.fileExists(atPath: folderURL(of: name, in: source).path)
    }

    /// The text of the file `path` of the skill `name` in the layer of
    /// `source`.
    ///
    /// - Parameters:
    ///   - path: The path of the file, relative to the skill folder.
    ///   - name: The skill name.
    ///   - source: The source of the layer.
    /// - Returns: The text of the file.
    /// - Throws: Whatever `String(contentsOf:encoding:)` throws.
    func text(of path: String, of name: String, in source: DotfolderStack.Source) throws -> String {
        try String(contentsOf: url(of: path, of: name, in: source), encoding: .utf8)
    }

    /// Every file and folder below the layer of `source`, with the bytes of
    /// each file, by path relative to the layer root.
    ///
    /// - Parameter source: The source of the layer.
    /// - Returns: The bytes of each file; a folder maps to empty bytes.
    /// - Throws: Whatever `Data(contentsOf:)` throws.
    func contents(of source: DotfolderStack.Source) throws -> [String: Data] {
        let root = root(of: source)
        let paths = FileManager.default.subpaths(atPath: root.path) ?? []
        return try Dictionary(
            uniqueKeysWithValues: paths.map { path in (path, try Self.bytes(at: root.appendingPathComponent(path))) })
    }

    /// Every path below each layer root, each with the index of its layer in
    /// front, sorted.
    ///
    /// - Returns: The sorted paths.
    func allFiles() -> [String] {
        directories.enumerated().flatMap { index, root in
            (FileManager.default.subpaths(atPath: root.path) ?? []).map { "\(index)/\($0)" }
        }
        .sorted()
    }

    /// The bytes of the file at `url`, or empty bytes for a folder.
    ///
    /// - Parameter url: The file or folder.
    /// - Returns: The bytes.
    /// - Throws: Whatever `Data(contentsOf:)` throws.
    private static func bytes(at url: URL) throws -> Data {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue
        else { return Data() }
        return try Data(contentsOf: url)
    }
}
