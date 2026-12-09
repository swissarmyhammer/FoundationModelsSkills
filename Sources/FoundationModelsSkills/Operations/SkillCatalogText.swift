import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Operations

/// Builds the plain text that tells the model which skills exist and how to
/// load one.
///
/// `search skills`, `list skills`, and the description of the fused `skills`
/// tool give the model the same line for each skill, `- <id>: <description>`,
/// and name the same load call, `{"op": "use", "id": "<id>"}`. This type
/// is the one place that writes them, thus the three texts cannot drift.
///
/// The text holds no tag, marker, or wrapper.
internal enum SkillCatalogText {
    /// The text between two lines.
    internal static let lineBreak = "\n"

    /// The text between the parts of an answer: a blank line.
    internal static let partBreak = lineBreak + lineBreak

    /// The id placeholder in the general form of the load call.
    private static let idPlaceholder = "<id>"

    /// The answer of `search skills` and `list skills` when the calling
    /// context's visibility predicate accepts no skill.
    internal static let emptyCatalogMessage = "No skills are available."

    /// Gives the line of one skill: `- <id>: <description>`, or `- <id>` when
    /// the description is empty.
    ///
    /// - Parameters:
    ///   - id: The skill id.
    ///   - description: The description, already on one line.
    /// - Returns: The line.
    internal static func line(id: String, description: String) -> String {
        description.isEmpty ? "- \(id)" : "- \(id): \(description)"
    }

    /// Gives one line for each skill of `catalog`, in the order of `catalog`.
    ///
    /// - Parameter catalog: The skills. Each description goes on one line.
    /// - Returns: The lines, joined with line breaks.
    private static func lines(for catalog: [SkillMetadata]) -> String {
        catalog.map { line(id: $0.id, description: oneLine($0.description)) }.joined(separator: lineBreak)
    }

    /// Gives the heading and a blank line when there is a heading, then the
    /// lines of `catalog`, a blank line, and the load instruction.
    ///
    /// The example of the instruction loads the first skill of `catalog`. An
    /// empty `catalog` has no skill to load, thus it gives `emptyMessage`
    /// alone: no heading and no instruction.
    ///
    /// - Parameters:
    ///   - catalog: The skills, in the order the answer gives them.
    ///   - heading: The line before the skill lines, or `nil` for no line.
    ///   - emptyMessage: The one line to give when `catalog` is empty.
    /// - Returns: The heading, the lines, and the instruction, or
    ///   `emptyMessage`.
    internal static func listing(_ catalog: [SkillMetadata], heading: String?, emptyMessage: String) -> String {
        guard let first = catalog.first else {
            return emptyMessage
        }
        let body = lines(for: catalog) + partBreak + loadInstruction(exampleID: first.id)
        guard let heading else {
            return body
        }
        return heading + partBreak + body
    }

    /// Gives the text of one page of a list of skills, cut by
    /// `Page.fitted(in:render:readingItem:)` when it does not fit in the text
    /// budget of the call.
    ///
    /// When the first skill alone does not fit, the page shows that skill cut,
    /// and the sentence of the next page stays whole after the mark of the
    /// cut, so that the cursor follows the cut skill. `Page.fitted` cuts the
    /// whole text, and the sentence of the next page is the end of it, thus
    /// this function cuts only the listing in that case.
    ///
    /// - Parameters:
    ///   - page: The page.
    ///   - emptyMessage: The answer of a page with no skill.
    ///   - nextLine: Gives the sentence that tells how to get the next page,
    ///     from its cursor.
    /// - Returns: The text.
    /// - Throws: The error of the token counter of the host.
    internal static func listPage(
        _ page: Page<SkillMetadata>, emptyMessage: String, nextLine: (String) -> String
    ) async throws -> String {
        let budget = ToolContext.current?.modelTextBudget
        func next(after skills: [SkillMetadata]) -> String? {
            page.cursor(afterShowing: skills.count)
        }
        func readingItem(_ skill: SkillMetadata) -> String {
            "Call \(ShowSkill.modelOp) with the id `\(skill.id)` for the whole skill."
        }
        let fitted = try await page.fitted(
            in: budget,
            render: { skills in
                pageText(skills, next: next(after: skills), heading: nil, emptyMessage: emptyMessage, nextLine: nextLine)
            },
            readingItem: readingItem
        )
        guard fitted.itemCount == 1, let first = page.items.first else { return fitted.text }
        let shown = [first]
        let nextText = next(after: shown).map { partBreak + nextLine($0) } ?? ""
        let listing = try await ModelText.fitted(
            listing(shown, heading: nil, emptyMessage: emptyMessage), beside: nextText, in: budget,
            readingRest: { _ in readingItem(first) })
        return listing.text + nextText
    }

    /// Gives the text of one page of skills that fits in the text budget of the
    /// call.
    ///
    /// When the whole page does not fit, `ModelText.fitted` finds the skills
    /// whose lines it shows whole, and the page gets only those skills. The
    /// cursor then gives the first skill that was cut. A page of one skill that
    /// does not fit gets the mark of the cut, with the sentence of the next
    /// page.
    ///
    /// - Parameters:
    ///   - skills: The skills of the page, in order.
    ///   - next: The cursor of the next page, or `nil` on the last page.
    ///   - heading: The line before the skill lines, or `nil` for no line.
    ///   - emptyMessage: The answer of a page with no skill.
    ///   - nextLine: The sentence that tells how to get the next page.
    ///   - shorter: Gives the first skills of the page, with the cursor that
    ///     follows the last of them.
    ///   - budget: The budget of the call, or `nil` for no budget.
    /// - Returns: The text.
    /// - Throws: The error of `shorter`, or of the token counter of the host.
    internal static func fittedPage<Cursor>(
        _ skills: [SkillMetadata], next: Cursor?, heading: String?, emptyMessage: String,
        nextLine: (Cursor) -> String,
        shorter: (Int) async throws -> (skills: [SkillMetadata], next: Cursor?),
        budget: ModelTextBudget?
    ) async throws -> String {
        guard let first = skills.first else { return emptyMessage }
        var page = (skills: skills, next: next)
        let lines = skills.map { line(id: $0.id, description: oneLine($0.description)) }
        let fixed = (heading.map { $0 + partBreak } ?? "") + partBreak + loadInstruction(exampleID: first.id)
            + (next.map { partBreak + nextLine($0) } ?? "")
        var shown = try await PageFit.shownCount(of: lines, separator: lineBreak, beside: fixed, in: budget)
        while true {
            if shown < skills.count {
                page = try await shorter(shown)
            }
            let rest = page.next.map(nextLine) ?? noMoreSkillsMessage
            let fitted = try await ModelText.fitted(
                pageText(page.skills, next: page.next, heading: heading, emptyMessage: emptyMessage, nextLine: nextLine),
                in: budget, readingRest: { _ in rest })
            // The estimate can be too large: then the page has one skill less.
            guard fitted.isCut, shown > 1 else { return fitted.text }
            shown -= 1
        }
    }

    /// Gives the text of one page: the listing, then the sentence of the next
    /// page when a cursor follows.
    ///
    /// - Parameters:
    ///   - skills: The skills that the page shows.
    ///   - next: The cursor of the next page, or `nil` on the last page.
    ///   - heading: The line before the skill lines, or `nil` for no line.
    ///   - emptyMessage: The answer of a page with no skill.
    ///   - nextLine: Gives the sentence of the next page from its cursor.
    /// - Returns: The text.
    private static func pageText<Cursor>(
        _ skills: [SkillMetadata], next: Cursor?, heading: String?, emptyMessage: String,
        nextLine: (Cursor) -> String
    ) -> String {
        let listing = listing(skills, heading: heading, emptyMessage: emptyMessage)
        return next.map { listing + partBreak + nextLine($0) } ?? listing
    }

    /// The answer of a page after the last skill, and the rest sentence of a
    /// cut page with no next page.
    internal static let noMoreSkillsMessage = "No more skills."

    /// Gives the sentence that tells the model how to get the next page of a
    /// list or a search.
    ///
    /// - Parameters:
    ///   - op: The model op of the operation, for example
    ///     `SearchSkill.modelOp`.
    ///   - sameAs: The argument that the next call keeps, for example
    ///     `query`, or `nil` for none.
    ///   - cursor: The cursor of the next page.
    /// - Returns: The sentence, for example "For the next page, call search
    ///   with the same query and this cursor: <cursor>".
    internal static func nextPageInstruction(op: String, sameAs: String?, cursor: String) -> String {
        let same = sameAs.map { " the same \($0) and" } ?? ""
        return "For the next page, call \(op) with\(same) this cursor: \(cursor)"
    }

    /// Gives the last line of a page of a list that has more items: the
    /// sentence that more items follow, and the call for the next page.
    ///
    /// - Parameters:
    ///   - more: The sentence that more items follow, for example "More
    ///     skills exist.".
    ///   - op: The op of the list, in the form of the op choices.
    ///   - sameAs: The argument that the next call repeats, or `nil`.
    ///   - cursor: The cursor of the next page.
    /// - Returns: The line.
    internal static func morePagesLine(_ more: String, op: String, sameAs: String?, cursor: String) -> String {
        more + " " + nextPageInstruction(op: op, sameAs: sameAs, cursor: cursor)
    }

    /// Gives the answer of a search that matches no skill.
    ///
    /// - Parameters:
    ///   - message: The line of the operation.
    ///   - unknownKeys: The metadata keys of the query that no skill has.
    /// - Returns: The line, and one more line when a key is unknown.
    internal static func noMatch(message: String, unknownKeys: [String]) -> String {
        guard !unknownKeys.isEmpty else { return message }
        let keys = unknownKeys.map { "`\($0)`" }.joined(separator: ", ")
        return message + lineBreak + "No skill has these keys of the query: \(keys)."
    }

    /// Gives the four lines that tell the model how to load a skill and what
    /// to do with it.
    ///
    /// - Parameter exampleID: The id that the example call loads.
    /// - Returns: The instruction.
    private static func loadInstruction(exampleID: String) -> String {
        [
            "To load a skill, \(callTheTool(with: useCall(id: idPlaceholder))).",
            "For example: \(useCall(id: exampleID))",
            "The answer is the text of the skill: the steps of the work and the tools to use.",
            loadInstructionLastLine,
        ].joined(separator: lineBreak)
    }

    /// The last line of the load instruction: load each skill that helps with
    /// the task, and search again when the work changes.
    ///
    /// A skill does not match a task; a skill helps with a task. More than one
    /// skill can help with one task, thus the line asks for each of them. The
    /// work of a task changes, thus the line asks the model to search again.
    private static let loadInstructionLastLine =
        "If a skill in this list helps with any part of your task, load it now, and do the work "
        + "the way it says. Load each skill that helps. More than one can apply. Search again "
        + "when the work changes."

    /// The rule of the tool description, on one line: read the skills, load
    /// each skill that helps with the task, with the exact call, and read the
    /// list again when the work changes.
    internal static let descriptionUseRule =
        "Read the skills below before you start. If a skill helps with any part of your task, "
        + "load it now: call this tool with \(useCall(id: idPlaceholder)). "
        + "Load each skill that helps. More than one can apply. "
        + "The answer is the text of the skill. Do the work the way it says. "
        + "Read this list again when the work changes."

    /// The path placeholder of the read call in the tool description: a path
    /// relative to the skill.
    private static let relativePathPlaceholder = "<path relative to the skill>"

    /// The sentence of the tool description, on one line, that follows the
    /// use rule: a skill can have files, the exact `read resource` call that
    /// reads one, and the answer that lists them.
    ///
    /// The op names come from the operation types, thus the sentence cannot
    /// name an op that the tool does not have.
    internal static let descriptionFilesRule =
        "A skill can have files, such as \(ResourcePathRules.examplePath). To read one, "
        + callTheTool(with: call(op: ReadResource.modelOp, id: idPlaceholder, path: relativePathPlaceholder))
        + ". The answer of `\(UseSkill.modelOp)` lists the files of the skill."

    /// Gives the arguments of the `skills` call that loads `id`, as the model
    /// writes them.
    ///
    /// - Parameter id: The id of the skill, or the id placeholder.
    /// - Returns: The call, for example `{"op": "use", "id": "explore"}`.
    private static func useCall(id: String) -> String {
        call(op: UseSkill.modelOp, id: id)
    }

    /// The name of the `id` field of a call.
    private static let idFieldName = "id"

    /// The name of the `path` field of a call.
    private static let pathFieldName = "path"

    /// The name of the `query` field of a `search skills` call.
    private static let queryFieldName = "query"

    /// Gives the arguments of one `skills` call that names a skill, as the
    /// model writes them.
    ///
    /// The load call of this type and the calls of `SkillFilesText` each come
    /// from here, thus the texts cannot differ on the shape of a call.
    ///
    /// - Parameters:
    ///   - op: The model op of the operation, for example `ReadResource.modelOp`.
    ///   - id: The id of the skill, or the id placeholder.
    ///   - path: The path of a file of the skill, or a placeholder for it.
    ///     `nil` gives a call with no `path` field.
    /// - Returns: The call, for example
    ///   `{"op": "read resource", "id": "release-notes", "path": "<path>"}`.
    internal static func call(op: String, id: String, path: String? = nil) -> String {
        let pathFields = path.map { [(name: pathFieldName, value: $0)] } ?? []
        return call(op: op, fields: [(name: idFieldName, value: id)] + pathFields)
    }

    /// Gives the arguments of the `search skills` call, as the model writes
    /// them.
    ///
    /// - Parameter query: The query of the search, or a placeholder for it.
    /// - Returns: The call, for example
    ///   `{"op": "search", "query": "<the kind of work>"}`.
    internal static func searchCall(query: String) -> String {
        call(op: SearchSkill.modelOp, fields: [(name: queryFieldName, value: query)])
    }

    /// Gives the arguments of one `skills` call: the `op` field, then each
    /// field of `fields` in order.
    ///
    /// Each call of this type comes from here, thus no two calls can differ
    /// on the shape of a field.
    ///
    /// - Parameters:
    ///   - op: The op of the operation.
    ///   - fields: The other fields of the call, in the order to write them.
    /// - Returns: The call, for example `{"op": "use", "id": "explore"}`.
    private static func call(op: String, fields: [(name: String, value: String)]) -> String {
        let allFields = [(name: OperationKeys.opFieldName, value: op)] + fields
        return "{" + allFields.map { #""\#($0.name)": "\#($0.value)""# }.joined(separator: ", ") + "}"
    }

    /// Gives the words that tell the model to call the `skills` tool with
    /// `call`.
    ///
    /// - Parameter call: The arguments of the call, from
    ///   `call(op:id:path:)` or `searchCall(query:)`.
    /// - Returns: The words. For the load call, the words are: call the
    ///   `skills` tool with `{"op": "use", "id": "<id>"}`.
    internal static func callTheTool(with call: String) -> String {
        "call the `\(SkillsTool.toolName)` tool with \(call)"
    }

    /// Puts `text` on one line: each run of white space, line breaks too,
    /// becomes one space.
    ///
    /// - Parameter text: A skill description.
    /// - Returns: The description on one line.
    internal static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

extension [SkillMetadata] {
    /// Gives the skills that a search found, in the order of the search.
    ///
    /// The rows come from this list and not from the index, because the
    /// registry of one agent run renders a description with its own template
    /// values.
    ///
    /// - Parameter hits: The matches.
    /// - Returns: The skill of each match.
    internal func matching(_ hits: [SearchHit<SkillMetadata>]) -> [SkillMetadata] {
        let skills = Dictionary(map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return hits.compactMap { skills[$0.id] }
    }
}
