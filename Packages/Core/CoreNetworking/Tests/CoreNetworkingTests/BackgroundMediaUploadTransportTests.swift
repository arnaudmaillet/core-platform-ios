import Foundation
import Synchronization
import Testing
@testable import CoreNetworking

/// The session a post's bytes go out on (#3107), over a stubbed server and a
/// plain session: a background one takes no stub, and its delegate is this one.
struct BackgroundMediaUploadTransportTests {
    /// Answers every request with what its host's server says. One host a test:
    /// the class is the only thing `URLProtocol` lets a stub hang on.
    private final class Stub: URLProtocol, @unchecked Sendable {
        struct Server: Sendable {
            var status = 200
            var etag: String? = "\"stored\""
            var requests = 0
            /// Held until the test lets go.
            var isHeld = false
            var held: [Stub] = []
        }

        static let servers = Mutex<[String: Server]>([:])

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}

        override func startLoading() {
            let answersNow = Self.servers.withLock { servers in
                let host = request.url?.host() ?? ""
                servers[host]?.requests += 1
                guard servers[host]?.isHeld == true else { return true }
                servers[host]?.held.append(self)
                return false
            }
            if answersNow { answer() }
        }

        func answer() {
            guard let url = request.url, let server = Self.servers.withLock({ $0[url.host() ?? ""] }),
                  let response = HTTPURLResponse(
                    url: url, statusCode: server.status, httpVersion: nil,
                    headerFields: server.etag.map { ["ETag": $0] } ?? [:]
                  )
            else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    private let host = "h\(UUID().uuidString.lowercased()).test"

    private func transport(_ server: Stub.Server = Stub.Server()) -> BackgroundMediaUploadTransport {
        Stub.servers.withLock { $0[host] = server }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Stub.self]
        return BackgroundMediaUploadTransport(configuration: configuration)
    }

    private func ticket(_ signature: String = "1", limit: UInt64 = 1_000) -> MediaUploadTicket {
        MediaUploadTicket(
            uploadURL: URL(string: "https://\(host)/bucket/asset?signature=\(signature)")!, httpMethod: "PUT",
            requiredHeaders: ["Content-Type": "image/jpeg"], maxSizeBytes: limit
        )
    }

    private var requests: Int { Stub.servers.withLock { $0[host]?.requests ?? 0 } }

    @Test func theAnswerIsTheETag() async throws {
        let etag = try await transport().upload(Data([1, 2, 3]), using: ticket())
        #expect(etag == "stored")
    }

    @Test func aRefusalAndAnOversizeAreErrors() async {
        let refusing = transport(Stub.Server(status: 403))
        await #expect(throws: MediaUploadError.badStatus(403)) {
            _ = try await refusing.upload(Data([1]), using: ticket())
        }
        await #expect(throws: MediaUploadError.payloadTooLarge(limit: 2)) {
            _ = try await refusing.upload(Data([1, 2, 3]), using: ticket(limit: 2))
        }
    }

    /// The same object asked for twice, under an address signed again, is sent
    /// once: what a publish taken up again does.
    @Test(.timeLimit(.minutes(2)))
    func theSameObjectIsJoinedNotSentTwice() async throws {
        let transport = transport(Stub.Server(isHeld: true))
        async let first = transport.upload(Data([1, 2]), using: ticket("1"))
        while requests == 0 { await Task.yield() }
        async let second = transport.upload(Data([1, 2]), using: ticket("2"))
        // The second is in line once its own copy of the bytes is gone.
        for _ in 0..<200 { await Task.yield() }
        Stub.servers.withLock { servers in
            servers[host]?.isHeld = false
            return servers[host]?.held ?? []
        }.forEach { $0.answer() }

        #expect(try await [first, second] == ["stored", "stored"])
    }

    /// Everyone waiting for an upload hears how far it is; one started over by
    /// the system is counted from zero again.
    @Test(.timeLimit(.minutes(2)))
    func theBytesSentAreToldAsTheyGo() async throws {
        let transport = transport(Stub.Server(isHeld: true))
        let told = Mutex<[Int64]>([])
        let upload = Task {
            try await transport.upload(Data([1, 2, 3]), using: ticket()) { sent in told.withLock { $0.append(sent) } }
        }
        while requests == 0 { await Task.yield() }
        // The stubbed server reads no body: the session's word is given for it.
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: ticket().uploadURL)
        task.taskDescription = BackgroundMediaUploadTransport.key(for: ticket().uploadURL, size: 3)
        for sent: Int64 in [2, 1, 3] {
            transport.urlSession(
                session, task: task, didSendBodyData: sent, totalBytesSent: sent, totalBytesExpectedToSend: 3
            )
        }
        Stub.servers.withLock { $0[host]?.held ?? [] }.forEach { $0.answer() }

        #expect(try await upload.value == "stored")
        #expect(told.withLock { $0 } == [2, 1, 3])
    }

    /// iOS hears that its events were taken at once and once, whatever is left
    /// to do with them: late, it kills the app.
    @Test(.timeLimit(.minutes(2)))
    @MainActor
    func theWakeIsAnsweredWithoutWaitingForThePost() async throws {
        let transport = transport(Stub.Server(isHeld: true))
        let upload = Task { try await transport.upload(Data([1]), using: ticket()) }
        while requests == 0 { await Task.yield() }
        var answers = 0
        transport.handleEvents { answers += 1 }
        let session = URLSession(configuration: .ephemeral)

        transport.urlSessionDidFinishEvents(forBackgroundURLSession: session)
        transport.urlSessionDidFinishEvents(forBackgroundURLSession: session)

        while answers == 0 { await Task.yield() }
        for _ in 0..<50 { await Task.yield() }
        #expect(answers == 1)
        upload.cancel()
        _ = try? await upload.value
    }

    @Test func theObjectIsTheAddressWithoutItsSignature() throws {
        let one = try #require(URL(string: "https://store/bucket/a?sig=1&expires=2"))
        let again = try #require(URL(string: "https://store/bucket/a?sig=9"))
        #expect(BackgroundMediaUploadTransport.key(for: one, size: 4)
            == BackgroundMediaUploadTransport.key(for: again, size: 4))
        #expect(BackgroundMediaUploadTransport.key(for: one, size: 4)
            != BackgroundMediaUploadTransport.key(for: one, size: 5))
    }

    @Test(.timeLimit(.minutes(2)))
    func aCancelledUploadStops() async throws {
        let transport = transport(Stub.Server(isHeld: true))
        let upload = Task { try await transport.upload(Data([1]), using: ticket()) }
        while requests == 0 { await Task.yield() }
        upload.cancel()
        await #expect(throws: (any Error).self) { _ = try await upload.value }
    }

    /// Cancelled before it was in line, it still ends: the server never answers.
    @Test(.timeLimit(.minutes(2)))
    func anUploadCancelledBeforeItStartsEnds() async throws {
        let transport = transport(Stub.Server(isHeld: true))
        let upload = Task {
            while !Task.isCancelled { await Task.yield() }
            return try await transport.upload(Data([1]), using: ticket())
        }
        upload.cancel()
        await #expect(throws: (any Error).self) { _ = try await upload.value }
    }
}
