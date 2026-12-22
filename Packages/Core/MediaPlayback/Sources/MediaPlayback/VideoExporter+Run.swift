import AVFoundation
import OSLog

extension VideoExporter {
    /// Runs `session` to its end: throws `.exportFailed` with its cause in the
    /// log, or `CancellationError` when the task around it was cancelled, which
    /// cancels the session itself (a save stopped by its viewer, #3111).
    ///
    /// ⚠️ **THE SESSION IS READ FROM TWO OTHER PLACES, AND ONLY WHERE THAT IS
    /// ALLOWED.** `AVAssetExportSession` is not `Sendable`; its `progress` may be
    /// read, and `cancelExport()` called, from any thread while it runs. Nothing
    /// else of it is touched until `export()` has returned.
    static func run(_ session: AVAssetExportSession, progress: (@Sendable (Double) -> Void)?) async throws {
        try Task.checkCancellation()
        nonisolated(unsafe) let running = session
        let watch = progress.map { hears in
            Task.detached(priority: .utility) {
                while !Task.isCancelled {
                    hears(Double(running.progress))
                    try? await Task.sleep(for: .milliseconds(150))
                }
            }
        }
        await withTaskCancellationHandler {
            await session.export()
        } onCancel: {
            running.cancelExport()
        }
        watch?.cancel()
        // Its last reading before the end, never after it.
        await watch?.value
        if session.status == .completed {
            progress?(1)
            return
        }
        try Task.checkCancellation()
        logFailure(of: session)
        throw VideoExportError.exportFailed
    }

    /// Names why a session failed (#1012): `.exportFailed` alone says nothing,
    /// and a failure seen once, on a loaded machine or in the field, is only
    /// worth anything with its cause. Its status, its error and the error
    /// under it, in the unified log (and the console under a debugger).
    private static func logFailure(of session: AVAssetExportSession) {
        let failure = session.error as NSError?
        let underlying = failure?.userInfo[NSUnderlyingErrorKey] as? NSError
        let status: Int = session.status.rawValue
        let reason: String = failure.map { "\($0.domain) \($0.code) \($0.localizedDescription)" } ?? "no error"
        let cause: String = underlying.map { "\($0.domain) \($0.code)" } ?? "none"
        exportLog.error("export failed: status \(status) \(reason, privacy: .public) under \(cause, privacy: .public)")
    }

    private static let exportLog = Logger(subsystem: "cn.wynn.core-platform-ios", category: "video-export")
}
