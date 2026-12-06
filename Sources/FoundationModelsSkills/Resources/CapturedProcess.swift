import Foundation
import FoundationModelsExtras

/// One ended process, with its full merged stdout and stderr in a temporary
/// file.
///
/// `RunScript` and `ShellInjection` each start their process here. The process
/// writes the file itself, thus the output has no limit, and a process that
/// writes without end does not use the memory of the host.
///
/// The run ends when the process ends. A process that it left in the
/// background continues, and its later output is not in the text.
internal struct CapturedProcess {
    /// How the process ended, how long it ran, and the length of its output.
    internal let outcome: ProcessRunner.FileOutcome

    /// The file with the output. The caller deletes it with
    /// `deleteOutputFile()`.
    internal let outputFile: URL

    /// Runs `executable` in its own process group, and waits for its end.
    ///
    /// The pid stands in `ProcessRegistry.global` while the process runs. The
    /// timeout, and a cancel of the task, kill the whole group with `SIGKILL`.
    ///
    /// - Parameters:
    ///   - executable: The file to exec.
    ///   - arguments: The positional arguments.
    ///   - workingDirectory: The working directory of the process.
    ///   - timeout: How long the process can run, or `nil` for no timeout.
    /// - Returns: The ended process.
    /// - Throws: `ProcessRunner.Failure` when the run itself failed, and
    ///   `CancellationError` when a cancel killed a run with no timeout. No
    ///   file stays after an error.
    internal static func run(
        executable: URL, arguments: [String], workingDirectory: URL, timeout: Duration?
    ) async throws -> CapturedProcess {
        let outputFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("skill-output-\(UUID().uuidString).txt")
        do {
            let outcome = try await ProcessRunner.run(
                executable: executable, arguments: arguments, workingDirectory: workingDirectory, timeout: timeout,
                outputFile: outputFile)
            return CapturedProcess(outcome: outcome, outputFile: outputFile)
        } catch {
            try? FileManager.default.removeItem(at: outputFile)
            throw error
        }
    }

    /// Reads the output.
    ///
    /// - Returns: The full output. Bytes that are not UTF-8 become the
    ///   replacement character.
    /// - Throws: The error of the file read.
    internal func outputText() throws -> String {
        String(decoding: try Data(contentsOf: outputFile), as: UTF8.self)
    }

    /// Deletes the file with the output.
    internal func deleteOutputFile() {
        try? FileManager.default.removeItem(at: outputFile)
    }
}
