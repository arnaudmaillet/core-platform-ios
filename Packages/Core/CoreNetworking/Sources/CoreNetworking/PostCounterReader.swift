import CoreContracts
import Foundation

/// The three numbers the app reads from `counter.v1` about a post.
///
/// Views are not read any more (2026-09-30): no surface shows them — tiles,
/// cards and the profile / place headers all count likes — so the metric is
/// not asked for.
///
/// Each is OPTIONAL because absent and zero are different claims: a surface
/// hides a counter it has no value for and renders a `0` it does have, and
/// collapsing the two would make every counter outage look like a post nobody
/// touched.
public struct PostCounters: Sendable, Equatable {
    public let likes: Int64?
    public let comments: Int64?
    /// How many shared it (#3253). Nil until the server counts them.
    public let shares: Int64?

    public init(likes: Int64?, comments: Int64?, shares: Int64? = nil) {
        self.likes = likes
        self.comments = comments
        self.shares = shares
    }
}

/// What a surface reads of a page of posts' counters (#2377): one batched
/// read, answered as a dictionary keyed by post id.
///
/// Features hold the counters through this protocol, never through the
/// generated `counter.v1` client: only the app builds `PostCounterReader` over
/// its RPC client, and a test hands a feature a dictionary instead.
///
/// Best-effort by contract: an outage answers an empty dictionary rather than
/// throwing, so a grid still renders with its counters hidden.
public protocol PostCounterReading: Sendable {
    func counters(forPostIDs ids: [String]) async -> [String: PostCounters]
}

/// One batched `counter.v1` read for a page of posts.
///
/// ⚠️ SHARED because it was about to exist twice. The profile gallery has read
/// counters this way since it had a grid; when the feed's cards started showing
/// reach, the obvious move was a second copy of the same twenty lines in the
/// other feature — and this session has already paid for that shape twice, once
/// with two pagers where only one got a gesture fix, and once with two carousels
/// narrowly avoided.
///
/// Deliberately knows NOTHING about either feature's model: it answers a
/// dictionary keyed by post id, and each caller maps it onto whatever it
/// renders. That is what lets it live below both of them without either's view
/// types coming with it.
public struct PostCounterReader: PostCounterReading {
    private let client: any Counter_V1_CounterServiceClientInterface

    public init(client: any Counter_V1_CounterServiceClientInterface) {
        self.client = client
    }

    /// A page of posts is ONE round trip.
    public func counters(forPostIDs ids: [String]) async -> [String: PostCounters] {
        guard !ids.isEmpty else { return [:] }
        var request = Counter_V1_BatchGetCountersRequest()
        request.entities = ids.map { id in
            var entity = Counter_V1_EntityRef()
            entity.entityType = .post
            entity.id = id
            return entity
        }
        request.metrics = [.like, .comment, .share]
        let response = await client.batchGetCounters(request: request, headers: [:])
        guard let snapshots = response.message?.snapshots else { return [:] }
        return Dictionary(
            snapshots.map { snapshot in
                (
                    snapshot.entity.id,
                    PostCounters(
                        likes: snapshot.values.first { $0.metric == .like }?.value,
                        comments: snapshot.values.first { $0.metric == .comment }?.value,
                        shares: snapshot.values.first { $0.metric == .share }?.value
                    )
                )
            },
            uniquingKeysWith: { first, _ in first }
        )
    }
}
