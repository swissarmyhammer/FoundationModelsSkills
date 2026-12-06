import Foundation
import FoundationModelsExtras

extension ModelTextBudget {
    /// Gives a budget that counts the tokens of a full JSON result for each
    /// text that it counts.
    ///
    /// The model reads the result of a resource operation as JSON. JSON has
    /// more characters than the text in it: the escapes and the other fields.
    /// Thus a cut of the text with this budget gives a result that fits.
    ///
    /// - Parameter result: Makes the result that has the given text.
    /// - Returns: The budget.
    internal func counting(
        encoded result: @escaping @Sendable (String) -> any Encodable
    ) -> ModelTextBudget {
        ModelTextBudget(
            tokensLeft: { await tokensLeft() },
            countTokens: { text in
                // The `Operations` runtime encodes a result in the same way.
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                return try await countTokens(String(decoding: try encoder.encode(result(text)), as: UTF8.self))
            })
    }
}
