import FoundationModels

/// The arguments of one call of a tool, from the text fields of the call.
enum ToolArguments {
    /// Gives the `GeneratedContent` of a call with text fields, for example
    /// `["op": "edit skill", "id": "x"]`.
    ///
    /// - Parameter fields: The fields of the call.
    /// - Returns: The arguments of the call.
    static func generatedContent(_ fields: [String: String]) -> GeneratedContent {
        GeneratedContent(
            properties: fields.map { ($0.key, $0.value as any ConvertibleToGeneratedContent) },
            uniquingKeysWith: { _, new in new })
    }
}
