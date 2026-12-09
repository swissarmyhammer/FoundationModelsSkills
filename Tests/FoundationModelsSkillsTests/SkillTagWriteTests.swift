import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// `tag skill` and `untag skill` of the `skills` tool, `addTags` and
/// `removeTags` of `updateSkill`, and `enable skill` and `disable skill` of a
/// marketplace skill, by the rule of storage of the tags design of
/// FoundationModelsExtras: a writable skill keeps its tags in its own
/// `SKILL.md`, and a read-only skill keeps its tags and its `enabled` value in
/// the facts file of the user layer.
///
/// Each test uses ``Fixture``: a marketplace layer with one skill, a user
/// layer with one skill, and the tool and the endpoint over them.
struct SkillTagWriteTests {
    // MARK: - Constants

    /// The skill of the user layer: a writable skill.
    private static let localID = "mine"

    /// The skill of the marketplace layer: a read-only skill.
    private static let marketplaceSkillID = MarketplaceTestSupport.fixtureSkillID

    /// The id of the marketplace of the fixture.
    private static let marketplaceID = "shop"

    /// The commit of the snapshot of the marketplace of the fixture.
    private static let marketplaceSHA = "1a2b3c4"

    /// The tag that a test gives, as a person writes it.
    private static let writtenTag = "Bug Fix"

    /// The same tag as ``writtenTag`` by `TagKey`, in another spelling.
    private static let spellingVariant = "BUG_FIX"

    /// A second tag, which is not ``writtenTag``.
    private static let otherTag = "review"

    /// One character more than the 1024 characters that `SkillValidator`
    /// permits for a description (`LONG_DESCRIPTION`), which
    /// gives a warning, thus a write refuses it.
    private static let overLongDescriptionCount = 1025

    /// An id of the facts file that names no skill.
    private static let orphanID = "ghost"

    /// The `SKILL.md` of ``localID`` for the byte test: comments, quotes, a
    /// blank line, an unknown key, a flow list of tags and CRLF line breaks.
    private static let bytesOriginal =
        "---\r\n"
        + "# A comment before the keys.\r\n"
        + "name: mine # the id\r\n"
        + "description: 'Keeps each byte.'\r\n"
        + "\r\n"
        + "tags: [first] # the tags\r\n"
        + "x-owner: team # an unknown key\r\n"
        + "---\r\n"
        + "Do the work.\r\n"

    // MARK: - A writable skill

    /// `tag skill` of a writable skill changes only the line of `tags` in its
    /// `SKILL.md`. Each comment, quote, blank line, unknown key, line break
    /// and the body stay byte for byte.
    @Test func tagSkillOfAWritableSkillKeepsEachOtherByte() async throws {
        let fixture = try Fixture(localText: Self.bytesOriginal)
        defer { fixture.remove() }

        _ = try await fixture.call("tag skill", id: Self.localID, tags: [Self.writtenTag])

        #expect(
            try fixture.localText()
                == Self.bytesOriginal.replacingOccurrences(
                    of: "tags: [first] # the tags", with: "tags: [first, \(Self.writtenTag)] # the tags"))
    }

    /// `tag skill` of a writable skill writes no facts file.
    @Test func tagSkillOfAWritableSkillWritesNoFactsFile() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.call("tag skill", id: Self.localID, tags: [Self.writtenTag])

        #expect(!FileManager.default.fileExists(atPath: fixture.factsFile.path))
    }

    /// `tag skill` of a writable skill gives it the tag.
    @Test func tagSkillOfAWritableSkillGivesItTheTag() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.call("tag skill", id: Self.localID, tags: [Self.writtenTag])

        #expect(fixture.record(of: Self.localID)?.tags == [Self.writtenTag])
    }

    /// A tag that the skill has in another spelling does not come again, and
    /// the first spelling stays.
    @Test func aTagInAnotherSpellingDoesNotComeAgain() async throws {
        let fixture = try Fixture(localFrontmatter: "tags: [\(Self.writtenTag)]\n")
        defer { fixture.remove() }

        _ = try await fixture.call("tag skill", id: Self.localID, tags: [Self.spellingVariant])

        #expect(fixture.record(of: Self.localID)?.tags == [Self.writtenTag])
    }

    /// `untag skill` with another spelling of a tag removes the tag of a
    /// writable skill.
    @Test func untagOfASpellingVariantRemovesTheTagOfAWritableSkill() async throws {
        let fixture = try Fixture(localFrontmatter: "tags: [\(Self.writtenTag), \(Self.otherTag)]\n")
        defer { fixture.remove() }

        _ = try await fixture.call("untag skill", id: Self.localID, tags: [Self.spellingVariant])

        #expect(fixture.record(of: Self.localID)?.tags == [Self.otherTag])
    }

    /// `untag skill` of a writable skill removes the tag from the facts
    /// entry of the skill too.
    @Test func untagOfAWritableSkillRemovesTheTagFromTheFactsEntry() async throws {
        let fixture = try Fixture(localFrontmatter: "tags: [\(Self.writtenTag)]\n")
        defer { fixture.remove() }
        try fixture.writeFacts("\(Self.localID):\n  tags: [\(Self.otherTag)]\n")

        _ = try await fixture.call("untag skill", id: Self.localID, tags: [Self.otherTag])

        #expect(fixture.record(of: Self.localID)?.tags == [Self.writtenTag])
    }

    /// A scalar `tags` value loads with its one tag.
    @Test func aScalarTagsValueGivesItsOneTag() async throws {
        let fixture = try Fixture(localFrontmatter: "tags: git\n")
        defer { fixture.remove() }

        #expect(fixture.record(of: Self.localID)?.tags == ["git"])
    }

    // MARK: - A marketplace skill

    /// `tag skill` of a marketplace skill writes the facts file of the user
    /// layer.
    @Test func tagSkillOfAMarketplaceSkillWritesTheFactsFile() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.call("tag skill", id: Self.marketplaceSkillID, tags: [Self.writtenTag])

        #expect(FileManager.default.fileExists(atPath: fixture.factsFile.path))
    }

    /// `tag skill` of a marketplace skill leaves its `SKILL.md` as it was.
    @Test func tagSkillOfAMarketplaceSkillLeavesItsFileAsItWas() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = try fixture.marketplaceText()

        _ = try await fixture.call("tag skill", id: Self.marketplaceSkillID, tags: [Self.writtenTag])

        #expect(try fixture.marketplaceText() == before)
    }

    /// `tag skill` of a marketplace skill gives it the tag.
    @Test func tagSkillOfAMarketplaceSkillGivesItTheTag() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.call("tag skill", id: Self.marketplaceSkillID, tags: [Self.writtenTag])

        #expect(fixture.record(of: Self.marketplaceSkillID)?.tags == [Self.writtenTag])
    }

    /// The answer of `tag skill` of a marketplace skill names the facts file.
    @Test func theAnswerOfAMarketplaceSkillNamesTheFactsFile() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call("tag skill", id: Self.marketplaceSkillID, tags: [Self.writtenTag])

        #expect(
            answer == "Tagged the skill `\(Self.marketplaceSkillID)` in the user layer: `\(fixture.factsFile.path)`.")
    }

    /// `untag skill` with another spelling of a tag removes the tag of a
    /// marketplace skill.
    @Test func untagOfASpellingVariantRemovesTheTagOfAMarketplaceSkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try await fixture.call("tag skill", id: Self.marketplaceSkillID, tags: [Self.writtenTag])

        _ = try await fixture.call("untag skill", id: Self.marketplaceSkillID, tags: [Self.spellingVariant])

        #expect(fixture.record(of: Self.marketplaceSkillID)?.tags == [])
    }

    /// `untag skill` of a tag that the read-only file of a marketplace skill
    /// has refuses the whole call.
    @Test func untagOfATagOfAReadOnlyFileIsRefused() async throws {
        let fixture = try Fixture(marketplaceFrontmatter: "tags: [\(Self.writtenTag)]\n")
        defer { fixture.remove() }

        let answer = try await fixture.call("untag skill", id: Self.marketplaceSkillID, tags: [Self.spellingVariant])

        #expect(
            answer.toolAnswerCorrection?.hasPrefix(
                "The tag `\(Self.spellingVariant)` is in the read-only file of `\(Self.marketplaceSkillID)`") == true)
    }

    /// A refused `removeTags` of a read-only file refuses the `addTags` of the
    /// same call too: the tags do not change.
    @Test func aRefusedRemovalOfAReadOnlyFileAddsNoTag() async throws {
        let fixture = try Fixture(marketplaceFrontmatter: "tags: [\(Self.writtenTag)]\n")
        defer { fixture.remove() }

        _ = try await fixture.update(
            Self.marketplaceSkillID, "addTags: [\"\(Self.otherTag)\"], removeTags: [\"\(Self.writtenTag)\"]")

        #expect(fixture.record(of: Self.marketplaceSkillID)?.tags == [Self.writtenTag])
    }

    /// The refusal of a removal of a tag of a read-only file holds also when
    /// the facts entry has the same tag: the tags do not change.
    @Test func aTagOfAReadOnlyFileAndOfTheFactsIsRefused() async throws {
        let fixture = try Fixture(marketplaceFrontmatter: "tags: [\(Self.writtenTag)]\n")
        defer { fixture.remove() }
        try fixture.writeFacts("\(Self.marketplaceSkillID):\n  tags: [\(Self.spellingVariant), \(Self.otherTag)]\n")

        let answer = try await fixture.call("untag skill", id: Self.marketplaceSkillID, tags: [Self.writtenTag])

        #expect(answer.toolAnswerCorrection?.hasPrefix("The tag `\(Self.writtenTag)` is in the read-only file") == true)
    }

    /// The refused call leaves the facts entry as it was.
    @Test func aRefusedRemovalLeavesTheFactsEntry() async throws {
        let fixture = try Fixture(marketplaceFrontmatter: "tags: [\(Self.writtenTag)]\n")
        defer { fixture.remove() }
        try fixture.writeFacts("\(Self.marketplaceSkillID):\n  tags: [\(Self.spellingVariant), \(Self.otherTag)]\n")

        _ = try await fixture.call("untag skill", id: Self.marketplaceSkillID, tags: [Self.writtenTag])

        #expect(fixture.record(of: Self.marketplaceSkillID)?.tags == [Self.writtenTag, Self.otherTag])
    }

    /// `untag skill` of a tag that only the `metadata` map of a writable
    /// `SKILL.md` has is refused, with the text that says to move the tags.
    @Test func untagOfANestedTagIsRefused() async throws {
        let fixture = try Fixture(localFrontmatter: "metadata:\n  tags: [\(Self.writtenTag)]\n")
        defer { fixture.remove() }

        let answer = try await fixture.call("untag skill", id: Self.localID, tags: [Self.writtenTag])

        #expect(answer.toolAnswerCorrection?.hasSuffix("to the top-level key tags.") == true)
    }

    /// Tags in the `metadata` map are read, with an advisory `INVALID_TAGS`.
    @Test func aNestedTagIsReadWithAnAdvisory() async throws {
        let fixture = try Fixture(localFrontmatter: "metadata:\n  tags: [\(Self.writtenTag)]\n")
        defer { fixture.remove() }

        #expect(fixture.registry.diagnostics.map(\.code) == [.invalidTags])
    }

    /// The endpoint gives `INVALID_SKILL` for a removal of a tag of a
    /// read-only file.
    @Test func updateSkillWithRemoveTagsOfAReadOnlyFileGivesInvalidSkill() async throws {
        let fixture = try Fixture(marketplaceFrontmatter: "tags: [\(Self.writtenTag)]\n")
        defer { fixture.remove() }

        let reply = try await fixture.update(Self.marketplaceSkillID, "removeTags: [\"\(Self.writtenTag)\"]")

        #expect(reply.codes == ["INVALID_SKILL"])
    }

    /// A read-only skill in a registry with no user layer has no facts file:
    /// a tag write or an enable gives `SKILLS_UNAVAILABLE`, the shared text of
    /// rule (s2) unchanged, and then the one next step of this package.
    @Test(arguments: [
        (op: "tag skill", change: ItemFactsChange.tags),
        (op: "enable skill", change: ItemFactsChange.enabled),
    ])
    func aReadOnlySkillWithNoUserLayerGivesACorrective(op: String, change: ItemFactsChange) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let projectRoot = try HotReloadTestSupport.makeTempDirectory()
        defer { LayerFixtureSupport.removeDirectories([projectRoot]) }
        let registry = fixture.provider.makeRegistry(projectRoot: projectRoot)
        let tool = try SkillsTool.make(context: ResourceTestSupport.makeContext(registry: registry))

        let arguments =
            if case .tags = change {
                GeneratedContent(properties: ["op": op, "id": Self.marketplaceSkillID, "tags": [Self.writtenTag]])
            } else {
                GeneratedContent(properties: ["op": op, "id": Self.marketplaceSkillID])
            }
        let answer = try await tool.call(arguments: arguments)

        let coded = try #require(ToolAnswer.coded(answer))

        #expect(coded.code == "SKILLS_UNAVAILABLE")
        #expect(coded.message == CatalogItemFacts.noFactsFileText(noun: "skill", change: change))
        #expect(
            coded.correction
                == "To change the skill, use `add` with the name `\(Self.marketplaceSkillID)` in a writable layer: "
                + "that copy overrides it.")
    }

    // MARK: - The search

    /// After `tag skill`, each spelling of the tag finds the skill in the
    /// filter of the endpoint, by `TagKey`: a writable skill and a
    /// marketplace skill.
    @Test(arguments: [
        (localID, "#bug-fix"), (localID, "#BUG_FIX"), (localID, "tags:bug_fix"),
        (marketplaceSkillID, "#bug-fix"), (marketplaceSkillID, "#BUG_FIX"), (marketplaceSkillID, "tags:bug_fix"),
    ])
    func aTagFindsTheSkillInTheEndpoint(id: String, term: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.call("tag skill", id: id, tags: [Self.writtenTag])

        #expect(try await fixture.endpointIDs(filter: term) == [id])
    }

    /// After `tag skill`, `#tag` in the filter of `list skills` finds the
    /// skill: a writable skill and a marketplace skill.
    @Test(arguments: [localID, marketplaceSkillID])
    func aTagFindsTheSkillInTheList(id: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.call("tag skill", id: id, tags: [Self.writtenTag])
        let answer = try await fixture.tool.call(
            arguments: GeneratedContent(properties: ["op": "list skills", "filter": "#\(Self.spellingVariant)"]))

        #expect(SkillLineReader.ids(in: answer) == [id])
    }

    /// The effective tags join the tags of the `SKILL.md` and the tags of the
    /// facts file, each tag one time.
    @Test func theSkillFieldGivesTheEffectiveTags() async throws {
        let fixture = try Fixture(localFrontmatter: "tags: [\(Self.writtenTag)]\n")
        defer { fixture.remove() }
        try fixture.writeFacts("\(Self.localID):\n  tags: [\(Self.spellingVariant), \(Self.otherTag)]\n")

        let reply = try await fixture.run("{ skill(id: \"\(Self.localID)\") { tags } }")
        let skill = try #require(reply.data?["skill"] as? [String: Any])

        #expect(skill["tags"] as? [String] == [Self.writtenTag, Self.otherTag])
    }

    // MARK: - The facts file in the catalog

    /// An entry of the facts file whose id names no skill gives
    /// `FACTS_ORPHAN` in `list diagnostics`.
    @Test func anOrphanEntryIsInListDiagnostics() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeFacts("\(Self.orphanID):\n  tags: [\(Self.otherTag)]\n")

        let answer = try await fixture.tool.call(arguments: GeneratedContent(properties: ["op": "list diagnostics"]))

        #expect(answer.contains("FACTS_ORPHAN"))
    }

    /// An entry of the facts file whose id names no skill gives
    /// `FACTS_ORPHAN` in the `diagnostics` query.
    @Test func anOrphanEntryIsInTheDiagnosticsQuery() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.writeFacts("\(Self.orphanID):\n  tags: [\(Self.otherTag)]\n")

        let reply = try await fixture.run("{ diagnostics { items { code } } }")

        #expect(try reply.items(at: "diagnostics").compactMap { $0["code"] as? String } == ["FACTS_ORPHAN"])
    }

    /// A change of a facts entry gives a change event for the skill, also
    /// when its effective tags stay the same.
    @Test func aChangeOfAFactsEntryGivesAChangeEvent() async throws {
        let fixture = try Fixture(localFrontmatter: "tags: [\(Self.writtenTag)]\n")
        defer { fixture.remove() }
        let graph = try SkillsGraph(registry: fixture.registry)
        let start = try await GraphQLTestSupport.cursor(of: graph)

        try fixture.writeFacts("\(Self.localID):\n  tags: [\(Self.spellingVariant)]\n")
        let stream = try await graph.subscribe(
            query: "subscription { changes(after: \"\(start)\") { changed } }", variables: [:], operationName: nil,
            viewer: nil)
        var iterator = stream.makeAsyncIterator()
        let event = try GraphQLTestSupport.changeEvent(in: try #require(try await iterator.next()))

        #expect(event["changed"] as? [String] == [Self.localID])
    }

    // MARK: - Enable and disable of a marketplace skill

    /// `disable skill` of a marketplace skill turns it off.
    @Test func disableSkillOfAMarketplaceSkillTurnsItOff() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.call("disable skill", id: Self.marketplaceSkillID)

        #expect(fixture.record(of: Self.marketplaceSkillID)?.isEnabled == false)
    }

    /// `disable skill` of a marketplace skill leaves its `SKILL.md` as it
    /// was.
    @Test func disableSkillOfAMarketplaceSkillLeavesItsFileAsItWas() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = try fixture.marketplaceText()

        _ = try await fixture.call("disable skill", id: Self.marketplaceSkillID)

        #expect(try fixture.marketplaceText() == before)
    }

    /// `disable skill` of a marketplace skill takes it out of the model list.
    @Test func disableSkillOfAMarketplaceSkillTakesItOutOfTheModelList() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.call("disable skill", id: Self.marketplaceSkillID)

        #expect(!fixture.registry.metadata().contains { $0.id == Self.marketplaceSkillID })
    }

    /// `enable skill` of a marketplace skill that is off turns it on again.
    @Test func enableSkillOfAMarketplaceSkillTurnsItOnAgain() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try await fixture.call("disable skill", id: Self.marketplaceSkillID)

        _ = try await fixture.call("enable skill", id: Self.marketplaceSkillID)

        #expect(fixture.record(of: Self.marketplaceSkillID)?.isEnabled == true)
    }

    /// The `enabled` value of the facts file has no effect on a writable
    /// skill: its own `SKILL.md` decides.
    @Test func aFactsEnabledValueDoesNotTurnOffAWritableSkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        try fixture.writeFacts("\(Self.localID):\n  enabled: false\n")

        #expect(fixture.record(of: Self.localID)?.isEnabled == true)
    }

    /// The `enabled` value of the facts file of a writable skill gives the
    /// advisory `IGNORED_FACTS_ENABLED`.
    @Test func aFactsEnabledValueOfAWritableSkillGivesAnAdvisory() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        try fixture.writeFacts("\(Self.localID):\n  enabled: false\n")

        #expect(fixture.registry.diagnostics.map(\.code) == [.ignoredFactsEnabled])
    }

    // MARK: - The endpoint

    /// `addTags` of `updateSkill` gives a marketplace skill the tag.
    @Test func updateSkillWithAddTagsGivesAMarketplaceSkillTheTag() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.update(Self.marketplaceSkillID, "addTags: [\"\(Self.writtenTag)\"]")
        let skill = try #require(reply.data?["updateSkill"] as? [String: Any])

        #expect(skill["tags"] as? [String] == [Self.writtenTag])
    }

    /// `removeTags` of `updateSkill` with another spelling removes the tag of
    /// a writable skill.
    @Test func updateSkillWithRemoveTagsRemovesTheTag() async throws {
        let fixture = try Fixture(localFrontmatter: "tags: [\(Self.writtenTag), \(Self.otherTag)]\n")
        defer { fixture.remove() }

        let reply = try await fixture.update(Self.localID, "removeTags: [\"\(Self.spellingVariant)\"]")
        let skill = try #require(reply.data?["updateSkill"] as? [String: Any])

        #expect(skill["tags"] as? [String] == [Self.otherTag])
    }

    /// `enabled` of `updateSkill` turns a marketplace skill off.
    @Test func updateSkillWithEnabledTurnsAMarketplaceSkillOff() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.update(Self.marketplaceSkillID, "enabled: false")
        let skill = try #require(reply.data?["updateSkill"] as? [String: Any])

        #expect(skill["enabled"] as? Bool == false)
    }

    /// A description of a marketplace skill is not a fact: `updateSkill`
    /// gives `SKILL_READ_ONLY`.
    @Test func updateSkillWithADescriptionOfAMarketplaceSkillGivesSkillReadOnly() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.update(Self.marketplaceSkillID, "description: \"Says goodbye.\"")

        #expect(reply.codes == ["SKILL_READ_ONLY"])
    }

    /// A tag in `addTags` and, in another spelling, in `removeTags` gives
    /// `INVALID_TAGS`, the code of `TagEditError`: a writable skill and a
    /// marketplace skill.
    @Test(arguments: [localID, marketplaceSkillID])
    func aTagInBothListsIsRefused(id: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.update(
            id, "addTags: [\"\(Self.writtenTag)\"], removeTags: [\"\(Self.spellingVariant)\"]")

        #expect(reply.codes == ["INVALID_TAGS"])
    }

    /// A description and tags in one `updateSkill` change the two.
    @Test func updateSkillWithADescriptionAndTagsChangesTheTwo() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.update(
            Self.localID, "description: \"Says goodbye.\", addTags: [\"\(Self.writtenTag)\"]")

        let text = try fixture.localText()
        #expect(text.contains("Says goodbye.") && fixture.record(of: Self.localID)?.tags == [Self.writtenTag])
    }

    /// A body and tags in one `updateSkill` are one call of the shared write:
    /// the file gets the new body.
    @Test func updateSkillWithABodyAndTagsWritesTheBody() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.update(Self.localID, "body: \"New body.\", addTags: [\"\(Self.writtenTag)\"]")

        #expect(try fixture.localText().hasSuffix("---\nNew body.\n"))
    }

    /// A body and tags in one `updateSkill` give the skill the tag.
    @Test func updateSkillWithABodyAndTagsGivesTheTag() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.update(Self.localID, "body: \"New body.\", addTags: [\"\(Self.writtenTag)\"]")

        #expect(fixture.record(of: Self.localID)?.tags == [Self.writtenTag])
    }

    /// A description and tags whose new file is not valid change no file: the
    /// check of the shared write refuses before any write.
    @Test func anInvalidDescriptionWithTagsChangesNoFile() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = try fixture.localText()
        let longDescription = String(repeating: "d", count: Self.overLongDescriptionCount)

        let reply = try await fixture.update(
            Self.localID, "description: \"\(longDescription)\", addTags: [\"\(Self.writtenTag)\"]")
        let after = try fixture.localText()

        #expect(reply.codes == ["INVALID_SKILL"])
        #expect(after == before)
    }

    /// Full new content and a tag change in one `updateSkill` are refused
    /// with `INVALID_SKILL` (rule y): the content holds the key `tags`.
    @Test func contentAndTagsInOneCallAreRefused() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.update(
            Self.localID, "content: \"---\\nname: mine\\n---\\n\", addTags: [\"\(Self.writtenTag)\"]")

        #expect(reply.codes == ["INVALID_SKILL"])
    }

    /// An empty tag gives `INVALID_TAGS`.
    @Test func anEmptyTagIsRefusedByTheEndpoint() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.update(Self.localID, "addTags: [\"-\"]")

        #expect(reply.codes == ["INVALID_TAGS"])
    }

    /// An empty tag gives a corrective in the tool, and no file changes.
    @Test func anEmptyTagIsRefusedByTheTool() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = try fixture.localText()

        _ = try await fixture.call("tag skill", id: Self.localID, tags: [" "])

        #expect(try fixture.localText() == before)
    }

    /// A refused tag change changes no file.
    @Test func aTagInBothListsChangesNoFile() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = try fixture.localText()

        _ = try await fixture.update(
            Self.localID, "addTags: [\"\(Self.writtenTag)\"], removeTags: [\"\(Self.spellingVariant)\"]")

        #expect(try fixture.localText() == before)
    }

    // MARK: - The operations

    /// A call with no tag gives a corrective.
    @Test(arguments: ["tag skill", "untag skill"])
    func aCallWithNoTagGivesACorrective(op: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let answer = try await fixture.call(op, id: Self.localID, tags: [])

        #expect(answer == "The call changes nothing. Give one tag or more in `tags`.")
    }

    /// `label skill` is `tag skill`, and `unlabel skill` is `untag skill`.
    @Test func theVerbAliasesRunTheTagOperations() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.call("label skill", id: Self.localID, tags: [Self.writtenTag, Self.otherTag])
        _ = try await fixture.call("unlabel skill", id: Self.localID, tags: [Self.writtenTag])

        #expect(fixture.record(of: Self.localID)?.tags == [Self.otherTag])
    }

    /// Each operation decodes its own payload.
    @Test func theOperationsRoundTripThroughGeneratedContent() throws {
        let tags = [Self.writtenTag, Self.otherTag]

        #expect(try TagSkill(TagSkill(id: Self.localID, tags: tags).generatedContent).tags == tags)
        #expect(try UntagSkill(UntagSkill(id: Self.localID, tags: tags).generatedContent).tags == tags)
    }

    // MARK: - Fixture

    /// A marketplace layer with one skill, a user layer with one skill, a
    /// registry over them, and the tool and the endpoint over the registry.
    private struct Fixture {
        /// The root of the marketplace layer.
        let marketplaceRoot: URL

        /// The root of the user layer.
        let userRoot: URL

        /// The provider of the marketplace layer.
        let provider: FakeMarketplaceProvider

        /// The registry over the layers.
        let registry: SkillsRegistry

        /// The tool under test.
        let tool: SkillsCatalogTool

        /// The endpoint of the tool.
        private let graph: SkillsGraph

        /// Writes the skills, and makes the registry, the tool and the
        /// endpoint.
        ///
        /// - Parameters:
        ///   - localFrontmatter: More frontmatter lines of the skill of the
        ///     user layer, each ending in a newline.
        ///   - localText: The full text of the `SKILL.md` of the skill of the
        ///     user layer, in place of the default text, or `nil`.
        ///   - marketplaceFrontmatter: More frontmatter lines of the skill of
        ///     the marketplace layer, each ending in a newline.
        /// - Throws: Whatever a folder, a file write or an assembly throws.
        init(localFrontmatter: String = "", localText: String? = nil, marketplaceFrontmatter: String = "") throws {
            let skillFile = "\(SkillTagWriteTests.marketplaceSkillID)/\(SkillDiscovery.skillFileName)"
            marketplaceRoot = try MarketplaceTestSupport.makeTempDirectory(withFiles: [
                skillFile: ReloadTestSupport.skillFileContents(
                    id: SkillTagWriteTests.marketplaceSkillID, extraFrontmatter: marketplaceFrontmatter)
            ])
            userRoot = try HotReloadTestSupport.makeTempDirectory()
            _ = try LayerFixtureSupport.writeTextFile(
                localText
                    ?? ReloadTestSupport.skillFileContents(
                        id: SkillTagWriteTests.localID, extraFrontmatter: localFrontmatter),
                at: "\(SkillTagWriteTests.localID)/\(SkillDiscovery.skillFileName)", in: userRoot)
            provider = FakeMarketplaceProvider(layers: [
                MarketplaceTestSupport.makeMarketplaceLayer(
                    root: marketplaceRoot, id: SkillTagWriteTests.marketplaceID, sha: SkillTagWriteTests.marketplaceSHA)
            ])
            var stack = DotfolderStack(name: SkillsTool.toolName, workingDirectory: userRoot, environment: [:])
            stack.layers = [DotfolderStack.Layer(source: .user, root: userRoot)]
            registry = SkillsRegistry(marketplaces: provider, stack: stack, mode: .open)
            tool = try SkillsTool.make(context: ResourceTestSupport.makeContext(registry: registry))
            graph = try #require(tool.graphQLEndpoints.first as? SkillsGraph)
        }

        /// The facts file of the user layer.
        var factsFile: URL {
            CatalogItemFacts.fileURL(layerRoot: userRoot, nouns: SkillsTool.toolName)
        }

        /// The record of a skill, or `nil` when it does not load.
        ///
        /// - Parameter id: The id of the skill.
        /// - Returns: The record.
        func record(of id: String) -> SkillRecord? {
            registry.records().first { $0.id == id }
        }

        /// Calls one operation of the tool for a skill.
        ///
        /// - Parameters:
        ///   - op: The op string.
        ///   - id: The id of the skill.
        ///   - tags: The `tags` field, or `nil` for a call with no such field.
        /// - Returns: The answer.
        /// - Throws: An error of the tool.
        func call(_ op: String, id: String, tags: [String]? = nil) async throws -> String {
            var properties: [(String, any ConvertibleToGeneratedContent)] = [("op", op), ("id", id)]
            if let tags { properties.append(("tags", tags)) }
            return try await tool.call(
                arguments: GeneratedContent(properties: properties, uniquingKeysWith: { _, new in new }))
        }

        /// Runs one document on the endpoint.
        ///
        /// - Parameter document: The document.
        /// - Returns: The parsed response.
        /// - Throws: An error of the endpoint.
        func run(_ document: String) async throws -> GraphQLTestSupport.Reply {
            try await GraphQLTestSupport.reply(to: document, of: graph, viewer: nil)
        }

        /// Runs `updateSkill` of a skill.
        ///
        /// - Parameters:
        ///   - id: The id of the skill.
        ///   - fields: The other fields of the input.
        /// - Returns: The parsed response.
        /// - Throws: An error of the endpoint.
        func update(_ id: String, _ fields: String) async throws -> GraphQLTestSupport.Reply {
            try await run("mutation { updateSkill(input: { id: \"\(id)\", \(fields) }) { id enabled tags } }")
        }

        /// The ids of the page of `skills(filter:)` of the endpoint.
        ///
        /// - Parameter filter: The filter.
        /// - Returns: The ids.
        /// - Throws: An error of the endpoint.
        func endpointIDs(filter: String) async throws -> [String] {
            try await SkillToolFixture.endpointIDs(filter: filter, of: graph)
        }

        /// Writes the facts file by hand, and reloads the registry.
        ///
        /// - Parameter text: The text of the file.
        /// - Throws: Whatever the file write throws.
        func writeFacts(_ text: String) throws {
            try text.write(to: factsFile, atomically: true, encoding: .utf8)
            registry.reload()
        }

        /// The text of the `SKILL.md` of the skill of the user layer.
        ///
        /// - Returns: The text.
        /// - Throws: Whatever the read throws.
        func localText() throws -> String {
            try LayerFixtureSupport.readText(
                at: "\(SkillTagWriteTests.localID)/\(SkillDiscovery.skillFileName)", in: userRoot)
        }

        /// The text of the `SKILL.md` of the skill of the marketplace layer.
        ///
        /// - Returns: The text.
        /// - Throws: Whatever the read throws.
        func marketplaceText() throws -> String {
            try LayerFixtureSupport.readText(
                at: "\(SkillTagWriteTests.marketplaceSkillID)/\(SkillDiscovery.skillFileName)", in: marketplaceRoot)
        }

        /// Deletes the layer roots.
        func remove() {
            LayerFixtureSupport.removeDirectories([marketplaceRoot, userRoot])
        }
    }
}
