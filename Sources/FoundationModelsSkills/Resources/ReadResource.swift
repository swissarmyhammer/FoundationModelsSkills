import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// The outcome of a `read resource` operation: either the sliced content,
/// the binary result, or a corrective message.
///
/// An unknown/stale/model-hidden `id`, a path confinement violation, or an
/// unreadable file are the conditions `ReadResource.execute(in:)` fails
/// correctively on. A file that is not UTF-8 text is not a failure: it gives the binary
/// result.
public typealias ReadResourceOutput = CorrectiveOutcome<ReadResourceResult>

/// Returns one skill resource file's content verbatim, sliced by line
///.
///
/// Never renders: no `$args` substitution, no shell injection, no Stencil --
/// resources are read exactly as they sit on disk.
///
/// **Paging semantics.** With no `start` and no `end`, the call gives the
/// whole file. The operation has no limit of its own on the lines or on the
/// bytes of the content. The context of the model owns the limit, and the host
/// gives it with the call as `ToolContext.modelTextBudget`. When the JSON of
/// the result does not fit, `ModelText.fitted` cuts the content. The mark at
/// the end of the cut content gives the `start` of the next call, and `end`
/// reports the last line that the content gives in full, so the caller
/// continues from `end + 1`. With no budget there is no cut.
///
/// The file is streamed in parts, and the operation holds only the lines of
/// the window. `totalLines` is always the exact line count of the whole file
/// -- every call scans the file to its end. A line is a run of bytes ended by
/// `\n` (0x0A); a trailing newline does not add an empty final line, the same
/// rule as in the output of `RunScript`.
///
/// **Binary files.** A file that is not valid UTF-8 text is binary. The read
/// of a binary file is a success: the result gives `binary == true`, the
/// absolute path of the winning copy, and the byte size that the combined
/// view gives. It does not give the bytes. The model can give the absolute
/// path to a different tool, or to `read resource` again, which then gives the
/// same result. The scan stops at the first byte that is not valid UTF-8, thus
/// the operation never loads the whole binary file.
public struct ReadResource: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: the sliced content, the binary result, or a
    /// corrective message.
    public typealias Output = ReadResourceOutput

    /// The skill id owning the resource.
    public var id: String

    /// The resource's path, relative to the skill directory, or an absolute
    /// path in a layer directory of the skill.
    public var path: String

    /// The first line to return (1-based); `nil` defaults to `1`.
    public var start: Int?

    /// The last line to return; `nil` defaults to the last line of the file.
    public var end: Int?

    /// Creates a `ReadResource` operation by directly assigning its
    /// parameters, bypassing `GeneratedContent` decoding.
    ///
    /// - Parameters:
    ///   - id: The skill id owning the resource.
    ///   - path: The resource's path, relative to the skill directory, or an
    ///     absolute path in a layer directory of the skill.
    ///   - start: The first line to return; `nil` defaults to `1`.
    ///   - end: The last line to return; `nil` defaults to the last line of
    ///     the file.
    public init(id: String, path: String, start: Int? = nil, end: Int? = nil) {
        self.id = id
        self.path = path
        self.start = start
        self.end = end
    }

    /// The action this operation performs: `"read"`.
    public static let verb = "read"

    /// The resource this operation acts on: `"resource"`.
    public static let noun = resourceOperationNoun

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "Read a file of a skill. Give the path relative to the skill directory, "
        + "as the `\(UseSkill.opString)` answer lists it. "
        + "A binary file gives its absolute path and its size, not its content."

    /// A call changes nothing that the user, another session or a later call
    /// can see.
    public static let isReadOnly = true

    /// This operation's parameters, as the resolver and schema fusion need
    /// them: `id`/`path` (required), `start`/`end` (optional).
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(
            name: idKey, type: .string, required: true, description: SharedParameterText.id,
            aliases: NounAliasTable.skillAliases(ofParameter: idKey)),
        ParamMeta(
            name: pathKey, type: .string, required: true,
            description: ResourcePathRules.pathParameterDescription,
            aliases: NounAliasTable.skillAliases(ofParameter: pathKey)),
        ParamMeta(
            name: startKey, type: .integer, required: false,
            description: "The first line to return (1-based). Defaults to 1."),
        ParamMeta(
            name: endKey, type: .integer, required: false,
            description:
                "The last line to return. Defaults to the last line of the file. When the text does not fit in "
                + "your context, the content ends with a mark that tells you how to read the rest, "
                + "and the result's end is the last full line."
        ),
    ]

    /// The `GeneratedContent` property name for `id`.
    private static let idKey = "id"

    /// The `GeneratedContent` property name for `path`.
    private static let pathKey = "path"

    /// The `GeneratedContent` property name for `start`.
    private static let startKey = "start"

    /// The `GeneratedContent` property name for `end`.
    private static let endKey = "end"

    /// Decodes a `ReadResource` from a resolved `GeneratedContent` payload.
    ///
    /// - Parameter content: The payload to decode, already resolved to this
    ///   operation's canonical parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   missing or mistyped `id`/`path`.
    public init(_ content: GeneratedContent) throws {
        id = try content.value(String.self, forProperty: Self.idKey)
        path = try content.value(String.self, forProperty: Self.pathKey)
        start = try content.value(Int?.self, forProperty: Self.startKey)
        end = try content.value(Int?.self, forProperty: Self.endKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`, e.g. for
    /// the CLI driver's round trip back to the model-facing payload shape.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(
            required: [(Self.idKey, id), (Self.pathKey, path)],
            optional: [(Self.startKey, start), (Self.endKey, end)])
    }

    /// The number of bytes one streaming read pulls from the file at a
    /// time. It cuts nothing: the scan joins the parts. 64 KiB is the size of
    /// one read of the `ProcessRunner` of Extras too.
    private static let readChunkByteSize = 65_536

    /// Reads `path` of the combined view of `id`, or returns a corrective
    /// message.
    ///
    /// The unit of override is the file, thus the bytes come from the overlay
    /// of the layer directories of the skill: a file that only a
    /// lower layer holds is read, and the copy of the highest layer that holds
    /// the path wins.
    ///
    /// `path` can be absolute, for example the absolute path that an earlier
    /// operation gave the model.
    /// `ResourceIDLookup.withResolvedPath(_:id:context:whenResolved:)` then
    /// gives the path relative to a layer directory of the skill, and the
    /// read and the result use that relative path. An absolute path that no
    /// layer directory of the skill holds is denied.
    ///
    /// - Parameter context: The shared context supplying the model-visible
    ///   registry.
    /// - Returns: `.success(_:)` carrying the sliced content, or the binary
    ///   result for a file that is not UTF-8 text; `.corrective(_:)` for an
    ///   unusable id, a confinement violation, or an unreadable file.
    /// - Throws: The error of the token counter of the host, which makes the
    ///   content fit in the context of the model.
    public func execute(in context: SkillsToolContext) async throws -> ReadResourceOutput {
        let output = await ResourceIDLookup.withResolvedPath(path, id: id, context: context) { relativePath, overlay in
            read(relativePath, in: overlay)
        }
        guard case .success(let result) = output, !result.binary else { return output }
        return .success(try await Self.fitted(result, in: ToolContext.current?.modelTextBudget))
    }

    /// Makes `result` fit in the budget of the call.
    ///
    /// - Parameters:
    ///   - result: The result with the full window.
    ///   - budget: The budget of the call, or `nil` for no cut.
    /// - Returns: `result` when it fits. Otherwise the result with the start
    ///   of the content and the mark of the cut, and with `end` at the last
    ///   line that the content gives in full.
    /// - Throws: The error of the token counter of the host.
    private static func fitted(
        _ result: ReadResourceResult, in budget: ModelTextBudget?
    ) async throws -> ReadResourceResult {
        guard let budget else { return result }
        let encodedBudget = budget.counting { content in result.replacing(content: content, end: result.end) }
        let fitted = try await ModelText.fitted(result.content, in: encodedBudget) { offset in
            restSentence(of: result, firstLine: result.start + fullLineCount(in: result.content, before: offset))
        }
        guard fitted.isCut else { return result }
        let lineCount = fullLineCount(in: result.content, before: fitted.end)
        return result.replacing(content: fitted.text, end: result.start + lineCount - 1)
    }

    /// Counts the lines that the start of `content` gives in full.
    ///
    /// - Parameters:
    ///   - content: The lines of the window, joined with line breaks.
    ///   - offset: Where the start ends, in UTF-16 units.
    /// - Returns: The number of full lines. A line that the cut divides does
    ///   not count.
    private static func fullLineCount(in content: String, before offset: Int) -> Int {
        let end = String.Index(utf16Offset: offset, in: content)
        let brokenLines = content.utf16[..<end].count { $0 == lineBreakUnit }
        let endsAtLineBreak = offset > 0 && end < content.endIndex && content.utf16[end] == lineBreakUnit
        return brokenLines + (endsAtLineBreak ? 1 : 0)
    }

    /// The UTF-16 unit of a line break.
    private static let lineBreakUnit = "\n".utf16.first

    /// Gives the sentence of the mark that tells the model how to read the
    /// rest of the window.
    ///
    /// - Parameters:
    ///   - result: The result with the full window.
    ///   - firstLine: The first line that the content does not give in full.
    /// - Returns: The sentence. When not even the first line of the window
    ///   fits, the same call gives the same cut. Thus the sentence says so,
    ///   and names the next line when there is one.
    private static func restSentence(of result: ReadResourceResult, firstLine: Int) -> String {
        guard firstLine == result.start else {
            return "To read the rest, call `\(opString)` again with \(startKey) \(firstLine)."
        }
        let tooLong = "Line \(firstLine) does not fit in your context, and `\(opString)` cannot start inside a line."
        guard firstLine < result.totalLines else { return tooLong }
        return tooLong + " To read the lines after it, call `\(opString)` again with \(startKey) \(firstLine + 1)."
    }

    /// Reads the window of the winning copy of `relativePath`, or returns a
    /// corrective message.
    ///
    /// - Parameters:
    ///   - relativePath: The path of the resource, relative to a layer
    ///     directory of the skill. The result and each corrective message
    ///     name it.
    ///   - overlay: The combined view of the layer directories of the skill.
    /// - Returns: `.success(_:)` carrying the sliced content, or the binary
    ///   result for a file that is not UTF-8 text; `.corrective(_:)` for a
    ///   confinement violation or an unreadable file.
    internal func read(_ relativePath: String, in overlay: SkillOverlay) -> ReadResourceOutput {
        guard let winningCopy = overlay.resolve(relativePath) else {
            return .corrective(Self.unresolvedMessage(path: relativePath, in: overlay))
        }
        guard let statedSize = overlay.size(of: relativePath) else {
            return .corrective(Self.unreadableMessage(path: relativePath))
        }
        let window = LineWindow(start: start, end: end)
        var scanner = LineWindowScanner(window: window, chunkByteSize: Self.readChunkByteSize)
        switch scanner.scan(relativePath, in: overlay) {
        case .unreadable:
            return .corrective(Self.unreadableMessage(path: relativePath))
        case .nonUTF8:
            return .success(
                .binaryFile(id: id, path: relativePath, absolutePath: winningCopy.url.path, byteSize: statedSize))
        case .window(let lines, let totalLines):
            return .success(
                result(path: relativePath, window: window, lines: lines, totalLines: totalLines))
        }
    }

    /// Assembles the successful result for the lines the scan retained.
    ///
    /// - Parameters:
    ///   - path: The path of the resource, relative to a layer directory of
    ///     the skill.
    ///   - window: The requested window; its first line is the result's
    ///     `start`.
    ///   - lines: The retained lines, in order -- possibly fewer than the
    ///     window asked for when the file ended.
    ///   - totalLines: The file's exact line count.
    /// - Returns: The result, whose `end` is the last line returned, or
    ///   `start - 1` when no line was.
    private func result(path: String, window: LineWindow, lines: [String], totalLines: Int) -> ReadResourceResult {
        ReadResourceResult(
            id: id, path: path, content: lines.joined(separator: "\n"), start: window.first,
            end: window.first + lines.count - 1, totalLines: totalLines)
    }

    /// The corrective message for a `path` the combined view gave no copy of.
    ///
    /// The view gives no copy for two different reasons, and the caller must
    /// hear which one: a path that leaves the skill is denied, and a path the
    /// skill confines but no layer holds could not be read.
    ///
    /// - Parameters:
    ///   - path: The path that gave no copy.
    ///   - overlay: The combined view of the layer directories of the skill.
    /// - Returns: The corrective message.
    private static func unresolvedMessage(path: String, in overlay: SkillOverlay) -> String {
        overlay.confines(path)
            ? Self.unreadableMessage(path: path) : ResourcePathRules.deniedMessage(path: path)
    }

    /// The corrective message for a confined `path` that could not be read.
    ///
    /// - Parameter path: The path that could not be read.
    /// - Returns: The corrective message.
    private static func unreadableMessage(path: String) -> String {
        "The path `\(path)` could not be read."
    }
}

/// The 1-based, inclusive line range one `read resource` call asks for,
/// after the `start`/`end` defaults are applied.
private struct LineWindow {
    /// The first line of the window; never below 1.
    let first: Int

    /// The last line the window may hold, or `nil` for the last line of the
    /// file; below `first` for an empty window.
    let last: Int?

    /// Resolves the requested range.
    ///
    /// - Parameters:
    ///   - start: The requested first line, or `nil` for `1`.
    ///   - end: The requested last line, or `nil` for the last line of the
    ///     file.
    init(start: Int?, end: Int?) {
        first = max(start ?? 1, 1)
        last = end
    }

    /// Whether `lineNumber` falls inside the window.
    ///
    /// - Parameter lineNumber: A 1-based line number.
    /// - Returns: Whether the window holds that line.
    func contains(_ lineNumber: Int) -> Bool {
        lineNumber >= first && last.map { lineNumber <= $0 } ?? true
    }
}

/// Streams a resource file in fixed chunks, validating UTF-8 as it goes,
/// counting every line, and retaining only the lines inside one
/// `LineWindow`.
///
/// Memory holds one chunk, the incomplete-scalar carry (at most three
/// bytes), and the window that the caller asked for.
private struct LineWindowScanner {
    /// The outcome of one scan.
    enum Outcome {
        /// The window's lines, in order, and the file's exact line count.
        case window(lines: [String], totalLines: Int)

        /// The file holds bytes that are not valid UTF-8.
        case nonUTF8

        /// The file could not be opened or read.
        case unreadable
    }

    /// Why a scan stopped before the end of the file.
    private enum Interruption: Error {
        /// A byte sequence that is not valid UTF-8 was met.
        case nonUTF8
    }

    /// The byte that ends a line.
    private static let newline = UInt8(ascii: "\n")

    /// The byte length of a two-byte UTF-8 scalar.
    private static let twoByteScalarLength = 2

    /// The byte length of a three-byte UTF-8 scalar.
    private static let threeByteScalarLength = 3

    /// The longest UTF-8 encoding of one scalar, in bytes -- a four-byte
    /// scalar.
    private static let maxScalarByteLength = 4

    /// The lowest lead byte of a two-byte UTF-8 scalar (`110xxxxx`).
    private static let twoByteLeadStart: UInt8 = 0xC0

    /// The highest lead byte of a two-byte UTF-8 scalar.
    private static let twoByteLeadEnd: UInt8 = 0xDF

    /// The lowest lead byte of a three-byte UTF-8 scalar (`1110xxxx`).
    private static let threeByteLeadStart: UInt8 = 0xE0

    /// The highest lead byte of a three-byte UTF-8 scalar.
    private static let threeByteLeadEnd: UInt8 = 0xEF

    /// The lowest lead byte of a four-byte UTF-8 scalar (`11110xxx`).
    private static let fourByteLeadStart: UInt8 = 0xF0

    /// The highest lead byte of a four-byte UTF-8 scalar.
    private static let fourByteLeadEnd: UInt8 = 0xF7

    /// Each multi-byte UTF-8 lead-byte range with the scalar length it
    /// opens. A byte outside every range that is not a continuation byte is
    /// a one-byte scalar.
    private static let multiByteLeadRanges: [(leadBytes: ClosedRange<UInt8>, scalarLength: Int)] = [
        (twoByteLeadStart...twoByteLeadEnd, twoByteScalarLength),
        (threeByteLeadStart...threeByteLeadEnd, threeByteScalarLength),
        (fourByteLeadStart...fourByteLeadEnd, maxScalarByteLength),
    ]

    /// The window whose lines are retained.
    private let window: LineWindow

    /// The number of bytes each read pulls from the file.
    private let chunkByteSize: Int

    /// The 1-based number of the line being read.
    private var currentLineNumber = 1

    /// The byte count of the line being read, retained or not.
    private var currentLineByteCount = 0

    /// The bytes of the line being read, kept only while it is retained.
    private var currentLineBytes: [UInt8] = []

    /// The trailing bytes of the last chunk that open a multi-byte scalar
    /// the chunk did not complete; prepended to the next chunk.
    private var incompleteScalar: [UInt8] = []

    /// The window lines decoded so far.
    private var retainedLines: [String] = []

    /// Creates a scanner for one window.
    ///
    /// - Parameters:
    ///   - window: The window whose lines are retained.
    ///   - chunkByteSize: The number of bytes each read pulls from the file.
    init(window: LineWindow, chunkByteSize: Int) {
        self.window = window
        self.chunkByteSize = chunkByteSize
    }

    /// Scans the winning copy of `relativePath` to its end, or to the first
    /// byte that stops the scan.
    ///
    /// - Parameters:
    ///   - relativePath: The path of the resource, relative to a layer
    ///     directory of the skill.
    ///   - overlay: The combined view that gives the bytes of the winning
    ///     copy, one chunk at a time.
    /// - Returns: The scan's outcome.
    mutating func scan(_ relativePath: String, in overlay: SkillOverlay) -> Outcome {
        do {
            guard try consumeChunks(of: relativePath, in: overlay) else { return .unreadable }
            try finish()
        } catch Interruption.nonUTF8 {
            return .nonUTF8
        } catch {
            return .unreadable
        }
        return .window(lines: retainedLines, totalLines: currentLineNumber - 1)
    }

    /// Reads the winning copy of `relativePath` one chunk at a time, and feeds
    /// each chunk to the line splitter.
    ///
    /// - Parameters:
    ///   - relativePath: The path of the resource, relative to a layer
    ///     directory of the skill.
    ///   - overlay: The combined view that gives the bytes.
    /// - Returns: `true` when the read reached the end of the file; `false`
    ///   when a read gave no bytes at all, which says the file cannot be read.
    /// - Throws: `Interruption.nonUTF8` for invalid bytes.
    private mutating func consumeChunks(of relativePath: String, in overlay: SkillOverlay) throws -> Bool {
        var offset = 0
        while let chunk = overlay.data(relativePath, in: offset..<(offset + chunkByteSize)) {
            guard !chunk.isEmpty else { return true }
            try consume(chunk: chunk)
            offset += chunk.count
        }
        return false
    }

    /// Validates one chunk (with the previous carry in front) as UTF-8 and
    /// feeds its complete scalars to the line splitter.
    ///
    /// - Parameter chunk: The bytes just read.
    /// - Throws: `Interruption.nonUTF8` for invalid bytes.
    private mutating func consume(chunk: Data) throws {
        var bytes = incompleteScalar
        bytes.append(contentsOf: chunk)
        let completeCount = bytes.count - Self.incompleteTailLength(of: bytes)
        let complete = bytes[..<completeCount]
        guard String(validating: complete, as: UTF8.self) != nil else { throw Interruption.nonUTF8 }
        incompleteScalar = Array(bytes[completeCount...])
        consumeLines(in: complete)
    }

    /// Ends the scan: a carry left over is a truncated scalar, and a final
    /// line without a newline still counts.
    ///
    /// - Throws: `Interruption.nonUTF8` for a truncated final scalar.
    private mutating func finish() throws {
        guard incompleteScalar.isEmpty else { throw Interruption.nonUTF8 }
        if currentLineByteCount > 0 {
            commitLine()
        }
    }

    /// Splits validated bytes into line segments and commits each line a
    /// newline ends.
    ///
    /// - Parameter bytes: Validated UTF-8 bytes.
    private mutating func consumeLines(in bytes: ArraySlice<UInt8>) {
        var segmentStart = bytes.startIndex
        while let newlineIndex = bytes[segmentStart...].firstIndex(of: Self.newline) {
            append(segment: bytes[segmentStart..<newlineIndex])
            commitLine()
            segmentStart = newlineIndex + 1
        }
        append(segment: bytes[segmentStart...])
    }

    /// Whether the line being read belongs to the retained window.
    private var isRetainingCurrentLine: Bool {
        window.contains(currentLineNumber)
    }

    /// Adds part of the current line, retaining its bytes only while the
    /// line is in the window.
    ///
    /// - Parameter segment: The bytes to add; holds no newline.
    private mutating func append(segment: ArraySlice<UInt8>) {
        currentLineByteCount += segment.count
        guard isRetainingCurrentLine else { return }
        currentLineBytes.append(contentsOf: segment)
    }

    /// Ends the current line: retains it when it belongs to the window,
    /// then moves to the next line number.
    private mutating func commitLine() {
        if isRetainingCurrentLine {
            retainedLines.append(String(decoding: currentLineBytes, as: UTF8.self))
        }
        currentLineBytes.removeAll(keepingCapacity: true)
        currentLineByteCount = 0
        currentLineNumber += 1
    }

    /// The count of bytes at the end of `bytes` that open a multi-byte UTF-8
    /// scalar the buffer does not complete -- `0` when the buffer ends on a
    /// scalar boundary. Only the last `maxScalarByteLength - 1` bytes can be
    /// such a tail.
    ///
    /// - Parameter bytes: The buffer to inspect.
    /// - Returns: The tail length to carry into the next chunk.
    private static func incompleteTailLength(of bytes: [UInt8]) -> Int {
        let searchStart = max(bytes.count - (Self.maxScalarByteLength - 1), 0)
        var index = bytes.count - 1
        while index >= searchStart {
            let byte = bytes[index]
            if !UTF8.isContinuation(byte) {
                let available = bytes.count - index
                return available < Self.scalarLength(leadByte: byte) ? available : 0
            }
            index -= 1
        }
        return 0
    }

    /// The encoded length of the scalar `leadByte` opens.
    ///
    /// - Parameter leadByte: A byte that is not a continuation byte.
    /// - Returns: The scalar's byte length; `1` for a one-byte scalar.
    private static func scalarLength(leadByte: UInt8) -> Int {
        Self.multiByteLeadRanges.first { $0.leadBytes.contains(leadByte) }?.scalarLength ?? 1
    }
}
