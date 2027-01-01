import CoreContracts
import CoreNetworkingMocks
import Foundation
import Testing
@testable import CoreNetworking

/// A post's three public counters, in one read (#3253), against a mock whose
/// counts are the ones it serves.
struct PostCounterReaderTests {
    private func backend() -> MockBackend {
        MockBackend(persistence: UserDefaults(suiteName: "counters-\(UUID().uuidString)")!)
    }

    @Test func likesCommentsAndSharesComeInOneRead() async throws {
        let backend = backend()
        let ids = backend.dataset.posts.prefix(20).map(\.postID)
        let read = await PostCounterReader(
            client: Counter_V1_CounterServiceClient(client: backend.makeRPCClient())
        ).counters(forPostIDs: ids)
        #expect(read.count == ids.count)
        for id in ids {
            let counters = try #require(read[id])
            #expect(counters.likes != nil)
            #expect(counters.comments != nil)
            #expect(counters.shares != nil)
        }
    }

    /// The counter and the thread it counts: a post that said 215 opened on
    /// two comments.
    @Test func theCommentCounterIsWhatTheThreadServes() async throws {
        let backend = backend()
        let ids = backend.dataset.posts.prefix(20).map(\.postID)
        let read = await PostCounterReader(
            client: Counter_V1_CounterServiceClient(client: backend.makeRPCClient())
        ).counters(forPostIDs: ids)
        let comments = Comment_V1_CommentServiceClient(client: backend.makeRPCClient())
        for id in ids {
            var total: Int64 = 0
            var request = Comment_V1_ListTopLevelRequest()
            request.postID = id
            request.limit = 50
            repeat {
                let page = try await comments.listTopLevel(request: request, headers: [:]).result.get()
                total += page.comments.reduce(Int64(0)) { $0 + 1 + Int64($1.replyCount) }
                request.pageToken = page.nextToken
            } while !request.pageToken.isEmpty
            #expect(read[id]?.comments == total, "\(id)")
        }
    }
}
