import Foundation

/// The text of one render in flight, and the values that the text names.
///
/// A value that a pass of the render pipeline substitutes -- an argument of pass 1, or the
/// output of a shell command of pass 2 -- never goes into `text`. The pass calls `bind(_:)`,
/// which keeps the value in `values` and gives back a Stencil variable reference for the text,
/// such as `{{ __substituted_0 }}`. Stencil then reads the value as the data of a variable and
/// never as template text: `{{ x }}`, `{% if`, `${#a[@]}` and `${{ matrix.os }}` in a value come
/// out as they are, whoever supplied the value. A later pass that scans `text` for its own
/// syntax -- the `` !`command` `` of pass 2, the tags of pass 3 -- thus finds the text that the
/// skill wrote, and the references of the values, and nothing else.
///
/// The name of a reference is made from a prefix that `text` does not hold, at the time of the
/// creation. A skill that writes `{{ __substituted_0 }}` itself thus renders as it wrote it:
/// this type then makes the prefix longer, so that no reference collides with the text of the
/// skill.
public struct TemplateText: Sendable, Equatable {
    /// The template text, with a variable reference at each place where a value goes.
    ///
    /// A pass replaces it with the text it makes. A pass writes into it only the text of the
    /// skill and the results of `bind(_:)`.
    public var text: String

    /// The values that the references of `text` name, keyed by the name of the variable.
    public private(set) var values: [String: String] = [:]

    /// The start of the name of each variable that `bind(_:)` makes.
    private let namePrefix: String

    /// The shortest start of a variable name. A longer one is made when `text` holds it.
    private static let basePrefix = "__substituted_"

    /// The character that makes a prefix longer when `text` already holds it.
    private static let prefixExtension = "_"

    /// Creates the text of a render, with no value.
    ///
    /// - Parameter text: The text of the skill: a body, or a `description`/`metadata.*` value.
    public init(_ text: String) {
        self.text = text
        var prefix = Self.basePrefix
        while text.contains(prefix) {
            prefix += Self.prefixExtension
        }
        namePrefix = prefix
    }

    /// Keeps `value` as the data of a new variable.
    ///
    /// - Parameter value: The text that a pass substitutes. It is kept as it is.
    /// - Returns: The Stencil reference of the variable, to write into `text` where the value
    ///   goes.
    public mutating func bind(_ value: String) -> String {
        let name = namePrefix + String(values.count)
        values[name] = value
        return "{{ \(name) }}"
    }

    /// `text`, with each value written in place of its reference.
    ///
    /// For a reader that is no template: the end of a pipeline that has no Stencil pass, and
    /// the command of a shell injection site, which the shell reads.
    public var resolvedText: String {
        resolving(text)
    }

    /// Writes each value in place of its reference, in one left-to-right scan of `source`.
    ///
    /// A value is written as it stands and is never scanned: a value that holds a reference
    /// stays a plain text.
    ///
    /// - Parameter source: A text that can hold references of this value set -- `text`, or a
    ///   part of it.
    /// - Returns: `source` with each reference of this value set replaced by its value.
    func resolving(_ source: String) -> String {
        guard !values.isEmpty, let pattern = referencePattern else { return source }
        var resolved = ""
        var lastEnd = source.startIndex
        let range = NSRange(source.startIndex..<source.endIndex, in: source)
        for match in pattern.matches(in: source, range: range) {
            guard let matchRange = Range(match.range, in: source),
                let nameRange = Range(match.range(at: 1), in: source),
                let value = values[String(source[nameRange])]
            else { continue }
            resolved += source[lastEnd..<matchRange.lowerBound]
            resolved += value
            lastEnd = matchRange.upperBound
        }
        return resolved + source[lastEnd...]
    }

    /// The pattern of one reference, with the variable name as group 1.
    private var referencePattern: NSRegularExpression? {
        let prefix = NSRegularExpression.escapedPattern(for: namePrefix)
        return try? NSRegularExpression(pattern: #"\{\{ (\#(prefix)\d+) \}\}"#)
    }
}
