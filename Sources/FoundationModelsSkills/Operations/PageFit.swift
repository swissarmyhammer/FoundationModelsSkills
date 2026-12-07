import Foundation
import FoundationModelsExtras

/// Finds how many items of a page the text budget of a call can show.
internal enum PageFit {
    /// Gives the count of the first items whose text is shown whole when
    /// `ModelText.fitted` cuts the text of the page.
    ///
    /// - Parameters:
    ///   - lines: The text of each item of the page, in order.
    ///   - separator: The text between two items.
    ///   - fixed: The other text of the answer.
    ///   - budget: The budget of the call, or `nil` for no budget.
    /// - Returns: The count, at least one. It is the count of `lines` when the
    ///   whole page fits.
    /// - Throws: The error of the token counter of the host.
    internal static func shownCount(
        of lines: [String], separator: String, beside fixed: String, in budget: ModelTextBudget?
    ) async throws -> Int {
        let fitted = try await ModelText.fitted(
            lines.joined(separator: separator), beside: fixed, in: budget, readingRest: { _ in "" })
        guard fitted.isCut else { return lines.count }
        var end = 0
        var shown = 0
        for line in lines {
            end += line.utf16.count
            guard end <= fitted.end else { break }
            shown += 1
            end += separator.utf16.count
        }
        return max(shown, 1)
    }
}
