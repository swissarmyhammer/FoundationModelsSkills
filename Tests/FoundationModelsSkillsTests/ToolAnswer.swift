import Foundation

@testable import FoundationModelsSkills

/// Reads the tool answer of a coded error (`CodedError.toolAnswer` of
/// Extras): one JSON object with `code`, `message` and, when there is one,
/// `correction`.
enum ToolAnswer {
    /// The three texts of one coded error.
    struct Coded: Equatable {
        /// The code, for example `NOT_FOUND`.
        let code: String

        /// The text for a person.
        let message: String

        /// The text for a model, or `nil`.
        let correction: String?

        /// Reads the three texts of a JSON object: a tool answer, or a
        /// GraphQL error whose code and correction are in `extensions`.
        ///
        /// - Parameters:
        ///   - object: The object that holds `message`.
        ///   - fields: The object that holds `code` and `correction`.
        init(message object: [String: Any], fields: [String: Any]) {
            code = fields["code"] as? String ?? ""
            message = object["message"] as? String ?? ""
            correction = fields["correction"] as? String
        }
    }

    /// Reads the tool answer of a coded error.
    ///
    /// The answer of a plain-text operation is the JSON object itself. The
    /// answer of an operation whose output is JSON, for example `list
    /// resource`, is a JSON string that holds the object; this reads that
    /// string first.
    ///
    /// - Parameter answer: The answer of the tool.
    /// - Returns: The texts, or `nil` when the answer is not a tool answer of
    ///   a coded error.
    static func coded(_ answer: String) -> Coded? {
        let text = PlainTextOperations.decodedString(from: answer) ?? answer
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
            object["code"] is String
        else {
            return nil
        }
        return Coded(message: object, fields: object)
    }

    /// The code of the tool answer of a coded error.
    ///
    /// - Parameter answer: The answer of the tool.
    /// - Returns: The code, or `nil` when the answer is not a tool answer of
    ///   a coded error.
    static func code(of answer: String) -> String? {
        coded(answer)?.code
    }
}

extension String {
    /// Whether this text is the tool answer of a coded error with `code`.
    ///
    /// - Parameter code: The code, for example `INVALID_CURSOR`.
    /// - Returns: `true` when the text is such a tool answer.
    func isToolAnswer(code: String) -> Bool {
        ToolAnswer.code(of: self) == code
    }
}

extension String {
    /// The correction of this text as the tool answer of a coded error, or
    /// `nil` when the text is not such a tool answer or has no correction.
    var toolAnswerCorrection: String? {
        ToolAnswer.coded(self)?.correction
    }
}
