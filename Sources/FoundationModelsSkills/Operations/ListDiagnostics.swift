import FoundationModels
import FoundationModelsExtras
import Operations

/// Lists the findings of the load of the skills, in pages.
///
/// The answer is plain text: one line for each finding, with the severity and
/// the code that `Query.diagnostics` of the `skills` GraphQL endpoint gives,
/// the id of the skill, the path of its `SKILL.md`, and the message. A skill
/// that does not load is in the list too, thus a model can find and correct
/// the file.
///
/// A page has ``ListPaging/defaultSize`` findings with no `limit`, and the
/// last line gives the cursor of the next page. The page comes from
/// `CatalogDiagnostic.page(of:request:)` of FoundationModelsExtras, the same
/// page as the one of the endpoint: a finding has no unique id, thus the
/// cursor names a position with a check value, and a list that changed gives
/// `INVALID_CURSOR`.
public struct ListDiagnostics: OperationDefinition {
    /// The shared context this operation dispatches against.
    public typealias Context = SkillsToolContext

    /// This operation's result: the plain text of the findings, or the text
    /// of a wrong `limit` or `cursor`.
    public typealias Output = String

    /// The most findings of the page, or `nil` for ``ListPaging/defaultSize``.
    public var limit: Int?

    /// The cursor that the page before gave, or `nil` for the first page.
    public var cursor: String?

    /// Creates the operation for the first page of the default size.
    public init() {
        self.init(limit: nil, cursor: nil)
    }

    /// Creates the operation for one page.
    ///
    /// - Parameters:
    ///   - limit: The most findings of the page, or `nil` for
    ///     ``ListPaging/defaultSize``.
    ///   - cursor: The cursor that the page before gave, or `nil`.
    public init(limit: Int?, cursor: String?) {
        self.limit = limit
        self.cursor = cursor
    }

    /// The action this operation performs: `"list"`.
    public static let verb = "list"

    /// The resource this operation acts on: `"diagnostics"`.
    public static let noun = "diagnostics"

    /// Where a caller reaches this operation: in the GraphQL group `skills`
    /// only. A model does not see it in the tool.
    public static let exposure: Exposure = .graphQL

    /// This operation states its exposure.
    public static let statesExposure = true

    /// A human- and model-facing summary of what this operation does.
    public static let operationDescription =
        "List each problem that the load of the skills found, also for a skill that does not load."

    /// A call changes nothing that the user, another session or a later call
    /// can see.
    public static let isReadOnly = true

    /// This operation's parameters: `limit` and `cursor`, both optional.
    ///
    /// The aliases `first` and `after` come from the shared table of the noun
    /// `diagnostics` of FoundationModelsExtras, which the resolver uses when
    /// no table of the tool names the noun. Thus this operation declares no
    /// alias of its own.
    public static let parameterMetadata: [ParamMeta] = [
        ParamMeta(name: limitKey, type: .integer, required: false, description: SharedParameterText.limit),
        ParamMeta(name: cursorKey, type: .string, required: false, description: SharedParameterText.cursor),
    ]

    /// The `GeneratedContent` property name for `limit`.
    private static let limitKey = PageParameter.limit

    /// The `GeneratedContent` property name for `cursor`.
    private static let cursorKey = PageParameter.cursor

    /// The answer when the load found nothing.
    private static let emptyMessage = "The load of the skills found no problem."

    /// The answer of a cursor after the last finding.
    private static let noMoreMessage = "No more problems."

    /// The sentence before the next-page sentence.
    private static let moreSentence = "More problems exist."

    /// Decodes the operation from a resolved payload.
    ///
    /// - Parameter content: The payload, already resolved to the canonical
    ///   parameter names.
    /// - Throws: Whatever `content.value(_:forProperty:)` throws for a
    ///   mistyped `limit` or `cursor`.
    public init(_ content: GeneratedContent) throws {
        limit = try content.value(Int?.self, forProperty: Self.limitKey)
        cursor = try content.value(String?.self, forProperty: Self.cursorKey)
    }

    /// This operation's parameters re-encoded as `GeneratedContent`.
    public var generatedContent: GeneratedContent {
        GeneratedContentBuilder.make(required: [], optional: [(Self.limitKey, limit), (Self.cursorKey, cursor)])
    }

    /// Lists one page of the diagnostics of the current catalog generation,
    /// the findings of the facts file of the user layer included.
    ///
    /// When the page does not fit in the text budget of the call, it shows
    /// the findings that fit, and the cursor gives the first finding that
    /// was cut.
    ///
    /// - Parameter context: The shared context that gives the registry.
    /// - Returns: One line for each finding of the page and the sentence of
    ///   the next page, one sentence when there is no finding, or the text of
    ///   a wrong `limit` or `cursor`.
    /// - Throws: The error of the token counter of the host.
    public func execute(in context: SkillsToolContext) async throws -> String {
        let diagnostics = context.registry.catalogDiagnostics
        guard !diagnostics.isEmpty else { return Self.emptyMessage }
        let page: Page<CatalogDiagnostic>
        do throws(PageError) {
            page = try CatalogDiagnostic.page(of: diagnostics, request: PageRequest(size: limit, cursor: cursor))
        } catch {
            return error.toolAnswer
        }
        guard !page.items.isEmpty else { return Self.noMoreMessage }
        // A finding has no id, thus only the page knows the cursor after a
        // shown finding (`Page.cursors` is internal in Extras). `Page.fitted`
        // finds how many findings fit and gives their cursor; then the lines
        // of those findings are fitted beside the sentence of the next page,
        // so that the sentence and its cursor are never cut.
        let budget = ToolContext.current?.modelTextBudget
        let fitted = try await page.fitted(
            in: budget, render: { findings in text(of: findings, next: page.nextCursor) },
            readingItem: { _ in Self.longLineSentence })
        let nextText = fitted.nextCursor.map { "\n\n" + nextPageInstruction($0) } ?? ""
        let lines = try await ModelText.fitted(
            text(of: Array(page.items.prefix(fitted.itemCount)), next: nil), beside: nextText, in: budget,
            readingRest: { _ in Self.longLineSentence })
        return lines.text + nextText
    }

    /// The sentence of the mark of a cut finding.
    private static let longLineSentence = "The line of this problem is longer than the room of one answer."

    /// Gives the text of some findings and the sentence of the next page.
    ///
    /// - Parameters:
    ///   - findings: The findings that the text shows.
    ///   - next: The cursor of the next page, or `nil` on the last page.
    /// - Returns: The text.
    private func text(of findings: [CatalogDiagnostic], next: String?) -> String {
        let lines = findings.map(\.plainTextLine).joined(separator: "\n")
        return next.map { lines + "\n\n" + nextPageInstruction($0) } ?? lines
    }

    /// Gives the sentence that tells the model how to get the next page.
    ///
    /// - Parameter cursor: The cursor of the next page.
    /// - Returns: The sentence.
    private func nextPageInstruction(_ cursor: String) -> String {
        SkillCatalogText.morePagesLine(Self.moreSentence, op: Self.modelOp, sameAs: nil, cursor: cursor)
    }
}
