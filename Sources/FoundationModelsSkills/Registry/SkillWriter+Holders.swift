import FoundationModelsExtras

extension SkillWriter {
    /// The source of each layer that holds the folder of `name`, lowest
    /// precedence first.
    ///
    /// - Parameter name: The name of the skill.
    /// - Returns: The sources, or an empty list for a name that is not one
    ///   folder name.
    func holders(of name: String) -> [DotfolderStack.Source] {
        guard Self.isSinglePathComponent(name) else { return [] }
        return DotfolderStack(layers: registry.layers).layerDirectories(name).map(\.source)
    }

    /// The writable layer of the highest precedence that holds `name`: the
    /// layer of an edit, a remove, an enable or a disable that names no layer
    /// (D251). The tool and the endpoint both read it here.
    ///
    /// - Parameter name: The name of the skill.
    /// - Returns: The layer, or `nil` when no writable layer holds the skill.
    func writableLayer(holding name: String) -> SkillWriteLayer? {
        holders(of: name).compactMap(SkillWriteLayer.init(source:)).last
    }
}
