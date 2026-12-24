import CoreModels
import Foundation
import Synchronization

/// Sends a post's bytes through a background `URLSession` (#3107): the system
/// carries the upload on when the app is left, waits for the network by itself,
/// and wakes the app when the bytes are in.
///
/// ⚠️ A TASK OUTLIVES ITS CALLER. The process may be gone when an upload ends,
/// and the next one asks for the same bytes again: an upload to the same object
/// still running is joined, and one that ended with nobody waiting hands its
/// answer to the next caller, instead of sending everything twice. "The same"
/// is the object and the size: the address is signed again for every ticket.
///
/// ⚠️ BEGIN EVERYTHING BEFORE THE APP IS LEFT. An upload begun while the app is
/// in the background is `isDiscretionary` whatever its configuration says: iOS
/// sends it when it likes, which may be when the app is opened again.
///
/// ⚠️ ONE INSTANCE PER IDENTIFIER PER PROCESS, or two sessions fight over the
/// same tasks: the app builds one (`AppContainer.postUploads`).
public final class BackgroundMediaUploadTransport: NSObject, MediaUploadTransport, @unchecked Sendable {
    public static let identifier = "cn.wynn.core-platform-ios.post-uploads"

    private struct Caller {
        let answer: CheckedContinuation<String, any Error>
        let progress: MediaUploadProgress
    }

    private struct Upload {
        var waiting: [UUID: Caller] = [:]
        var body = Data()
        /// A copy of bytes that came in memory, ours to remove.
        var file: URL?
    }

    private struct State {
        /// The uploads running, by `key(for:size:)`, those of a former process
        /// included.
        var running: [String: Upload] = [:]
        /// The answers nobody was there to hear.
        var unheard: [String: String] = [:]
        var tasks: [String: URLSessionTask] = [:]
        var hasJoinedTheSession = false
        var onIdle: (@MainActor () -> Void)?
    }

    private let hostRewrite: HostRewrite?
    private let state = Mutex(State())
    // Set once, at the end of init: the session needs its delegate.
    private var session: URLSession!

    /// - Parameter configuration: the background one by default; a test gives a
    ///   plain one, over a stubbed protocol.
    public init(hostRewrite: HostRewrite? = nil, configuration: URLSessionConfiguration? = nil) {
        self.hostRewrite = hostRewrite
        super.init()
        let configuration = configuration ?? {
            let background = URLSessionConfiguration.background(withIdentifier: Self.identifier)
            // Asked for by someone who is waiting for their post.
            background.isDiscretionary = false
            background.sessionSendsLaunchEvents = true
            return background
        }()
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    /// The system woke the app for this session: `done` is called once every
    /// event was delivered (`application(_:handleEventsForBackgroundURLSession:)`).
    public func handleEvents(_ done: @escaping @MainActor () -> Void) {
        state.withLock { $0.onIdle = done }
    }

    // MARK: - MediaUploadTransport

    public func upload(_ data: Data, using ticket: MediaUploadTicket) async throws -> String {
        try await upload(data, using: ticket) { _ in }
    }

    public func upload(fileURL: URL, using ticket: MediaUploadTicket) async throws -> String {
        try await upload(fileURL: fileURL, using: ticket) { _ in }
    }

    public func upload(
        _ data: Data, using ticket: MediaUploadTicket, progress: @escaping MediaUploadProgress
    ) async throws -> String {
        guard data.count <= ticket.maxSizeBytes else {
            throw MediaUploadError.payloadTooLarge(limit: ticket.maxSizeBytes)
        }
        // A background session only uploads from a file.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("upload-\(UUID().uuidString)")
        try data.write(to: file, options: .atomic)
        return try await send(file, size: UInt64(data.count), using: ticket, isOurs: true, progress: progress)
    }

    public func upload(
        fileURL: URL, using ticket: MediaUploadTicket, progress: @escaping MediaUploadProgress
    ) async throws -> String {
        let size = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? UInt64) ?? nil
        guard let size else {
            throw MediaUploadError.transport("could not read \(fileURL.lastPathComponent)")
        }
        guard size <= ticket.maxSizeBytes else {
            throw MediaUploadError.payloadTooLarge(limit: ticket.maxSizeBytes)
        }
        return try await send(fileURL, size: size, using: ticket, isOurs: false, progress: progress)
    }

    private func send(
        _ file: URL, size: UInt64, using ticket: MediaUploadTicket, isOurs: Bool,
        progress: @escaping MediaUploadProgress
    ) async throws -> String {
        await joinTheSession()
        let key = Self.key(for: ticket.uploadURL, size: size)
        let caller = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let request = MediaUploadRequest.make(for: ticket, hostRewrite: hostRewrite)
                let task: URLSessionTask? = state.withLock { state in
                    if let etag = state.unheard.removeValue(forKey: key) {
                        PublishTrace.note("\(Self.name(key)): was in already")
                        continuation.resume(returning: etag)
                        return nil
                    }
                    if state.running[key] != nil {
                        PublishTrace.note("\(Self.name(key)): on its way already, joined")
                        state.running[key]?.waiting[caller] = Caller(answer: continuation, progress: progress)
                        return nil
                    }
                    let task = session.uploadTask(with: request, fromFile: file)
                    task.taskDescription = key
                    state.running[key] = Upload(
                        waiting: [caller: Caller(answer: continuation, progress: progress)], file: isOurs ? file : nil
                    )
                    state.tasks[key] = task
                    return task
                }
                if let task {
                    PublishTrace.note("\(Self.name(key)): begins, \(size) bytes")
                    task.resume()
                } else if isOurs {
                    try? FileManager.default.removeItem(at: file)
                }
                // Cancelled before it was in line: `onCancel` found nothing.
                if Task.isCancelled { giveUp(key, caller) }
            }
        } onCancel: {
            giveUp(key, caller)
        }
    }

    /// The caller went: so does its upload, unless another is waiting for it.
    private func giveUp(_ key: String, _ caller: UUID) {
        let (left, task) = state.withLock { state in
            let left = state.running[key]?.waiting.removeValue(forKey: caller)
            let isAlone = left != nil && state.running[key]?.waiting.isEmpty == true
            return (left, isAlone ? state.tasks[key] : nil)
        }
        left?.answer.resume(throwing: URLError(.cancelled))
        task?.cancel()
    }

    /// Finds what a former process left running, once.
    private func joinTheSession() async {
        guard !state.withLock({ $0.hasJoinedTheSession }) else { return }
        let tasks = await session.allTasks
        state.withLock { state in
            guard !state.hasJoinedTheSession else { return }
            state.hasJoinedTheSession = true
            for task in tasks where task.state == .running || task.state == .suspended {
                guard let key = task.taskDescription, state.running[key] == nil else { continue }
                state.running[key] = Upload()
                state.tasks[key] = task
            }
        }
    }

    /// The object an address uploads to, whatever signed it, and how much.
    static func key(for url: URL, size: UInt64) -> String {
        "\(url.host() ?? "")\(url.path()):\(size)"
    }

    /// The object's own name, without where it is kept.
    private static func name(_ key: String) -> String {
        "upload " + (key.split(separator: "/").last ?? "")
    }
}

extension BackgroundMediaUploadTransport: URLSessionDataDelegate {
    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let key = dataTask.taskDescription else { return }
        state.withLock { $0.running[key]?.body.append(data) }
    }

    public func urlSession(
        _ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard let key = task.taskDescription else { return }
        // The first piece of a body, and a second first piece when the system
        // starts it over: a change of network, a server that went.
        if totalBytesSent == bytesSent { PublishTrace.note("\(Self.name(key)): first bytes gone") }
        let waiting = state.withLock { $0.running[key]?.waiting }
        waiting?.values.forEach { $0.progress(totalBytesSent) }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let key = task.taskDescription else { return }
        let ended = state.withLock { state -> Upload in
            state.tasks[key] = nil
            return state.running.removeValue(forKey: key) ?? Upload()
        }
        if let file = ended.file { try? FileManager.default.removeItem(at: file) }
        let result = Result {
            if let error { throw error }
            return try MediaUploadRequest.etag(from: task.response, body: ended.body)
        }
        PublishTrace.note("\(Self.name(key)): \(Self.ending(result)), \(ended.waiting.count) waiting for it")
        if ended.waiting.isEmpty, let etag = try? result.get() {
            state.withLock { $0.unheard[key] = etag }
        }
        ended.waiting.values.forEach { $0.answer.resume(with: result) }
    }

    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        PublishTrace.note("the uploads' events are finished")
        guard let done = state.withLock({ state in
            defer { state.onIdle = nil }
            return state.onIdle
        }) else { return }
        Task { @MainActor in done() }
    }

    /// How it ended, by its kind: an error's own words may hold the address.
    private static func ending(_ result: Result<String, any Error>) -> String {
        switch result {
        case .success: "in"
        case .failure(MediaUploadError.badStatus(let status)): "refused, \(status)"
        case .failure(let error): "broke, \((error as NSError).domain) \((error as NSError).code)"
        }
    }
}
