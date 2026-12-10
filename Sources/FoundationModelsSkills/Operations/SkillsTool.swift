import FoundationModels
import FoundationModelsExtras
import Operations

/// Builds the fused `skills` tool: `SearchSkill`, `ListSkill`, `UseSkill`,
/// `ShowSkill`, the three resource operations, the write operations
/// (`AddSkill`, `EditSkill`, `TrashSkill`, `RestoreSkill`, `EmptyTrash`,
/// `EnableSkill`, `DisableSkill`, `TagSkill`, `UntagSkill`),
/// and `ListDiagnostics`, presented to a model (or the CLI) as one
/// `SkillsCatalogTool` over one `OperationTool`.
///
/// Each operation states its exposure. A model sees the tool operations
/// only: `search skills`, `use skill`, `list resource`, `read resource` and
/// `run script`. The other operations are in the GraphQL group `skills` only,
/// and a model reaches them through the `graphql` tool.
///
/// The forgiving op/parameter resolution and the return-don't-throw retry
/// cap are inherited from the upstream `Operations` runtime. This type
/// supplies the operation set, the alias tables, and the catalog of the
/// tool description. The `id` field of the schema is a plain string.
public enum SkillsTool {
    /// The fused tool's model- and CLI-facing name.
    ///
    /// `SkillCatalogText` names the tool in the load instruction of a
    /// `search skills` or `list skills` answer.
    internal static let toolName = "skills"

    /// Builds the fused `skills` tool over `context`.
    ///
    /// The operations dispatch through `AnyOperation` against the shared
    /// `context`, in the order `search` / `list` / `use` / `show` / `list resource` /
    /// `read resource` / `run script` / `add skill` / `edit skill` / `trash
    /// skill` / `restore skill` / `empty trash` / `enable skill` / `disable
    /// skill` / `tag skill` / `untag skill` / `list diagnostics`. The fused
    /// schema's `op` enum and any unknown-operation corrective list the tool
    /// operations of this list, in this order.
    ///
    /// `context.mode` picks the set. In `ToolMode.open` the tool has all the
    /// operations. In `ToolMode.sandboxed` it has no `run script`: the App
    /// Sandbox does not let a script of a skill run, thus the schema, the
    /// unknown-operation corrective and the description do not name it.
    ///
    /// The description comes from the catalog one time, here:
    /// `context.registry.metadata()`, filtered by
    /// `context.visibilityPredicate`, in catalog order. The guidance lines of
    /// the group `skills` (`GraphQLCatalogGroup.toolGuidance(operations:)`)
    /// come before the catalog: Extras makes them from the group and the
    /// operations of the tool, thus no line names a GraphQL-only operation by
    /// hand. A hot reload does not
    /// change it, and it does not change the schema. The `id` field of the
    /// schema is a plain string, thus a skill that a hot reload adds loads
    /// with `use skill` in the same session. See `SkillsCatalogTool`.
    ///
    /// The tool gets `context.catalogNoticeBoard`. Thus each tool made from
    /// one context shares one board, and a session learns of a reload from
    /// the one notice that `context.catalogNoticeFollower` posts there.
    ///
    /// The tool also gets the `skills` GraphQL endpoint (`SkillsGraph`) over
    /// `context.registry`, made one time here. Each copy and each fork of
    /// the tool gives that same endpoint through `GraphQLEndpointTool`.
    ///
    /// - Parameters:
    ///   - context: The shared context every operation's `execute(in:)` runs
    ///     against.
    ///   - catalogCharacterLimit: The most characters the catalog list of
    ///     the description may have, from the host, which knows the context
    ///     of its model. Defaults to `nil`: the list has no limit, and gives
    ///     each skill with its full description. See `SkillsToolDescription`
    ///     for the steps that make a large catalog fit a limit.
    /// - Returns: The fused `skills` tool, ready to register on a
    ///   `LanguageModelSession`. A command-line host drives
    ///   `SkillsCatalogTool.operationTool`.
    /// - Throws: `SchemaFusionError.reservedParameterName` if an operation
    ///   declares a parameter colliding with the `op` discriminator (not
    ///   expected for this fixed operation set, but propagated per
    ///   `OperationTool.init`'s contract); rethrows `GenerationSchema.SchemaError`
    ///   on any other schema-fusion failure, and an error of the GraphQL
    ///   schema builder from `SkillsGraph.init(context:descriptors:)`.
    public static func make(
        context: SkillsToolContext, catalogCharacterLimit: Int? = nil
    ) throws -> SkillsCatalogTool {
        let catalog = context.visibleSkills
        let descriptors = try operationDescriptors(for: context)
        let skillsGraph = try SkillsGraph(context: context, descriptors: descriptors)
        let groupGuidance = skillsGraph.catalogGroup.toolGuidance(operations: descriptors)
        return try SkillsCatalogTool(
            context: context, name: toolName,
            description: SkillsToolDescription.make(
                catalog: catalog, characterLimit: catalogCharacterLimit, groupGuidance: groupGuidance),
            operations: operations(for: context.mode),
            resolver: makeResolver(), skillIDs: catalog.map(\.id), skillsGraph: skillsGraph)
    }

    /// The descriptors of the operations of the tool in the mode of
    /// `context`, with the facts of each operation and the aliases of its
    /// parameters: for an endpoint that a caller makes with no tool
    /// (`SkillsGraph(registry:)`), and for the endpoint and the guidance lines
    /// of `make(context:)`, which it needs before the tool exists.
    ///
    /// - Parameter context: The context of the tool.
    /// - Returns: The descriptors, in schema order.
    /// - Throws: The error of the schema fusion of `OperationTool`.
    internal static func operationDescriptors(for context: SkillsToolContext) throws -> [OperationDescriptor] {
        try OperationTool(
            name: toolName, description: "", context: context, operations: operations(for: context.mode),
            resolver: makeResolver()
        ).operationDescriptors
    }

    /// The descriptors of the operations of the tool in `mode`, with no
    /// context and no tool: for the schema-only group
    /// (`SkillsGraph.schemaOnlyGroup(mode:)`), which opens no registry. They
    /// are the descriptors of `operationDescriptors(for:)` for a context in
    /// the same mode.
    ///
    /// - Parameter mode: The mode of the tools of the host.
    /// - Returns: The descriptors, in schema order.
    internal static func operationDescriptors(for mode: ToolMode) -> [OperationDescriptor] {
        OperationDescriptor.descriptors(of: operations(for: mode), resolver: makeResolver())
    }

    /// The operations of the tool in `mode`, in schema order.
    ///
    /// - Parameter mode: The mode of the tools of the host, which is also the
    ///   mode of the registry.
    /// - Returns: All the operations in `ToolMode.open`. In
    ///   `ToolMode.sandboxed`, each one but `RunScript`, with
    ///   `SandboxedUseSkill` in place of `UseSkill`.
    private static func operations(for mode: ToolMode) -> [AnyOperation<SkillsToolContext>] {
        operations(for: mode, erasing: PlainOperationEraser())
    }

    /// The operations of the tool in `mode`, in schema order, each one
    /// erased by `eraser`. The tool and the command line read this one list.
    ///
    /// - Parameters:
    ///   - mode: The mode of the tools of the host, which is also the mode of
    ///     the registry.
    ///   - eraser: Erases each operation type.
    /// - Returns: All the operations in `ToolMode.open`. In
    ///   `ToolMode.sandboxed`, each one but `RunScript`, with
    ///   `SandboxedUseSkill` in place of `UseSkill`.
    internal static func operations(
        for mode: ToolMode, erasing eraser: some SkillsOperationEraser
    ) -> [AnyOperation<SkillsToolContext>] {
        let scriptOperations = mode == .open ? [eraser.erase(RunScript.self)] : []
        let useOperation = mode == .open ? eraser.erase(UseSkill.self) : eraser.erase(SandboxedUseSkill.self)
        return [
            eraser.erase(SearchSkill.self),
            eraser.erase(ListSkill.self),
            useOperation,
            eraser.erase(ShowSkill.self),
            eraser.erase(ListResource.self),
            eraser.erase(ReadResource.self),
        ] + scriptOperations + [
            eraser.erase(AddSkill.self),
            eraser.erase(EditSkill.self),
            eraser.erase(TrashSkill.self),
            eraser.erase(RestoreSkill.self),
            eraser.erase(EmptyTrash.self),
            eraser.erase(EnableSkill.self),
            eraser.erase(DisableSkill.self),
            eraser.erase(TagSkill.self),
            eraser.erase(UntagSkill.self),
            eraser.erase(ListDiagnostics.self),
        ]
    }

    /// Builds the forgiving resolver `make(context:)` fuses the tool with.
    ///
    /// The resolver infers a missing `op` from the keys of the payload
    /// (^vm78pnz). A model call resolves over the tool operations only (the
    /// model view of `OperationTool`), thus an inferred call never runs an
    /// operation of the GraphQL group only, and never writes a skill. A model
    /// sends `{"id": "kanban"}` with no `op` to load a skill, and those keys
    /// fit `use skill` and `list resource`. `defaultOp` settles that tie on
    /// `use skill`.
    ///
    /// The names and the aliases come from `NounAliasTable.skill`, the table
    /// that `SkillsGraph` reads too. The words as given win over an alias,
    /// and a noun matches in the singular and in the plural. Thus `read
    /// resource` needs no entry of its own, although the resolver has a
    /// default alias for `read`.
    ///
    /// - Returns: A resolver over the table of the noun `skill`, with
    ///   `nounAliases`, and with `use skill` as the op of an
    ///   op-less payload that fits several operations.
    internal static func makeResolver() -> OperationResolver {
        OperationResolver(
            nouns: [.skill], nounAliases: nounAliases, defaultOp: UseSkill.opString)
    }

    /// The noun aliases of the other nouns of this tool: `file` →
    /// `resource`, since each resource of a skill is a file, thus `read file`
    /// is `read resource` and `list file` is `list resource`. No other noun
    /// here is a file.
    private static let nounAliases: [String: String] = ["file": ReadResource.noun]
}

/// Erases one operation type of the `skills` tool to an
/// `AnyOperation<SkillsToolContext>`: as it is for the tool, or wrapped for
/// the command line (`SkillCommandEraser`).
internal protocol SkillsOperationEraser {
    /// Erases `type`.
    ///
    /// - Parameter type: The operation type.
    /// - Returns: The type-erased operation.
    func erase<Operation: OperationDefinition>(
        _ type: Operation.Type
    ) -> AnyOperation<SkillsToolContext> where Operation.Context == SkillsToolContext
}

/// Erases each operation type as it is, for the tool.
internal struct PlainOperationEraser: SkillsOperationEraser {
    /// Erases `type` as it is.
    ///
    /// - Parameter type: The operation type.
    /// - Returns: The type-erased operation.
    internal func erase<Operation: OperationDefinition>(
        _ type: Operation.Type
    ) -> AnyOperation<SkillsToolContext> where Operation.Context == SkillsToolContext {
        AnyOperation(type)
    }
}
