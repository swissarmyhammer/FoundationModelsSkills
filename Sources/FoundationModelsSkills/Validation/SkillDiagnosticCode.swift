import Foundation
import FoundationModelsExtras

extension SkillDiagnostic {
    /// What a diagnostic is about, as a fixed code.
    ///
    /// The message of a diagnostic is text for a person, and it can change. A
    /// client keys on the code, which it reads from the `skills` GraphQL
    /// endpoint. The raw value is the code in `UPPER_SNAKE`. The same finding
    /// has the same code on each noun of the catalog contract, and the codes
    /// of an agent (`AgentDiagnostic.Code`, FoundationModelsAgents) are the
    /// base set. A new finding gets a new case; the raw value of a case does
    /// not change.
    public enum Code: String, Sendable, Equatable, CaseIterable {
        // MARK: The load of a file

        /// The `SKILL.md` cannot be read as UTF-8 text. The skill does not
        /// load.
        case failedRead = "FAILED_READ"

        /// The frontmatter did not decode. The skill does not load.
        case decodeFailure = "DECODE_FAILURE"

        /// The `enabled` value is not a bool. The skill is off.
        case invalidEnabled = "INVALID_ENABLED"

        // MARK: The layers

        /// A layer of a lower precedence holds the same id. The winning
        /// `SKILL.md` hides the copy of that layer.
        case hiddenCopy = "HIDDEN_COPY"

        // MARK: The frontmatter

        /// The `name` value is not usable, or it is not the folder name. The
        /// folder name is the id.
        case mismatchedName = "MISMATCHED_NAME"

        /// The frontmatter has no `description`. The model cannot see the
        /// skill.
        case missingDescription = "MISSING_DESCRIPTION"

        /// The `description` is longer than the limit.
        case longDescription = "LONG_DESCRIPTION"

        /// The `compatibility` is longer than the limit.
        case longCompatibility = "LONG_COMPATIBILITY"

        /// The `compatibility` is there, and it is empty.
        case emptyCompatibility = "EMPTY_COMPATIBILITY"

        /// The retired `partial: true` flag. The skill is hidden.
        case retiredPartial = "RETIRED_PARTIAL"

        /// A key that this package does not know. The key is ignored.
        case unknownKey = "UNKNOWN_KEY"

        /// A note of the decode of the frontmatter, for example a value with
        /// the wrong type.
        case decodeNote = "DECODE_NOTE"

        /// The `tags` key is not a list of texts, for example `tags: git`, or
        /// the tags are in the `metadata` map. The skill loads with the tags
        /// that `CatalogTags.fileTags(of:)` reads. A raw value must be a
        /// literal; `SkillDiagnosticCodeTests` checks that it is
        /// `CatalogTags.Code.invalidTags`.
        case invalidTags = "INVALID_TAGS"

        // MARK: The facts file

        /// The facts file gives `enabled` to a skill of the user or the
        /// project layer. Its own `SKILL.md` holds `enabled`, thus the value
        /// of the facts file has no effect. `SkillDiagnosticCodeTests` checks
        /// that the raw value is `CatalogTags.Code.ignoredFactsEnabled`.
        case ignoredFactsEnabled = "IGNORED_FACTS_ENABLED"

        // MARK: The render

        /// The template of the description, of a `metadata` value or of the
        /// body does not render. The skill loads. It is a warning when a reader
        /// gets the raw text, and an error for a body that is not preloaded,
        /// because a call of the skill fails.
        case failedRender = "FAILED_RENDER"

        // MARK: The body

        /// The body has more lines than the recommended limit.
        case longBody = "LONG_BODY"

        /// The sources of the arguments do not agree, for example
        /// `arguments` and `argument-hint`.
        case mismatchedArguments = "MISMATCHED_ARGUMENTS"
    }
}

extension SkillDiagnostic.Severity {
    /// This severity in the shared enum of the catalog contract. A skill that
    /// does not load, or whose call fails, is an error.
    var catalogSeverity: CatalogDiagnostic.Severity {
        switch self {
        case .skip: .error
        case .warning: .warning
        case .advisory: .advisory
        }
    }
}

extension SkillDiagnostic {
    /// This diagnostic in the one shape that each noun of the catalog
    /// contract gives (D251).
    var catalogDiagnostic: CatalogDiagnostic {
        CatalogDiagnostic(
            code: code.rawValue, severity: severity.catalogSeverity, id: ToolkitID(skillID), path: path,
            message: message)
    }
}

extension CatalogDiagnostic {
    /// The line of this finding in the answers of `list diagnostics` and
    /// `show skill`. A message of more than one line, for example of the YAML
    /// parser, becomes one line.
    var plainTextLine: String {
        let oneLine = message.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        let subject = (id.map { " `\($0.text)`" } ?? "") + (path.map { " (`\($0)`)" } ?? "")
        return "- \(severity.rawValue) \(code)\(subject): \(oneLine)"
    }
}
