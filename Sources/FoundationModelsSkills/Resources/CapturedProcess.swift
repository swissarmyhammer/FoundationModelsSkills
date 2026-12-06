import Foundation
import FoundationModelsExtras

/// A folder for the output files of processes.
///
/// The host gives the folder with `ToolContext.toolOutputFolder`, and removes
/// it. With no folder of the host, the folder has a unique name in the
/// temporary folder of the user, and the release of this object deletes it
/// with each file in it. After a crash, or an exit with no release, that
/// folder stays, and no later run deletes it.
///
/// `ToolOutputFile` of `FoundationModelsExtras` makes the folder at the first
/// run. The output of a script can have secrets, thus only the user can open
/// that folder.
internal final class ProcessOutputFolder: Sendable {
    /// The folder.
    internal let url: URL

    /// Whether the release of this object deletes the folder.
    private let isTemporary: Bool

    /// Creates a temporary folder, which the release of this object deletes.
    internal init() {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("skill-output-\(UUID().uuidString)", isDirectory: true)
        isTemporary = true
    }

    /// Creates the view of a folder of the host, which only the host removes.
    ///
    /// - Parameter url: The folder of the host.
    private init(ofHost url: URL) {
        self.url = url
        isTemporary = false
    }

    /// Gives the folder for a process of the current call.
    ///
    /// - Parameter fallback: The folder when the host gives none.
    /// - Returns: The folder of the host, or `fallback`.
    internal static func current(
        otherwise fallback: @autoclosure () -> ProcessOutputFolder
    ) -> ProcessOutputFolder {
        ToolContext.current?.toolOutputFolder.map(ProcessOutputFolder.init(ofHost:)) ?? fallback()
    }

    /// Deletes a temporary folder with each file in it.
    deinit {
        guard isTemporary else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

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
    /// `deleteOutputFile()`, or keeps it until the release of `folder`.
    internal let outputFile: URL

    /// The folder of `outputFile`. The file is there as long as an owner keeps
    /// this object.
    private let folder: ProcessOutputFolder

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
    ///   - folder: The folder of the output file.
    ///   - label: The start of the name of the output file, for a person.
    /// - Returns: The ended process.
    /// - Throws: `ProcessRunner.Failure` when the run itself failed, and
    ///   `CancellationError` when a cancel killed a run with no timeout.
    ///   Also the `POSIXError` of the creation of the folder. No file stays after an
    ///   error.
    internal static func run(
        executable: URL, arguments: [String], workingDirectory: URL, timeout: Duration?,
        folder: ProcessOutputFolder, label: String
    ) async throws -> CapturedProcess {
        let outputFile = try ToolOutputFile.newPath(in: folder.url, named: label)
        do {
            let outcome = try await ProcessRunner.run(
                executable: executable, arguments: arguments, workingDirectory: workingDirectory, timeout: timeout,
                outputFile: outputFile)
            return CapturedProcess(outcome: outcome, outputFile: outputFile, folder: folder)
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
        try withExtendedLifetime(folder) {
            String(decoding: try Data(contentsOf: outputFile), as: UTF8.self)
        }
    }

    /// Deletes the file with the output.
    internal func deleteOutputFile() {
        try? FileManager.default.removeItem(at: outputFile)
    }
}
