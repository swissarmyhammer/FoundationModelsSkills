import FoundationModels
import FoundationModelsExtras
import Operations

/// The fused `skills` tool that `SkillsTool.make` gives a host: the
/// skill operations, with the visible catalog in the description.
///
/// A model reads the name, the description, and the schema of a tool before
/// it plans. This tool fills them as follows:
///
/// - `description` holds each visible skill with its description, and the
///   rule to load each skill that helps with the task
///   (`SkillsToolDescription`).
/// - `parameters` is the fused schema of the operations
///   (`SkillsToolSchema`). The `id` field is a plain string, not an enum of
///   the visible skill ids.
///
/// Both are fixed when the tool is made, thus the schema stays the same for
/// the whole session. A hot reload does not rebuild this tool. Each
/// operation reads the live registry at call time, thus a skill that a hot
/// reload adds is found by `search skills` and loads with `use skill` in the
/// same session. An id that is not usable gets a corrective that names the
/// closest usable ids and the `search skills` call (`UnusableSkillID`).
///
/// Each call goes to `operationTool`, the `OperationTool` of the
/// `Operations` runtime. It resolves the payload, dispatches the operation,
/// and keeps the retry cap.
///
/// The answers of `search skills`, `list skills`, `use skill`, `show skill`,
/// `add skill`, `edit skill`, `trash skill`, `restore skill`, `empty trash`, `enable skill`, `disable skill`,
/// `tag skill`, `untag skill` and `list diagnostics` are plain text: the lines of the skills with the
/// load instruction, the rendered body of the skill, the fields of a skill,
/// the sentence of a write, the lines of the diagnostics, or a corrective
/// sentence. The runtime encodes each one as a
/// JSON string, and this tool gives the decoded text (`PlainTextOperations`).
/// The answer of each resource operation is JSON, as the runtime gives it.
public struct SkillsCatalogTool: Tool {
    /// The raw payload: an `op` and the fields of one operation.
    public typealias Arguments = GeneratedContent

    /// The plain text of a skill operation, the JSON output of a resource
    /// operation, or a corrective message.
    public typealias Output = String

    /// The tool that resolves and dispatches each call.
    ///
    /// A command-line host gives it to `OperationCLIDriver`, which reads the
    /// operations from it.
    public let operationTool: OperationTool<SkillsToolContext>

    /// The ids of the skills that were visible when the tool was made, in
    /// catalog order: the skills of `description`.
    ///
    /// The schema does not read them. The `id` field of `parameters` is a
    /// plain string, thus `use skill` also takes a skill that a hot reload
    /// adds later.
    public let skillIDs: [String]

    /// The fused schema of the operations, with a plain string `id` field.
    public let parameters: GenerationSchema

    /// The board that the catalog-change notices of the skills catalog go
    /// to: the board of the tool context.
    ///
    /// Each session that mounts this tool with `ToolMounting.makeWrapped`
    /// joins it. A child session that gets this tool joins it as well.
    public let catalogNoticeBoard: CatalogNoticeBoard

    /// The `skills` GraphQL endpoint over the registry of the tool context.
    ///
    /// `SkillsTool.make(context:)` makes it one time. The tool is a value
    /// type, thus each copy and each fork holds this same instance, and a
    /// host gets one endpoint for the registry.
    private let skillsGraph: SkillsGraph

    /// Finds the operation that each payload resolves to, and decodes the
    /// answer of each operation whose answer is plain text.
    private let plainTextOperations: PlainTextOperations

    /// The context of `operationTool`, which
    /// `with(templateContext:)` copies with a registry view.
    private let context: SkillsToolContext

    /// The search agent of the tool. Internal, for `@testable` access only:
    /// a test waits for its embed.
    var searchAgent: SkillSearchAgent {
        context.searchAgent
    }

    /// The resolver of `operationTool`, which `with(templateContext:)`
    /// gives to the tool of each run.
    private let resolver: OperationResolver

    /// Builds `operationTool` over `context` and the schema of its
    /// operations: the one assembly of `SkillsTool.make(context:)` and of
    /// `with(templateContext:)`.
    ///
    /// - Parameters:
    ///   - context: The context of every operation. Its board becomes
    ///     `catalogNoticeBoard`.
    ///   - name: The name of the tool.
    ///   - description: The description of the tool.
    ///   - operations: The operations of the tool, in schema order.
    ///   - resolver: The resolver that resolves and dispatches each call. It
    ///     also finds the operation of each payload for
    ///     `PlainTextOperations`, with the same rules as the dispatch.
    ///   - includesSchemaInInstructions: Whether FoundationModels puts
    ///     `parameters` into the prompt.
    ///   - skillIDs: The visible skill ids, in catalog order.
    ///   - skillsGraph: The `skills` GraphQL endpoint over the registry of
    ///     `context`.
    /// - Throws: Whatever `OperationTool.init`,
    ///   `SkillsToolSchema.make(name:operations:)` or
    ///   `PlainTextOperations.init(mirroring:resolver:)` throws.
    internal init(
        context: SkillsToolContext, name: String, description: String, operations: [AnyOperation<SkillsToolContext>],
        resolver: OperationResolver, includesSchemaInInstructions: Bool = true, skillIDs: [String],
        skillsGraph makeSkillsGraph: ([OperationDescriptor]) throws -> SkillsGraph
    ) throws {
        let operationTool = try OperationTool(
            name: name, description: description, context: context, operations: operations, resolver: resolver,
            includesSchemaInInstructions: includesSchemaInInstructions)
        self.operationTool = operationTool
        // The endpoint names the operations of this tool in its field marks:
        // it gets the descriptors of this one schema fusion.
        let skillsGraph = try makeSkillsGraph(operationTool.operationDescriptors)
        self.context = context
        self.resolver = resolver
        self.skillIDs = skillIDs
        catalogNoticeBoard = context.catalogNoticeBoard
        self.skillsGraph = skillsGraph
        parameters = try SkillsToolSchema.make(name: operationTool.name, operations: operationTool.modelOperations)
        plainTextOperations = try PlainTextOperations(
            mirroring: operationTool.operations, inTool: operationTool.name, resolver: resolver)
        // The marks of the endpoint come from its group and this tool.
        skillsGraph.deriveFieldMarks(from: operationTool)
    }

    /// The model-facing and command-line name of the tool: `skills`.
    public var name: String {
        operationTool.name
    }

    /// The description the model reads: the fixed sentences and the catalog.
    public var description: String {
        operationTool.description
    }

    /// Whether FoundationModels puts `parameters` into the prompt. The same
    /// value as `operationTool`.
    public var includesSchemaInInstructions: Bool {
        operationTool.includesSchemaInInstructions
    }

    /// Every operation of the tool, in tool order.
    public var operations: [AnyOperation<SkillsToolContext>] {
        operationTool.operations
    }

    /// Gives this tool for one agent run: each skill that the run loads
    /// renders with `templateContext`.
    ///
    /// The tool of the run shares the search agent (its index and its
    /// embedder), the reload follow, the notice board, the `skills` GraphQL
    /// endpoint, the description and the schema of this tool. Only the
    /// registry of its context changes, to
    /// `SkillsRegistry.with(templateContext:)`, thus `use skill` and each
    /// other render of the run interpolate `templateContext` in place of
    /// the template values of the registry. The description stays the one
    /// of this tool, as the catalog of the time the tool was made.
    ///
    /// - Parameter templateContext: The template values of the run. They
    ///   replace the template values of the registry; they do not merge.
    /// - Returns: The tool of the run.
    /// - Throws: Whatever the assembly of the tool throws: the schema
    ///   errors that this tool already passed when it was made.
    public func with(templateContext: [String: TemplateValue]) throws -> SkillsCatalogTool {
        try SkillsCatalogTool(
            context: context.replacingRegistry(context.registry.with(templateContext: templateContext)),
            name: operationTool.name, description: operationTool.description, operations: operationTool.operations,
            resolver: resolver, includesSchemaInInstructions: operationTool.includesSchemaInInstructions,
            skillIDs: skillIDs, skillsGraph: { [skillsGraph] _ in skillsGraph })
    }

    /// Resolves `arguments` to one operation and dispatches it through
    /// `operationTool`.
    ///
    /// - Parameter arguments: The payload of the model or the command line.
    /// - Returns: The plain text of a skill operation, the JSON output of a
    ///   resource operation, or a corrective message. An op that names a
    ///   marketplace gets the sentence of `MarketplaceOperationRefusal`.
    /// - Throws: Whatever `OperationTool.call(arguments:)` throws.
    public func call(arguments: GeneratedContent) async throws -> String {
        if let refusal = MarketplaceOperationRefusal(arguments: arguments) {
            return refusal.description
        }
        return try await dispatchAsPlainText(arguments, through: operationTool.call(arguments:))
    }

    /// Dispatches `arguments` with `dispatch`, and gives the answer as plain
    /// text when the payload names an operation whose answer is plain text
    /// (`PlainTextOperations`).
    ///
    /// `call(arguments:)` and `perform(_:)` dispatch through a different
    /// method of `operationTool`. Both then decode the answer here, thus the
    /// two entry points cannot give a different answer for one payload.
    ///
    /// - Parameters:
    ///   - arguments: The payload of the model or the command line.
    ///   - dispatch: The method of `operationTool` that dispatches the
    ///     payload.
    /// - Returns: The plain text of a skill operation, the JSON output of a
    ///   resource operation, or a corrective message.
    /// - Throws: Whatever `dispatch` throws.
    private func dispatchAsPlainText(
        _ arguments: GeneratedContent, through dispatch: (GeneratedContent) async throws -> String
    ) async throws -> String {
        let answer = try await dispatch(arguments)
        return await plainTextOperations.text(of: answer, for: arguments)
    }
}

/// A child session gets the same tool. `SkillsCatalogTool` is a value type,
/// and `SkillsToolContext` is not a `ForkableContext`, thus the default
/// `forked()`, which gives back `self`, is what `operationTool.forked()`
/// gives too: the same context, shared.
extension SkillsCatalogTool: ForkableTool {}

/// The description lists the catalog of the time the tool was made, and never
/// changes. A reload of the catalog reaches each session that mounted the
/// tool as one notice on `catalogNoticeBoard` (`SkillsCatalogNoticeFollower`).
extension SkillsCatalogTool: CatalogNoticing {}

/// A host finds the `skills` GraphQL endpoint with
/// `tool as? any GraphQLEndpointTool`, and serves it to its clients. The
/// model never sends GraphQL to this tool: it calls the skill operations, and
/// the endpoint reads the same registry.
extension SkillsCatalogTool: GraphQLEndpointTool {
    /// The endpoints of the tool: a list of one, the `skills` endpoint.
    public var graphQLEndpoints: [any GraphQLEndpoint] {
        [skillsGraph]
    }
}

/// A host that composes the one GraphQL namespace finds the group `skills`
/// with `tool as? any GraphQLCatalogGroupProviding`
/// (`SkillsGraph.catalogGroup`).
extension SkillsCatalogTool: GraphQLCatalogGroupProviding {
    /// The groups of the tool: a list of one, the group `skills`.
    public var graphQLGroups: [GraphQLCatalogGroup] {
        [skillsGraph.catalogGroup]
    }
}

/// A host that holds only `any Tool` gets the operations of this tool as
/// descriptors, and dispatches one operation with `perform(_:)`, through
/// `operationTool`.
extension SkillsCatalogTool: OperationDescribing {
    /// One descriptor for each operation, in tool order.
    public var operationDescriptors: [OperationDescriptor] {
        operationTool.operationDescriptors
    }

    /// Dispatches one operation through `operationTool` and throws each
    /// refusal.
    ///
    /// - Parameter arguments: The payload with the `op` key and the fields
    ///   of one operation.
    /// - Returns: The plain text of a skill operation, or the JSON output of
    ///   a resource operation.
    /// - Throws: `MarketplaceOperationRefusal` for an op that names a
    ///   marketplace, or whatever `OperationTool.perform(_:)` throws.
    public func perform(_ arguments: GeneratedContent) async throws -> String {
        if let refusal = MarketplaceOperationRefusal(arguments: arguments) {
            throw refusal
        }
        return try await dispatchAsPlainText(arguments, through: operationTool.perform)
    }
}
