import FoundationModelsExtras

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
