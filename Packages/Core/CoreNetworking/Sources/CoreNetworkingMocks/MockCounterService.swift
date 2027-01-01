import Connect
import CoreContracts
import Foundation
import SwiftProtobuf

/// Fake of counter.v1.BatchGetCounters over the shared store: positional
/// snapshots, LIKE metric only — post-scoped per post, profile-scoped as the
/// author's aggregate. Other metrics (follower/following/view) are never
/// answered, mirroring the fleet's unprojected read-model so clients exercise
/// their fallback/unavailable paths.
public final class MockCounterService: @unchecked Sendable {
    private let store: MockCounterStore

    public init(store: MockCounterStore) {
        self.store = store
    }

    public func register(on bff: MockBFF) {
        bff.register(path: "/counter.v1.CounterService/BatchGetCounters") { [self] (request: Counter_V1_BatchGetCountersRequest) in
            batchGetCounters(request)
        }
    }

    private func batchGetCounters(_ request: Counter_V1_BatchGetCountersRequest) -> Result<Counter_V1_BatchGetCountersResponse, ConnectError> {
        // An empty metric filter means "everything you have", per the contract.
        let wantsLike = request.metrics.isEmpty || request.metrics.contains(.like)
        let wantsView = request.metrics.isEmpty || request.metrics.contains(.view)
        let wantsComment = request.metrics.isEmpty || request.metrics.contains(.comment)
        let wantsShare = request.metrics.isEmpty || request.metrics.contains(.share)

        var response = Counter_V1_BatchGetCountersResponse()
        response.snapshots = request.entities.map { entity in
            var snapshot = Counter_V1_CounterSnapshot()
            snapshot.entity = entity
            func append(_ metric: Counter_V1_CounterMetric, _ count: Int64) {
                var value = Counter_V1_CounterValue()
                value.metric = metric
                value.value = count
                value.kind = .exact
                snapshot.values.append(value)
            }
            if wantsLike {
                append(.like, entity.entityType == .profile
                    ? store.totalLikes(forAuthor: entity.id)
                    : store.likeCount(for: entity.id))
            }
            // Views and comments are projected for POSTS only, as the fleet's
            // read-model does. No client surface reads views any more (the
            // mock's sound ranking reads the store directly); they stay
            // answered so a `.view` request still gets the contract's shape.
            if entity.entityType == .post {
                if wantsView { append(.view, store.viewCount(for: entity.id)) }
                if wantsComment { append(.comment, store.commentCount(for: entity.id)) }
                if wantsShare { append(.share, store.shareCount(for: entity.id)) }
            }
            return snapshot
        }
        return .success(response)
    }
}
