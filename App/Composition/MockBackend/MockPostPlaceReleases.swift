#if MOCK_BACKEND
import CoreModels
import CoreNetworkingMocks
import Foundation

/// The mock server's hold on an exact place (#3104), as its author settles it.
final class MockPostPlaceReleases: PostPlaceReleasing {
    private let store: MockPostStore

    init(store: MockPostStore) {
        self.store = store
    }

    func exactPlaceDate(of post: PostID) -> Date? { store.exactPlaceDate(of: post.rawValue) }
    func showExactPlace(of post: PostID) { store.showExactPlace(of: post.rawValue) }
    func keepAroundNeighbourhood(_ post: PostID) { store.keepAroundNeighbourhood(post.rawValue) }
}
#endif
