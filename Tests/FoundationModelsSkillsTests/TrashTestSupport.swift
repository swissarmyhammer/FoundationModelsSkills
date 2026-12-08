import Foundation

/// The helpers of the tests of the Trash.
enum TrashTestSupport {
    /// The mark that takes the place of a trash id in a masked text.
    static let trashIDMark = "<trash id>"

    /// A trash id: a ULID, 26 characters of the Crockford base 32 alphabet.
    private static let trashIDPattern = try? NSRegularExpression(pattern: "[0-9A-HJKMNP-TV-Z]{26}")

    /// Gives a text with each trash id in it replaced by ``trashIDMark``.
    ///
    /// Each trash makes a new trash id, thus two answers of two trashes of the
    /// same skill differ only in their trash ids and in the paths that hold
    /// them. A test that compares two such answers masks them first.
    ///
    /// - Parameter text: The text.
    /// - Returns: The text with each trash id masked.
    static func maskingTrashIDs(in text: String) -> String {
        guard let pattern = trashIDPattern else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return pattern.stringByReplacingMatches(in: text, range: range, withTemplate: trashIDMark)
    }
}
