import CoreModels
import Foundation

/// The bytes-to-storage half of the upload flow, isolated from the RPC layer:
/// takes a media.v1 `UploadTicket` (opaque URL + method + required headers)
/// and PUTs/POSTs the payload, returning the storage ETag that CommitUpload
/// needs.
public struct MediaUploadTicket: Sendable, Equatable {
    public let uploadURL: URL
    public let httpMethod: String
    public let requiredHeaders: [String: String]
    public let maxSizeBytes: UInt64

    public init(uploadURL: URL, httpMethod: String, requiredHeaders: [String: String], maxSizeBytes: UInt64) {
        self.uploadURL = uploadURL
        self.httpMethod = httpMethod
        self.requiredHeaders = requiredHeaders
        self.maxSizeBytes = maxSizeBytes
    }
}

public enum MediaUploadError: Error, Equatable {
    case payloadTooLarge(limit: UInt64)
    case badStatus(Int)
    case missingETag
    case transport(String)
}

/// Told how many bytes of an upload have gone so far, on any thread. An upload
/// the system starts over is counted from zero again.
public typealias MediaUploadProgress = @Sendable (_ sent: Int64) -> Void

public protocol MediaUploadTransport: Sendable {
    func upload(_ data: Data, using ticket: MediaUploadTicket) async throws -> String
    /// Uploads the contents of a file. Video payloads are tens-to-hundreds of MB,
    /// so this streams from disk rather than buffering the whole clip in memory.
    func upload(fileURL: URL, using ticket: MediaUploadTicket) async throws -> String
    /// The same two, saying how far they are (#3107).
    func upload(
        _ data: Data, using ticket: MediaUploadTicket, progress: @escaping MediaUploadProgress
    ) async throws -> String
    func upload(
        fileURL: URL, using ticket: MediaUploadTicket, progress: @escaping MediaUploadProgress
    ) async throws -> String
}

public extension MediaUploadTransport {
    /// Transports with nothing to say on the way: the caller hears the end.
    func upload(
        _ data: Data, using ticket: MediaUploadTicket, progress: @escaping MediaUploadProgress
    ) async throws -> String {
        try await upload(data, using: ticket)
    }

    func upload(
        fileURL: URL, using ticket: MediaUploadTicket, progress: @escaping MediaUploadProgress
    ) async throws -> String {
        try await upload(fileURL: fileURL, using: ticket)
    }

    /// Default: read the file and reuse the in-memory path. Real transports
    /// override this to stream from disk (see `URLSessionMediaUploadTransport`).
    func upload(fileURL: URL, using ticket: MediaUploadTicket) async throws -> String {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw MediaUploadError.transport("could not read \(fileURL.lastPathComponent): \(error)")
        }
        return try await upload(data, using: ticket)
    }
}

/// Production transport: a `URLSession` uploading the payload to the ticket's
/// (typically presigned) URL. The ETag is read from the storage response.
public final class URLSessionMediaUploadTransport: NSObject, MediaUploadTransport, @unchecked Sendable {
    private let session: URLSession
    private let hostRewrite: HostRewrite?

    public init(hostRewrite: HostRewrite? = nil, session: URLSession = .shared) {
        self.session = session
        self.hostRewrite = hostRewrite
        super.init()
    }

    public func upload(_ data: Data, using ticket: MediaUploadTicket) async throws -> String {
        guard data.count <= ticket.maxSizeBytes else {
            throw MediaUploadError.payloadTooLarge(limit: ticket.maxSizeBytes)
        }
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try data.write(to: tempURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tempURL) }
        return try await send(fileURL: tempURL, using: ticket)
    }

    /// Streams the file straight to storage — no in-memory buffering — for
    /// large payloads (video).
    public func upload(fileURL: URL, using ticket: MediaUploadTicket) async throws -> String {
        let size = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? UInt64) ?? nil
        if let size, size > ticket.maxSizeBytes {
            throw MediaUploadError.payloadTooLarge(limit: ticket.maxSizeBytes)
        }
        return try await send(fileURL: fileURL, using: ticket)
    }

    private func send(fileURL: URL, using ticket: MediaUploadTicket) async throws -> String {
        let request = MediaUploadRequest.make(for: ticket, hostRewrite: hostRewrite)
        let (responseData, response) = try await session.upload(for: request, fromFile: fileURL)
        return try MediaUploadRequest.etag(from: response, body: responseData)
    }
}

/// The request a ticket asks for, and the ETag in its answer: the same whatever
/// session carries it.
enum MediaUploadRequest {
    static func make(for ticket: MediaUploadTicket, hostRewrite: HostRewrite?) -> URLRequest {
        let rewrite = hostRewrite?.apply(to: ticket.uploadURL)
        var request = URLRequest(url: rewrite?.url ?? ticket.uploadURL)
        request.httpMethod = ticket.httpMethod
        if let rewrite {
            request.setValue(rewrite.hostHeader, forHTTPHeaderField: "Host")
        }
        for (field, value) in ticket.requiredHeaders {
            request.setValue(value, forHTTPHeaderField: field)
        }
        return request
    }

    static func etag(from response: URLResponse?, body: Data) throws -> String {
        guard let http = response as? HTTPURLResponse else {
            throw MediaUploadError.transport("non-HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw MediaUploadError.badStatus(http.statusCode)
        }
        // Object stores return the ETag in the response header; fall back to a
        // body-provided value for stores that echo it there.
        if let etag = http.value(forHTTPHeaderField: "ETag") {
            return etag.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        if let bodyETag = String(data: body, encoding: .utf8), !bodyETag.isEmpty {
            return bodyETag
        }
        throw MediaUploadError.missingETag
    }
}
