import Foundation
import FoundationModelsExtras

// MARK: - Objects

/// The `SkillScriptRun` object: the result of `run script`.
struct SkillsGraphScriptRun: Sendable {
    /// The id of the skill.
    let id: String

    /// The path of the script, relative to the skill directory.
    let path: String

    /// `completed`, `timed_out` or `failed`.
    let status: String

    /// The exit code of the process, or `nil` when it did not exit normally.
    let exitCode: Int?

    /// The time of the run, in milliseconds.
    let durationMs: Int

    /// The count of the lines of the output.
    let lines: Int

    /// The lines of the output, each `"{n}: {text}"`.
    let output: [String]

    /// Makes the object of one result of `run script`.
    ///
    /// - Parameter result: The result.
    init(_ result: RunScriptResult) {
        id = result.id
        path = result.path
        status = result.status
        exitCode = result.exitCode
        durationMs = result.durationMs
        lines = result.lines
        output = result.output
    }
}

// MARK: - Arguments

/// The `UseSkillInput` of `Mutation.useSkill`.
struct UseSkillInput: Codable, Sendable {
    /// The id of the skill.
    let id: ToolkitID

    /// The arguments of the skill, in order, or `nil` for none.
    let arguments: [String]?
}

/// The `RunScriptInput` of `Mutation.runScript`.
struct RunScriptInput: Codable, Sendable {
    /// The id of the skill.
    let id: ToolkitID

    /// The path of the script, in `scripts/` of the skill.
    let path: String

    /// The arguments of the script, in order, or `nil` for none.
    let arguments: [String]?

    /// The time limit of the run in seconds, or `nil` for no limit.
    let timeout: Int?
}

// MARK: - Resolvers

extension SkillsGraphResolver {
    /// Resolves `Mutation.useSkill`: runs `use skill` of the tool, with the
    /// context of the tool.
    ///
    /// The field is a mutation in each mode, because in the open mode the
    /// render runs the shell commands of the body. In the sandboxed mode the
    /// render starts no process.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The id and the arguments of the skill.
    /// - Returns: The text of `use skill`: the rendered body and the files of
    ///   the skill.
    /// - Throws: `EXTERNAL_CLIENT_READ_ONLY` for an external client, and
    ///   `NOT_FOUND` for an id that the tool cannot use.
    func useSkill(
        context: SkillsGraphContext, arguments: SkillsGraphInputArguments<UseSkillInput>
    ) async throws -> String {
        try context.refuseExternalClient()
        let input = arguments.input
        let id = input.id.text
        switch try await UseSkill(id: id, arguments: input.arguments).execute(in: toolContext) {
        case .success(let text):
            return text
        case .corrective:
            throw GraphQLToolkitError.notFound(kind: "skill", id: id)
        }
    }

    /// Resolves `Mutation.runScript`: runs `run script` of the tool, with the
    /// context and the three gates of the tool. The schema has the field
    /// only in the open mode.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The id, the path, the arguments and the time limit.
    /// - Returns: The result of the run.
    /// - Throws: `EXTERNAL_CLIENT_READ_ONLY` for an external client;
    ///   `NOT_FOUND` for an id that the tool cannot use or a script that no
    ///   layer holds; `INVALID_SKILL` for a path outside `scripts/` of the
    ///   skill or a file with no execute bit or shebang; `SCRIPT_REFUSED`
    ///   when a gate refuses the run.
    func runScript(
        context: SkillsGraphContext, arguments: SkillsGraphInputArguments<RunScriptInput>
    ) async throws -> SkillsGraphScriptRun {
        try context.refuseExternalClient()
        let input = arguments.input
        let id = input.id.text
        let run = RunScript(id: id, path: input.path, arguments: input.arguments, timeout: input.timeout)
        switch try await run.outcome(in: toolContext) {
        case .success(let result):
            return SkillsGraphScriptRun(result)
        case .failure(.notFound):
            throw GraphQLToolkitError.notFound(kind: Self.scriptNotFoundKind, id: "\(id)/\(input.path)")
        case .failure(.invalid(let message)):
            throw SkillsGraphError.invalidSkill(message: message)
        case .failure(.refused(let message)):
            throw SkillsGraphError.scriptRefused(message: message)
        }
    }

    /// The kind of the id in the `NOT_FOUND` error of `runScript`.
    private static let scriptNotFoundKind = "skill or script"
}
