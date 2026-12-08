import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsSkills

/// The skill mutations of the `skills` GraphQL endpoint (D190): `addSkill`,
/// `updateSkill`, `trashSkill`, `restoreSkill` and `emptyTrash`, their errors, the `body` and
/// `rawDescription` fields that an editor reads, and the change event of each
/// mutation. Each mutation refuses an external client (D251).
///
/// Each test uses ``Fixture``: a registry with a defaults layer, a user layer
/// and a project layer. The defaults layer holds ``readOnlySkillID`` and the
/// user layer holds ``userSkillID``.
struct SkillsGraphMutationTests {
    // MARK: - Constants

    /// The skill of the user layer.
    private static let userSkillID = "mine"

    /// The skill that only the read-only defaults layer holds.
    private static let readOnlySkillID = "base"

    /// The id of a skill that a test adds.
    private static let newSkillID = "fresh"

    /// An id that no layer holds.
    private static let missingSkillID = "nosuchskill"

    /// An id that is not one folder name.
    private static let badSkillID = "a/b"

    /// The description of each fixture skill.
    private static let fixtureDescription = "Greets a person."

    /// The body of each fixture skill.
    private static let fixtureBody = "Say hello."

    /// A description that a mutation writes.
    private static let newDescription = "Says goodbye: politely."

    /// A body that a mutation writes.
    private static let newBody = "Say goodbye."

    /// A frontmatter line of the user skill that an update must keep.
    private static let keptFrontmatterLine = "license: MIT"

    /// The selection of a `Skill` in each mutation.
    private static let skillSelection = "{ id rawDescription body layer { name } }"

    /// The time between two trashes of one test, in seconds.
    private static let minute: TimeInterval = 60

    /// A client that is not a device of the user.
    private static let externalClient = GraphQLViewer(clientId: "external-client", trust: .external)

    /// A device of the user.
    private static let userDevice = GraphQLViewer(clientId: "user-device", trust: .userDevice)

    /// The `updateSkill` document that writes ``newBody`` into the user
    /// skill.
    private static let updateDocument =
        "mutation { updateSkill(input: { id: \"\(userSkillID)\", body: \"\(newBody)\" }) { id } }"

    /// The `trashSkill` document of the user skill.
    private static let trashDocument = "mutation { trashSkill(input: { id: \"\(userSkillID)\" }) { id } }"

    /// The `restoreSkill` document of the user skill.
    private static let restoreDocument = "mutation { restoreSkill(input: { id: \"\(userSkillID)\" }) { id } }"

    // MARK: - addSkill

    /// `addSkill` with no layer writes the skill in the user layer.
    @Test func addSkillWritesTheSkillInTheUserLayer() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.run(Self.addDocument(id: Self.newSkillID))

        #expect(fixture.skillFileExists(Self.newSkillID, in: .user))
    }

    /// `addSkill` gives the new skill.
    @Test func addSkillGivesTheNewSkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(Self.addDocument(id: Self.newSkillID))
        let skill = try #require(reply.data?["addSkill"] as? [String: Any])

        #expect(skill["rawDescription"] as? String == Self.newDescription)
    }

    /// `addSkill` writes the body that the input gives.
    @Test func addSkillWritesTheBody() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(Self.addDocument(id: Self.newSkillID))
        let skill = try #require(reply.data?["addSkill"] as? [String: Any])

        #expect((skill["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) == Self.newBody)
    }

    /// `addSkill` with the layer `PROJECT` writes the project layer.
    @Test func addSkillWithTheProjectLayerWritesTheProjectLayer() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.run(Self.addDocument(id: Self.newSkillID, layer: "PROJECT"))

        #expect(fixture.skillFileExists(Self.newSkillID, in: .project))
    }

    /// `addSkill` of an id that the layer holds gives `SKILL_EXISTS`.
    @Test func addSkillOfAnExistingSkillGivesSkillExists() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(Self.addDocument(id: Self.userSkillID))

        #expect(reply.codes == ["SKILL_EXISTS"])
    }

    /// `addSkill` of an id that is not one folder name gives `INVALID_SKILL`.
    @Test func addSkillOfABadIDGivesInvalidSkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(Self.addDocument(id: Self.badSkillID))

        #expect(reply.codes == ["INVALID_SKILL"])
    }

    /// `addSkill` with an empty description gives `INVALID_SKILL`, because
    /// the validator refuses a skill with no description.
    @Test func addSkillWithAnEmptyDescriptionGivesInvalidSkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(
            "mutation { addSkill(input: { id: \"\(Self.newSkillID)\", description: \"\" }) { id } }")

        #expect(reply.codes == ["INVALID_SKILL"])
    }

    // MARK: - updateSkill

    /// `updateSkill` changes the description of the skill.
    @Test func updateSkillChangesTheDescription() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(
            "mutation { updateSkill(input: { id: \"\(Self.userSkillID)\", description: \"\(Self.newDescription)\" }) "
                + "\(Self.skillSelection) }")
        let skill = try #require(reply.data?["updateSkill"] as? [String: Any])

        #expect(skill["rawDescription"] as? String == Self.newDescription)
    }

    /// `updateSkill` with only a description keeps the other frontmatter
    /// keys of the file.
    @Test func updateSkillKeepsTheOtherFrontmatterKeys() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.run(
            "mutation { updateSkill(input: { id: \"\(Self.userSkillID)\", description: \"\(Self.newDescription)\" }) "
                + "{ id } }")

        let text = try fixture.skillFileText(Self.userSkillID, in: .user)

        #expect(text.contains(Self.keptFrontmatterLine) && text.contains(Self.newDescription))
    }

    /// `updateSkill` with only a body changes the body of the skill.
    @Test func updateSkillChangesTheBody() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(
            "mutation { updateSkill(input: { id: \"\(Self.userSkillID)\", body: \"\(Self.newBody)\" }) "
                + "\(Self.skillSelection) }")
        let skill = try #require(reply.data?["updateSkill"] as? [String: Any])

        #expect((skill["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) == Self.newBody)
    }

    /// `updateSkill` with only a body keeps the description.
    @Test func updateSkillOfTheBodyKeepsTheDescription() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(
            "mutation { updateSkill(input: { id: \"\(Self.userSkillID)\", body: \"\(Self.newBody)\" }) "
                + "\(Self.skillSelection) }")
        let skill = try #require(reply.data?["updateSkill"] as? [String: Any])

        #expect(skill["rawDescription"] as? String == Self.fixtureDescription)
    }

    /// `updateSkill` of an id that no layer holds gives `NOT_FOUND`.
    @Test func updateSkillOfAMissingSkillGivesNotFound() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(
            "mutation { updateSkill(input: { id: \"\(Self.missingSkillID)\", body: \"x\" }) { id } }")

        #expect(reply.codes == ["NOT_FOUND"])
    }

    /// `updateSkill` of a skill that only a read-only layer holds gives
    /// `SKILL_READ_ONLY`.
    @Test func updateSkillOfAReadOnlySkillGivesSkillReadOnly() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(
            "mutation { updateSkill(input: { id: \"\(Self.readOnlySkillID)\", body: \"x\" }) { id } }")

        #expect(reply.codes == ["SKILL_READ_ONLY"])
    }

    /// `updateSkill` with a layer that does not hold the skill gives
    /// `NOT_FOUND`.
    @Test func updateSkillWithALayerThatDoesNotHoldTheSkillGivesNotFound() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(
            "mutation { updateSkill(input: { id: \"\(Self.userSkillID)\", body: \"x\", layer: PROJECT }) { id } }")

        #expect(reply.codes == ["NOT_FOUND"])
    }

    // MARK: - trashSkill

    /// `trashSkill` takes the folder of the skill out of its layer.
    @Test func trashSkillTakesTheSkillOutOfItsLayer() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.run(Self.trashDocument)

        #expect(!fixture.skillFileExists(Self.userSkillID, in: .user))
    }

    /// `removeSkill` and `deleteSkill` are aliases of `trashSkill`.
    @Test(arguments: ["removeSkill", "deleteSkill"])
    func eachAliasOfTrashSkillMovesTheSkillToTheTrash(field: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run("mutation { \(field)(input: { id: \"\(Self.userSkillID)\" }) { trashID } }")
        let skill = try #require(reply.data?[field] as? [String: Any])

        #expect(skill["trashID"] is String && !fixture.skillFileExists(Self.userSkillID, in: .user))
    }

    /// `trashSkill` gives the trashed copy, with its trash id, the time of the
    /// trash and its layer.
    @Test func trashSkillGivesTheTrashedCopy() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(
            "mutation { trashSkill(input: { id: \"\(Self.userSkillID)\" }) { id trashID trashedAt layer { name } } }")
        let skill = try #require(reply.data?["trashSkill"] as? [String: Any])

        #expect(skill["trashID"] is String && skill["trashedAt"] is String)
        #expect((skill["layer"] as? [String: Any])?["name"] as? String == "USER")
    }

    /// A live skill has no trash id and no time of a trash.
    @Test func aLiveSkillHasNoTrashIDAndNoTrashedAt() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run("{ skill(id: \"\(Self.userSkillID)\") { trashID trashedAt } }")
        let skill = try #require(reply.data?["skill"] as? [String: Any])

        #expect(skill["trashID"] is NSNull && skill["trashedAt"] is NSNull)
    }

    /// `trashSkill` of a skill that only a read-only layer holds gives
    /// `SKILL_READ_ONLY`.
    @Test func trashSkillOfAReadOnlySkillGivesSkillReadOnly() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run("mutation { trashSkill(input: { id: \"\(Self.readOnlySkillID)\" }) { id } }")

        #expect(reply.codes == ["SKILL_READ_ONLY"])
    }

    /// `trashSkill` of an id that no layer holds gives `NOT_FOUND`.
    @Test func trashSkillOfAMissingSkillGivesNotFound() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run("mutation { trashSkill(input: { id: \"\(Self.missingSkillID)\" }) { id } }")

        #expect(reply.codes == ["NOT_FOUND"])
    }

    /// `trashSkill` of a layer name that is not a layer gives `INVALID_SKILL`.
    @Test func trashSkillOfAnUnknownLayerNameGivesInvalidSkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(
            "mutation { trashSkill(input: { id: \"\(Self.userSkillID)\", layer: \"GLOBAL\" }) { id } }")

        #expect(reply.codes == ["INVALID_SKILL"])
    }

    /// `trashSkill` of the project copy gives the copy of the user layer that
    /// applies now in `uncovered`.
    @Test func trashSkillGivesTheUncoveredCopy() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try await fixture.run(Self.addDocument(id: Self.userSkillID, layer: "PROJECT"))

        let reply = try await fixture.run(
            "mutation { trashSkill(input: { id: \"\(Self.userSkillID)\" }) { uncovered { layer { name } } } }")
        let skill = try #require(reply.data?["trashSkill"] as? [String: Any])
        let uncovered = try #require(skill["uncovered"] as? [String: Any])

        #expect((uncovered["layer"] as? [String: Any])?["name"] as? String == "USER")
    }

    /// `trashSkill` of the only copy gives no `uncovered` skill.
    @Test func trashSkillOfTheOnlyCopyGivesNoUncoveredCopy() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(
            "mutation { trashSkill(input: { id: \"\(Self.userSkillID)\" }) { uncovered { id } } }")
        let skill = try #require(reply.data?["trashSkill"] as? [String: Any])

        #expect(skill["uncovered"] is NSNull)
    }

    /// `skills` with no filter does not give a trashed copy.
    @Test func skillsWithNoFilterDoesNotGiveTheTrashedCopy() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try await fixture.run(Self.trashDocument)

        let reply = try await fixture.run("{ skills { items { id } } }")
        let page = try #require(reply.data?["skills"] as? [String: Any])
        let items = try #require(page["items"] as? [[String: Any]])

        #expect(!items.contains { $0["id"] as? String == Self.userSkillID })
    }

    /// `skills` with the filter `is:trashed` gives the trashed copies newest
    /// first.
    @Test func skillsWithIsTrashedGivesTheNewestCopyFirst() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let writer = SkillWriter(registry: fixture.registry)
        let start = Date()
        let older = try #require(
            ResourceTestSupport.successResult(of: try writer.trash(name: Self.userSkillID, layer: .user, at: start)))
        _ = try await fixture.run(Self.addDocument(id: Self.userSkillID))
        let newer = try #require(
            ResourceTestSupport.successResult(
                of: try writer.trash(name: Self.userSkillID, layer: .user, at: start.addingTimeInterval(Self.minute))))

        let reply = try await fixture.run(#"{ skills(filter: "is:trashed") { items { trashID } } }"#)
        let page = try #require(reply.data?["skills"] as? [String: Any])
        let items = try #require(page["items"] as? [[String: Any]])

        #expect(items.compactMap { $0["trashID"] as? String } == [newer.trashed.trashID, older.trashed.trashID])
    }

    /// `skills` with the filter `is:trashed` gives the trashed copy.
    @Test func skillsWithIsTrashedGivesTheTrashedCopy() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try await fixture.run(Self.trashDocument)

        let reply = try await fixture.run(#"{ skills(filter: "is:trashed") { items { id trashID } } }"#)
        let page = try #require(reply.data?["skills"] as? [String: Any])
        let items = try #require(page["items"] as? [[String: Any]])

        #expect(items.compactMap { $0["id"] as? String } == [Self.userSkillID] && items.first?["trashID"] is String)
    }

    // MARK: - restoreSkill

    /// `restoreSkill` puts the skill back in its layer.
    @Test func restoreSkillPutsTheSkillBack() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try await fixture.run(Self.trashDocument)

        let reply = try await fixture.run(Self.restoreDocument)

        #expect(reply.codes.isEmpty && fixture.skillFileExists(Self.userSkillID, in: .user))
    }

    /// `restoreSkill` of a skill that a writable layer holds live gives
    /// `SKILL_EXISTS`.
    @Test func restoreSkillOfALiveSkillGivesSkillExists() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try await fixture.run(Self.trashDocument)
        _ = try await fixture.run(Self.addDocument(id: Self.userSkillID))

        let reply = try await fixture.run(Self.restoreDocument)

        #expect(reply.codes == ["SKILL_EXISTS"])
    }

    /// `restoreSkill` of an id that the Trash does not hold gives `NOT_FOUND`.
    @Test func restoreSkillOfAnIDThatTheTrashDoesNotHoldGivesNotFound() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(Self.restoreDocument)

        #expect(reply.codes == ["NOT_FOUND"])
    }

    // MARK: - emptyTrash

    /// `emptyTrash` gives the count and the ids of the deleted copies.
    @Test func emptyTrashGivesTheCountAndTheIDs() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try await fixture.run(Self.trashDocument)

        let reply = try await fixture.run("mutation { emptyTrash(input: {}) { count ids } }")
        let payload = try #require(reply.data?["emptyTrash"] as? [String: Any])

        #expect(payload["count"] as? Int == 1 && payload["ids"] as? [String] == [Self.userSkillID])
    }

    /// `emptyTrash` of one id that the Trash holds and one id that it does not
    /// hold deletes the one copy and names the other id.
    @Test func emptyTrashNamesTheIDThatSelectsNoCopy() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try await fixture.run(Self.trashDocument)

        let reply = try await fixture.run(
            "mutation { emptyTrash(input: { ids: [\"\(Self.userSkillID)\", \"\(Self.missingSkillID)\"] }) "
                + "{ count missingIDs } }")
        let payload = try #require(reply.data?["emptyTrash"] as? [String: Any])

        #expect(payload["count"] as? Int == 1 && payload["missingIDs"] as? [String] == [Self.missingSkillID])
    }

    /// `emptyTrash` of an id that the Trash does not hold gives `NOT_FOUND`.
    @Test func emptyTrashOfAnIDThatTheTrashDoesNotHoldGivesNotFound() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(
            "mutation { emptyTrash(input: { ids: [\"\(Self.missingSkillID)\"] }) { count } }")

        #expect(reply.codes == ["NOT_FOUND"])
    }

    /// `emptyTrash` with the empty input deletes each trashed copy.
    @Test func emptyTrashWithTheEmptyInputDeletesEachTrashedCopy() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try await fixture.run(Self.trashDocument)

        let reply = try await fixture.run("mutation { emptyTrash(input: {}) { count } }")

        #expect((reply.data?["emptyTrash"] as? [String: Any])?["count"] as? Int == 1)
    }

    /// `restoreSkill` puts the copy of the project layer back while the user
    /// layer holds the skill live: only the layer of the copy refuses it.
    @Test func restoreSkillIsNotRefusedByALiveCopyOfAnotherLayer() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try await fixture.run(Self.addDocument(id: Self.userSkillID, layer: "PROJECT"))
        _ = try await fixture.run(
            "mutation { trashSkill(input: { id: \"\(Self.userSkillID)\", layer: \"PROJECT\" }) { id } }")

        let reply = try await fixture.run(Self.restoreDocument)

        #expect(reply.codes.isEmpty && fixture.skillFileExists(Self.userSkillID, in: .project))
    }

    /// An external client cannot empty the Trash.
    @Test func emptyTrashRefusesAnExternalClient() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run("mutation { emptyTrash(input: {}) { count } }", viewer: Self.externalClient)

        #expect(reply.codes == ["EXTERNAL_CLIENT_READ_ONLY"])
    }

    // MARK: - The layer

    /// `Skill.layer` gives the kind and the root of the layer that gives the
    /// skill.
    @Test func skillGivesItsLayer() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run("{ skill(id: \"\(Self.userSkillID)\") { layer { name root } } }")
        let skill = try #require(reply.data?["skill"] as? [String: Any])
        let layer = try #require(skill["layer"] as? [String: Any])

        #expect(layer["name"] as? String == "USER")
        #expect(layer["root"] as? String == fixture.directories[1].path)
    }

    /// A mutation that names a read-only layer gives `SKILL_READ_ONLY`.
    @Test(
        arguments: [
            "addSkill(input: { id: \"fresh\", description: \"New.\", layer: %@ }) { id }",
            "updateSkill(input: { id: \"base\", body: \"x\", layer: %@ }) { id }",
            "trashSkill(input: { id: \"base\", layer: \"%@\" }) { id }",
        ], ["DEFAULTS", "MARKETPLACE"])
    func aMutationOfAReadOnlyLayerGivesSkillReadOnly(field: String, layer: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run("mutation { \(field.replacingOccurrences(of: "%@", with: layer)) }")

        #expect(reply.codes == ["SKILL_READ_ONLY"])
    }

    /// `updateSkill` and `trashSkill` with no layer write the highest
    /// writable layer that holds the skill. `skill` then gives the copy that
    /// applies after the trash.
    @Test func aWriteWithNoLayerChangesTheHighestWritableLayer() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try await fixture.run(Self.addDocument(id: Self.userSkillID, layer: "PROJECT"))

        _ = try await fixture.run(
            "mutation { updateSkill(input: { id: \"\(Self.userSkillID)\", body: \"Changed.\" }) { id } }")
        let projectText = try fixture.skillFileText(Self.userSkillID, in: .project)
        let userText = try fixture.skillFileText(Self.userSkillID, in: .user)
        let reply = try await fixture.run(
            "mutation { trashSkill(input: { id: \"\(Self.userSkillID)\" }) { layer { name } } }")
        let trashed = try #require(reply.data?["trashSkill"] as? [String: Any])
        let remaining = try await fixture.run("{ skill(id: \"\(Self.userSkillID)\") { layer { name } } }")
        let live = try #require(remaining.data?["skill"] as? [String: Any])

        #expect(projectText.contains("Changed.") && !userText.contains("Changed."))
        #expect((trashed["layer"] as? [String: Any])?["name"] as? String == "PROJECT")
        #expect((live["layer"] as? [String: Any])?["name"] as? String == "USER")
    }

    // MARK: - The external client

    /// An external client cannot add a skill: `addSkill` gives
    /// `EXTERNAL_CLIENT_READ_ONLY`.
    @Test func addSkillRefusesAnExternalClient() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(Self.addDocument(id: Self.newSkillID), viewer: Self.externalClient)

        #expect(reply.codes == ["EXTERNAL_CLIENT_READ_ONLY"])
    }

    /// `addSkill` of an external client writes no file.
    @Test func addSkillOfAnExternalClientWritesNoFile() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.run(Self.addDocument(id: Self.newSkillID), viewer: Self.externalClient)

        #expect(!fixture.skillFileExists(Self.newSkillID, in: .user))
    }

    /// An external client cannot change a skill: `updateSkill` gives
    /// `EXTERNAL_CLIENT_READ_ONLY`.
    @Test func updateSkillRefusesAnExternalClient() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(Self.updateDocument, viewer: Self.externalClient)

        #expect(reply.codes == ["EXTERNAL_CLIENT_READ_ONLY"])
    }

    /// `updateSkill` of an external client does not change the file.
    @Test func updateSkillOfAnExternalClientKeepsTheFile() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.run(Self.updateDocument, viewer: Self.externalClient)

        #expect(try !fixture.skillFileText(Self.userSkillID, in: .user).contains(Self.newBody))
    }

    /// An external client cannot trash a skill: `trashSkill` gives
    /// `EXTERNAL_CLIENT_READ_ONLY`.
    @Test func trashSkillRefusesAnExternalClient() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(Self.trashDocument, viewer: Self.externalClient)

        #expect(reply.codes == ["EXTERNAL_CLIENT_READ_ONLY"])
    }

    /// `trashSkill` of an external client keeps the skill.
    @Test func trashSkillOfAnExternalClientKeepsTheSkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.run(Self.trashDocument, viewer: Self.externalClient)

        #expect(fixture.skillFileExists(Self.userSkillID, in: .user))
    }

    /// An external client gets the refusal before the endpoint reads the
    /// input: a missing skill gives `EXTERNAL_CLIENT_READ_ONLY`, not
    /// `NOT_FOUND`.
    @Test func theRefusalComesBeforeTheReadOfTheInput() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(
            "mutation { trashSkill(input: { id: \"\(Self.missingSkillID)\" }) { id } }", viewer: Self.externalClient)

        #expect(reply.codes == ["EXTERNAL_CLIENT_READ_ONLY"])
    }

    /// An external client can read the skills.
    @Test func anExternalClientCanReadTheSkills() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run("{ skill(id: \"\(Self.userSkillID)\") { id } }", viewer: Self.externalClient)

        #expect(reply.codes.isEmpty && reply.data?["skill"] != nil)
    }

    /// A device of the user can add a skill.
    @Test func aUserDeviceCanAddASkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.run(Self.addDocument(id: Self.newSkillID), viewer: Self.userDevice)

        #expect(fixture.skillFileExists(Self.newSkillID, in: .user))
    }

    /// A device of the user can change a skill.
    @Test func aUserDeviceCanChangeASkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.run(Self.updateDocument, viewer: Self.userDevice)

        #expect(try fixture.skillFileText(Self.userSkillID, in: .user).contains(Self.newBody))
    }

    /// A device of the user can move a skill to the Trash.
    @Test func aUserDeviceCanTrashASkill() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.run(Self.trashDocument, viewer: Self.userDevice)

        #expect(!fixture.skillFileExists(Self.userSkillID, in: .user))
    }

    // MARK: - Query fields and change events

    /// `skill(id:)` gives the body of the `SKILL.md`, not rendered.
    @Test func skillGivesTheBody() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run("{ skill(id: \"\(Self.userSkillID)\") { body } }")
        let skill = try #require(reply.data?["skill"] as? [String: Any])

        #expect((skill["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) == Self.fixtureBody)
    }

    /// A mutation gives one change event with the id of the skill.
    @Test func addSkillGivesAChangeEvent() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let start = try await GraphQLTestSupport.cursor(of: fixture.graph)

        _ = try await fixture.run(Self.addDocument(id: Self.newSkillID))
        let stream = try await fixture.graph.subscribe(
            query: "subscription { changes(after: \"\(start)\") { added } }", variables: [:], operationName: nil,
            viewer: nil)
        var iterator = stream.makeAsyncIterator()
        let event = try GraphQLTestSupport.changeEvent(in: try #require(try await iterator.next()))

        #expect(event["added"] as? [String] == [Self.newSkillID])
    }

    // MARK: - The full text of a file

    /// The full text of a valid skill file of `id`, as a GraphQL string.
    ///
    /// - Parameter id: The id of the skill.
    /// - Returns: The text, with `\\n` for each newline.
    private static func contentLiteral(id: String) -> String {
        "---\\nname: \(id)\\ndescription: Full text.\\n---\\n\(newBody)\\n"
    }

    /// `addSkill` with `content` writes that text as the skill file.
    @Test func addSkillWithContentWritesTheFullText() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let content = Self.contentLiteral(id: Self.newSkillID)

        _ = try await fixture.run(
            "mutation { addSkill(input: { id: \"\(Self.newSkillID)\", content: \"\(content)\" }) { id } }")

        let text = try fixture.skillFileText(Self.newSkillID, in: .user)
        #expect(text == content.replacingOccurrences(of: "\\n", with: "\n"))
    }

    /// `updateSkill` with `content` replaces the whole skill file.
    @Test func updateSkillWithContentWritesTheFullText() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let content = Self.contentLiteral(id: Self.userSkillID)

        _ = try await fixture.run(
            "mutation { updateSkill(input: { id: \"\(Self.userSkillID)\", content: \"\(content)\" }) { id } }")

        #expect(!(try fixture.skillFileText(Self.userSkillID, in: .user)).contains(Self.keptFrontmatterLine))
    }

    /// `updateSkill` with `path` writes another file of the skill folder.
    @Test func updateSkillWithAPathWritesThatFile() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        _ = try await fixture.run(
            "mutation { updateSkill(input: { id: \"\(Self.userSkillID)\", path: \"references/a.md\", "
                + "content: \"Notes.\" }) { id } }")

        let file = fixture.directories[1].appendingPathComponent("\(Self.userSkillID)/references/a.md")
        #expect(try String(contentsOf: file, encoding: .utf8) == "Notes.")
    }

    /// `updateSkill` with no field to change writes nothing and gives the
    /// skill.
    @Test func updateSkillWithNoFieldGivesTheSkillAsItIs() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = try fixture.skillFileText(Self.userSkillID, in: .user)

        let reply = try await fixture.run("mutation { updateSkill(input: { id: \"\(Self.userSkillID)\" }) { id } }")

        #expect((reply.data?["updateSkill"] as? [String: Any])?["id"] as? String == Self.userSkillID)
        #expect(try fixture.skillFileText(Self.userSkillID, in: .user) == before)
    }

    /// Fields that do not agree, and a path that leaves the skill folder,
    /// give `INVALID_SKILL` and write nothing.
    @Test(arguments: [
        "content: \"Text.\", body: \"Text.\"", "content: \"Text.\", enabled: false",
        "path: \"a.md\", body: \"Text.\"", "path: \"a.md\"", "path: \"../a.md\", content: \"Text.\"",
    ])
    func updateSkillWithBadFieldsGivesInvalidSkill(fields: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = try fixture.skillFileText(Self.userSkillID, in: .user)

        let reply = try await fixture.run(
            "mutation { updateSkill(input: { id: \"\(Self.userSkillID)\", \(fields) }) { id } }")

        #expect(reply.codes == ["INVALID_SKILL"])
        #expect(try fixture.skillFileText(Self.userSkillID, in: .user) == before)
        #expect(!FileManager.default.fileExists(atPath: fixture.directories[1].appendingPathComponent("a.md").path))
    }

    /// `addSkill` with no description and no content, or with the two, gives
    /// `INVALID_SKILL`.
    @Test(arguments: ["body: \"Text.\"", "description: \"Text.\", content: \"Text.\""])
    func addSkillWithBadFieldsGivesInvalidSkill(fields: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        let reply = try await fixture.run(
            "mutation { addSkill(input: { id: \"\(Self.newSkillID)\", \(fields) }) { id } }")

        #expect(reply.codes == ["INVALID_SKILL"])
        #expect(!fixture.skillFileExists(Self.newSkillID, in: .user))
    }

    // MARK: - Fixtures

    /// The `addSkill` document for `id`, with the shared description and
    /// body.
    ///
    /// - Parameters:
    ///   - id: The id of the new skill.
    ///   - layer: The GraphQL name of the layer, or `nil` for no layer.
    /// - Returns: The document.
    private static func addDocument(id: String, layer: String? = nil) -> String {
        let layerField = layer.map { ", layer: \($0)" } ?? ""
        return "mutation { addSkill(input: { id: \"\(id)\", description: \"\(newDescription)\", "
            + "body: \"\(newBody)\"\(layerField) }) \(skillSelection) }"
    }

    /// A registry with a defaults, a user and a project layer, and the
    /// endpoint over it.
    private struct Fixture {
        /// The source of each layer, lowest precedence first.
        let sources: [DotfolderStack.Source] = [.defaults, .user, .project]

        /// The root of each layer, in the order of ``sources``.
        let directories: [URL]

        /// The registry under the endpoint.
        let registry: SkillsRegistry

        /// The endpoint under test.
        let graph: SkillsGraph

        /// Writes the fixture skills and builds the endpoint.
        ///
        /// - Throws: Whatever a folder, a file write or the schema builder
        ///   throws.
        init() throws {
            directories = try LayerFixtureSupport.makeLayerDirectories(count: sources.count)
            try Self.writeSkill(id: SkillsGraphMutationTests.readOnlySkillID, extraFrontmatter: "", in: directories[0])
            try Self.writeSkill(
                id: SkillsGraphMutationTests.userSkillID,
                extraFrontmatter: "\(SkillsGraphMutationTests.keptFrontmatterLine)\n", in: directories[1])
            registry = SkillsRegistry(
                layers: zip(sources, directories).map { DotfolderStack.Layer(source: $0, root: $1) }, mode: .open)
            graph = try SkillsGraph(registry: registry)
        }

        /// Runs one document.
        ///
        /// - Parameters:
        ///   - query: The document.
        ///   - viewer: The client that makes the call. The default is `nil`:
        ///     the agent, which has no viewer.
        /// - Returns: The parsed response.
        /// - Throws: An error of the endpoint, or of the parse.
        func run(_ query: String, viewer: GraphQLViewer? = nil) async throws -> GraphQLTestSupport.Reply {
            try await GraphQLTestSupport.reply(to: query, of: graph, viewer: viewer)
        }

        /// Whether the layer of `source` holds the skill file of `id`.
        ///
        /// - Parameters:
        ///   - id: The id of the skill.
        ///   - source: The source of the layer.
        /// - Returns: `true` when the file exists.
        func skillFileExists(_ id: String, in source: DotfolderStack.Source) -> Bool {
            FileManager.default.fileExists(atPath: skillFile(id, in: source).path)
        }

        /// The text of the skill file of `id` in the layer of `source`.
        ///
        /// - Parameters:
        ///   - id: The id of the skill.
        ///   - source: The source of the layer.
        /// - Returns: The text.
        /// - Throws: Whatever the read throws.
        func skillFileText(_ id: String, in source: DotfolderStack.Source) throws -> String {
            try String(contentsOf: skillFile(id, in: source), encoding: .utf8)
        }

        /// Deletes the layer roots.
        func remove() {
            LayerFixtureSupport.removeDirectories(directories)
        }

        /// The skill file of `id` in the layer of `source`.
        ///
        /// - Parameters:
        ///   - id: The id of the skill.
        ///   - source: The source of the layer.
        /// - Returns: The URL of the file.
        private func skillFile(_ id: String, in source: DotfolderStack.Source) -> URL {
            let index = sources.firstIndex(of: source) ?? sources.startIndex
            return directories[index].appendingPathComponent(id).appendingPathComponent(SkillDiscovery.skillFileName)
        }

        /// Writes one fixture skill with the shared description and body.
        ///
        /// - Parameters:
        ///   - id: The skill id.
        ///   - extraFrontmatter: More frontmatter lines, each ending in a
        ///     newline.
        ///   - directory: The layer root.
        /// - Throws: Whatever the folder or the file write throws.
        private static func writeSkill(id: String, extraFrontmatter: String, in directory: URL) throws {
            let text =
                "---\nname: \(id)\ndescription: \(SkillsGraphMutationTests.fixtureDescription)\n\(extraFrontmatter)---\n"
                + "\(SkillsGraphMutationTests.fixtureBody)\n"
            _ = try LayerFixtureSupport.writeTextFile(text, at: "\(id)/\(SkillDiscovery.skillFileName)", in: directory)
        }
    }
}
