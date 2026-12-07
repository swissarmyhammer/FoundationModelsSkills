import FoundationModelsExtras
import Operations

extension PageError {
    /// The text of the error for a model: the code, then the message.
    ///
    /// Each operation of the tool that gives a page answers a wrong `limit`
    /// or `cursor` with this one text, thus the operations cannot differ on
    /// its form.
    internal var correctiveText: String {
        "\(code): \(message)"
    }
}

extension Page {
    /// Gives the cursor of the next page when the answer shows only the first
    /// `count` items of this page.
    ///
    /// When the answer shows each item, the cursor is ``Page/nextCursor``.
    /// When it shows fewer, the cursor names the last item that it shows, so
    /// that the next page starts with the first item that was cut. This is
    /// the cursor that `ListPaging.page(of:id:order:request:)` gives for an
    /// item with no order value.
    ///
    /// - Parameters:
    ///   - count: The number of items that the answer shows.
    ///   - id: Gives the id of an item, the id of its cursor.
    /// - Returns: The cursor, or `nil` when no item follows.
    internal func cursor(afterShowing count: Int, id: (Item) -> String) -> String? {
        guard count < items.count else { return nextCursor }
        return items.prefix(count).last.map { PageCursor(id: id($0), orderValue: nil).text }
    }
}

/// The page parameters of an operation of the tool: their names, and their
/// names in the endpoint. Each list operation and the endpoint read these
/// names, thus the tool and the endpoint cannot differ on them.
internal enum PageParameter {
    /// The tool name of the page size.
    internal static let limit = "limit"

    /// The tool name of the cursor.
    internal static let cursor = "cursor"

    /// The name in the tool, then the name in the endpoint, of each page
    /// parameter.
    internal static let renames = [limit: GraphQLPage.firstArgument, cursor: GraphQLPage.afterArgument]

    /// The `limit` parameter, with the name of the endpoint as its alias.
    ///
    /// An operation whose noun has no alias table of the tool, such as `list
    /// resource` or `list diagnostics`, gets no alias from a table, thus it
    /// declares the alias here.
    internal static let limitMeta = ParamMeta(
        name: limit, type: .integer, required: false, description: SharedParameterText.limit,
        aliases: [GraphQLPage.firstArgument])

    /// The `cursor` parameter, with the name of the endpoint as its alias.
    internal static let cursorMeta = ParamMeta(
        name: cursor, type: .string, required: false, description: SharedParameterText.cursor,
        aliases: [GraphQLPage.afterArgument])
}
