import FoundationModelsMetadataRegistry

/// Gives a skill to the search of the metadata registry.
///
/// The search reads the id and the values of `searchMetadata` as short texts,
/// and the description and the body as the long text.
extension SkillMetadata: SearchableMetadata {
    /// Renders the text that a selection model reads: the id, the description
    /// and a line with the parameters. It never has the body.
    ///
    /// - Returns: The text.
    public func renderBlock() -> String {
        var lines = [id]
        if !description.isEmpty {
            lines.append(description)
        }
        if !parameters.isEmpty {
            lines.append("Parameters: \(parameters.joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
    }

    /// Gives the body of the `SKILL.md` as it is in the file. A search renders
    /// no body, thus it starts no command.
    ///
    /// - Parameter block: The text of `renderBlock()`, which has no body.
    /// - Returns: The body. A value that a caller made has no body and can have
    ///   no `searchMetadata`, thus it gives its description.
    public func renderBody(from block: String) -> String? {
        body ?? description
    }
}
