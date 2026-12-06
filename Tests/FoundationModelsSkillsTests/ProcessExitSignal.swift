import Darwin
import Foundation

/// Waits for the end of a process that is not a child of the test process.
enum ProcessExitSignal {
    /// Waits until the process `pid` is gone.
    ///
    /// The kernel gives the signal: `kqueue` with `NOTE_EXIT`, with no time
    /// limit. A process that ended before the call gives `ESRCH` at once. The
    /// time limit of the test cancels a case whose process does not end. The
    /// cancel kills the process, thus the wait ends.
    ///
    /// - Parameter pid: The process to wait for.
    /// - Throws: The `POSIXError` of a system call.
    static func wait(for pid: pid_t) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                DispatchQueue.global().async {
                    continuation.resume(with: Result { try block(until: pid) })
                }
            }
        } onCancel: {
            _ = kill(pid, SIGKILL)
        }
        try Task.checkCancellation()
    }

    /// Blocks the thread until the process `pid` is gone.
    ///
    /// - Parameter pid: The process to wait for.
    /// - Throws: The `POSIXError` of a system call.
    private static func block(until pid: pid_t) throws {
        let queue = kqueue()
        guard queue >= 0 else { throw currentError() }
        defer { close(queue) }
        var change = kevent(
            ident: UInt(pid), filter: Int16(EVFILT_PROC), flags: UInt16(EV_ADD | EV_ONESHOT),
            fflags: NOTE_EXIT, data: 0, udata: nil)
        var event = kevent()
        var count = kevent(queue, &change, 1, &event, 1, nil)
        while count < 0, errno == EINTR {
            count = kevent(queue, &change, 1, &event, 1, nil)
        }
        guard count > 0 else { throw currentError() }
        if Int32(event.flags) & EV_ERROR != 0, event.data != Int(ESRCH) {
            throw POSIXError(POSIXErrorCode(rawValue: Int32(event.data)) ?? .EINVAL)
        }
    }

    /// The error of the last system call.
    ///
    /// - Returns: The error for `errno`.
    private static func currentError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EINVAL)
    }
}
