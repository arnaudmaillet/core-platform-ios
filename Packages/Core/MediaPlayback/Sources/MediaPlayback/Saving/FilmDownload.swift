import Foundation

/// Downloads a clip into a file of ours (`UploadMediaFile`), for a save (#3111).
///
/// Playback streams a clip by ranges and may hold only part of it, so a save
/// asks for the whole file.
public enum FilmDownload {
    public static let run: MediaSaver.Download = { url, progress in
        let watcher = ProgressWatcher(progress)
        let (landed, response) = try await URLSession.shared.download(from: url, delegate: watcher)
        withExtendedLifetime(watcher) {}
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        // AVFoundation reads a file by its extension.
        let named = url.pathExtension.lowercased()
        let kind = ["mp4", "mov", "m4v"].contains(named) ? named : "mp4"
        let kept = UploadMediaFile(prefix: "saved", pathExtension: kind)
        try FileManager.default.moveItem(at: landed, to: kept.url)
        return kept
    }

    /// ⚠️ **THE TASK'S OWN `progress`, BECAUSE THE DELEGATE IS NEVER TOLD.** An
    /// `async` download calls none of `URLSessionDownloadDelegate`'s progress
    /// methods; its task still counts its bytes.
    private final class ProgressWatcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        // `@unchecked`: `observation` is written once, before the task starts.
        private let hears: @Sendable (Double) -> Void
        private var observation: NSKeyValueObservation?

        init(_ hears: @escaping @Sendable (Double) -> Void) {
            self.hears = hears
        }

        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            let hears = hears
            observation = task.progress.observe(\.fractionCompleted) { @Sendable progress, _ in
                hears(progress.fractionCompleted)
            }
        }
    }
}
