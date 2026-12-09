import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsSkills

/// Each operation of the `skills` tool states its exposure (Extras
/// `docs/SHARED-SURFACES.md`, "The unified namespace", parts 1 and 2, and
/// TestudoApp `features/catalog-contract.md`, rule 5): a model sees only the
/// tool operations, and the other operations are in the group `skills` only.
struct SkillExposureTests {
    /// The ops that a model sees in the open mode, in tool order.
    private static let openModelView = [
        "search skills", "use skill", "list resource", "read resource", "run script",
    ]

    /// The ops that a model sees in the sandboxed mode, in tool order: no
    /// `run script`, because the App Sandbox runs no script of a skill.
    private static let sandboxedModelView = ["search skills", "use skill", "list resource", "read resource"]

    /// The ops that are in the tool only: a model does that work, and the app
    /// never shows it.
    private static let toolOnly: Set<String> = ["use skill", "run script"]

    /// Gives the tool over an empty registry in `mode`.
    ///
    /// - Parameter mode: The mode of the registry and the tool.
    /// - Returns: The tool.
    /// - Throws: Whatever the assembly of the tool throws.
    private static func tool(mode: ToolMode) throws -> SkillsCatalogTool {
        try SkillsTool.make(context: ResourceTestSupport.makeContext(roots: [], mode: mode))
    }

    /// The model view of the tool has the tool operations only, in each mode.
    @Test(arguments: [(ToolMode.open, openModelView), (ToolMode.sandboxed, sandboxedModelView)])
    func theModelViewHasTheToolOperationsOnly(mode: ToolMode, expected: [String]) throws {
        let tool = try Self.tool(mode: mode)

        #expect(tool.modelOperationDescriptors.map(\.opString) == expected)
    }

    /// The field view of the tool has each operation but the tool-only ones.
    @Test(arguments: [ToolMode.open, ToolMode.sandboxed])
    func theFieldViewHasEachOperationButTheToolOnlyOnes(mode: ToolMode) throws {
        let tool = try Self.tool(mode: mode)
        let expected = tool.operationDescriptors.map(\.opString).filter { !Self.toolOnly.contains($0) }

        #expect(tool.fieldOperationDescriptors.map(\.opString) == expected)
    }

    /// The group check gives no diagnostic for an operation that does not
    /// state its exposure.
    @Test(arguments: [ToolMode.open, ToolMode.sandboxed])
    func theGroupCheckGivesNoDiagnostic(mode: ToolMode) throws {
        let context = try ResourceTestSupport.makeContext(roots: [], mode: mode)
        let tool = try SkillsTool.make(context: context)
        let group = try SkillsGraph(registry: context.registry).catalogGroup

        #expect(GraphQLCatalogGroupConformance.diagnostics(group: group, tool: tool, noun: .skill) == [])
    }
}
