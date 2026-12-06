import Foundation
import Testing

@testable import FoundationModelsSkills

/// Tests for the cut of a `read resource` result to the context of the model:
/// the host gives the room as `ToolContext.modelTextBudget`, and the mark of
/// the cut tells the model how to read the rest.
struct ReadResourceBudgetTests {
    /// The id of the skill of each case.
    private static let skillID = "reader"

    /// The resource file of each case.
    private static let fileName = "lines.txt"

    /// The lines of the file with many lines.
    private static let manyLines = (1...40).map { "line \($0) of the \"file\"" }

    /// A room, in tokens, that holds a part of ``manyLines``. The counter of
    /// the cases counts one token for each character.
    private static let smallRoom = 400

    /// A caller that reads from the `start` of each mark gets each line one
    /// time, and no result is larger than the room.
    @Test func theMarksGiveEachLineOfTheFileAndEachResultFits() async throws {
        var start = 1
        var read: [String] = []
        while start <= Self.manyLines.count {
            let result = try await Self.read(Self.manyLines, start: start, room: Self.smallRoom)
            #expect(try BudgetedCall.encodedCount(of: result) <= Self.smallRoom)
            #expect(result.totalLines == Self.manyLines.count)
            try #require(result.end >= start, "each call must give a minimum of one full line")
            read += result.content.components(separatedBy: "\n").prefix(result.end - start + 1)
            if result.end < Self.manyLines.count {
                #expect(result.content.hasSuffix("call `read resource` again with start \(result.end + 1).]"))
            }
            start = result.end + 1
        }
        #expect(read == Self.manyLines)
    }

    /// A line that is larger than the room cannot be read to its end: the mark
    /// says so, and names the next line.
    @Test func aLineLargerThanTheRoomGivesItsStartAndTheNextLine() async throws {
        let lines = [String(repeating: "x", count: Self.smallRoom), "last"]

        let result = try await Self.read(lines, start: 1, room: Self.smallRoom)

        #expect(result.end == 0)
        #expect(result.content.hasPrefix("x"))
        #expect(result.content.contains("Line 1 does not fit in your context"))
        #expect(result.content.hasSuffix("call `read resource` again with start 2.]"))
        #expect(try BudgetedCall.encodedCount(of: result) <= Self.smallRoom)
    }

    /// A file that fits, and a room that the host does not know, give no cut.
    @Test(arguments: [100_000, nil])
    func aResultThatFitsHasNoMark(room: Int?) async throws {
        let result = try await Self.read(Self.manyLines, start: 1, room: room)

        #expect(result.content == Self.manyLines.joined(separator: "\n"))
        #expect(result.end == Self.manyLines.count)
    }

    // MARK: - Helpers

    /// Reads a file of `lines` in a call with a budget.
    ///
    /// - Parameters:
    ///   - lines: The lines of the file.
    ///   - start: The first line to read.
    ///   - room: The free tokens of the context, or `nil` when the host does
    ///     not know them.
    /// - Returns: The result.
    /// - Throws: The error of a file write or of the operation.
    private static func read(_ lines: [String], start: Int, room: Int?) async throws -> ReadResourceResult {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let skillDirectory = try ResourceTestSupport.writeMinimalSkillFile(id: skillID, in: root)
        try lines.joined(separator: "\n").write(
            to: skillDirectory.appendingPathComponent(fileName), atomically: true, encoding: .utf8)
        let context = try ResourceTestSupport.makeContext(roots: [root])
        let output = try await BudgetedCall.run(op: ReadResource.opString, room: room) {
            try await ReadResource(id: skillID, path: fileName, start: start).execute(in: context)
        }
        return try #require(ResourceTestSupport.successResult(of: output))
    }
}
