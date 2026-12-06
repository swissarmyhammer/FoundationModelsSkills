import FoundationModels

/// The refusal of a call of the `skills` tool whose `op` names a marketplace.
///
/// The marketplace operations are in the `marketplaces` tool of
/// `FoundationModelsMarketplaces` (D249). A model that knows the older
/// operations of the `skills` tool, for example `add marketplace`, gets the
/// name of the tool to call, and not only the list of the skill operations.
///
/// `SkillsCatalogTool.call(arguments:)` gives `description` as the answer, and
/// `SkillsCatalogTool.perform(_:)` throws the refusal.
internal struct MarketplaceOperationRefusal: Error, Equatable, CustomStringConvertible {
    /// The name of the tool that has the marketplace operations.
    ///
    /// The name stands here as text, because this package links only the
    /// engine of `FoundationModelsMarketplaces`, and not its tool.
    static let marketplacesToolName = "marketplaces"

    /// The word that makes an op a marketplace op. No operation of the
    /// `skills` tool has it in its verb or in its noun, thus each spelling
    /// (`add marketplace`, `marketplaces_list`, `resetMarketplaces`) is one.
    private static let marketplaceWord = "marketplace"

    /// The key of the op in a payload.
    private static let opKey = "op"

    /// The key that a caller sometimes puts a whole payload into. The resolver
    /// of the `Operations` runtime unwraps it too.
    private static let argumentsKey = "arguments"

    /// The op of the call, as the caller wrote it.
    let op: String

    /// The sentence that the model reads.
    var description: String {
        "The `\(SkillsTool.toolName)` tool has no operation `\(op)`. "
            + "Call the `\(Self.marketplacesToolName)` tool to read or change a marketplace."
    }

    /// Makes the refusal of `arguments`.
    ///
    /// - Parameter arguments: The payload of the call.
    /// - Returns: `nil` when the payload has no op, or an op that names no
    ///   marketplace.
    init?(arguments: GeneratedContent) {
        guard let op = Self.op(of: arguments), op.lowercased().contains(Self.marketplaceWord) else {
            return nil
        }
        self.op = op
    }

    /// The op of a payload, also of a payload in one `arguments` key.
    ///
    /// - Parameter content: The payload.
    /// - Returns: The op, or `nil` when the payload has none.
    private static func op(of content: GeneratedContent) -> String? {
        guard case .structure(let properties, _) = content.kind else { return nil }
        if let op = text(of: opKey, in: properties) { return op }
        guard properties.count == 1, let (key, value) = properties.first, key.lowercased() == argumentsKey else {
            return nil
        }
        if case .string(let json) = value.kind {
            guard let parsed = try? GeneratedContent(json: json), case .structure(let inner, _) = parsed.kind else {
                return nil
            }
            return text(of: opKey, in: inner)
        }
        guard case .structure(let inner, _) = value.kind else { return nil }
        return text(of: opKey, in: inner)
    }

    /// The text under a key, in each case of the key.
    ///
    /// - Parameters:
    ///   - name: The key in lower case.
    ///   - properties: The properties of a payload.
    /// - Returns: The text, or `nil` when no such key has a text. The exact
    ///   key wins over another case of it.
    private static func text(of name: String, in properties: [String: GeneratedContent]) -> String? {
        // A lower-case letter sorts after an upper-case letter, thus the exact
        // key is the first one of the descending order.
        let keys = properties.keys.filter { $0.lowercased() == name }.sorted(by: >)
        return keys.compactMap { try? properties[$0]?.value(String.self) }.first { !$0.isEmpty }
    }
}
