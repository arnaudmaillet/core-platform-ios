import Connect
import CoreContracts
import CoreNetworkingMocks
import Foundation
import Testing
@testable import CoreNetworking

/// A token that keeps the call waiting till the test lets it go.
private actor HeldToken: AuthTokenProviding {
    private var waiting: [CheckedContinuation<String?, Never>] = []
    private var watchers: [CheckedContinuation<Void, Never>] = []
    private(set) var asked = 0

    func validAccessToken() async throws -> String? {
        asked += 1
        watchers.forEach { $0.resume() }
        watchers = []
        return await withCheckedContinuation { waiting.append($0) }
    }

    /// Returns once the call has asked for the token — suspended, never
    /// spinning: a spin held a thread of a starved hosted runner's pool,
    /// and both tests outran the suite's limit (CI 2026-12-10/11).
    func untilAsked() async {
        guard asked == 0 else { return }
        await withCheckedContinuation { watchers.append($0) }
    }

    func release(_ token: String?) {
        waiting.forEach { $0.resume(returning: token) }
        waiting = []
    }
}

/// #2810: an async RPC cancelled while the auth interceptor fetches the token
/// returned never (connect-swift dropped it and leaked its continuation).
///
/// The limit catches that hang; three minutes leave room for a hosted
/// runner whose pool is starved by the rest of the run (CI 2026-12-10/11:
/// both calls outran one minute while the whole run took 95 s).
@Suite(.timeLimit(.minutes(3)))
struct CancellationSafeClientTests {
    /// A bare mock BFF answering `GetPost` alone. ⚠️ NOT `MockBackend()`: it
    /// builds the whole mock world, and three of them at once on a hosted
    /// runner took past the suite's minute (CI, #2816).
    private func stubBFF() -> MockBFF {
        let bff = MockBFF()
        bff.register(path: "/post.v1.PostService/GetPost") { (_: Post_V1_GetPostRequest) in
            .success(Post_V1_PostView())
        }
        return bff
    }

    /// The call's code once it returns.
    private func read(_ client: Post_V1_PostServiceClient) async -> Code {
        var request = Post_V1_GetPostRequest()
        request.postID = "post-0001"
        return await client.getPost(request: request, headers: [:]).code
    }

    /// Cancelled during the token's wait: it returns `.canceled` at once,
    /// and nothing is sent once the token comes.
    @Test func aCallCancelledWhileTheTokenIsFetchedReturnsCanceled() async throws {
        let bff = stubBFF()
        let token = HeldToken()
        let client = Post_V1_PostServiceClient(client: ConnectClientFactory.makeAuthenticated(
            host: "https://mock.bff.local", tokenProvider: token, httpClient: bff
        ))
        let call = Task { await read(client) }
        await token.untilAsked()
        call.cancel()
        #expect(await call.value == Code.canceled)
        await token.release("member-token")
        try await Task.sleep(for: .milliseconds(100))
        #expect(!bff.recordedRequests.contains { $0.path.hasSuffix("/GetPost") }, "a cancelled call was sent")
    }

    /// Not cancelled, a call is as before: the token attached, the answer
    /// read.
    @Test func aCallLeftAloneIsAnsweredWithTheToken() async throws {
        let bff = stubBFF()
        let token = HeldToken()
        let client = Post_V1_PostServiceClient(client: ConnectClientFactory.makeAuthenticated(
            host: "https://mock.bff.local", tokenProvider: token, httpClient: bff
        ))
        let call = Task { await read(client) }
        await token.untilAsked()
        await token.release("member-token")
        #expect(await call.value != Code.canceled)
        let sent = bff.recordedRequests.first { $0.path.hasSuffix("/GetPost") }
        let authorization = sent?.headers.first { $0.key.lowercased() == "authorization" }?.value
        #expect(authorization == ["Bearer member-token"])
    }

    /// A task cancelled before the call begins returns `.canceled` and sends
    /// nothing.
    @Test func aCallInACancelledTaskReturnsCanceled() async throws {
        let bff = stubBFF()
        let client = Post_V1_PostServiceClient(client: ConnectClientFactory.makeUnauthenticated(
            host: "https://mock.bff.local", httpClient: bff
        ))
        let call = Task {
            while !Task.isCancelled { await Task.yield() }
            return await read(client)
        }
        call.cancel()
        #expect(await call.value == Code.canceled)
    }
}
