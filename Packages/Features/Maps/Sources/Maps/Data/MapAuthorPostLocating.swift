import CoreLocation
import CoreModels
import Foundation
import MapsInterface

/// One of a person's geotagged posts, as the camera needs it: where, and
/// when (#2703 §3); and, for the row's stories (#2934, `-map-mvp`), which
/// post and whether it is words only.
public struct MapAuthorPost: Equatable, Sendable {
    public let latitude: Double
    public let longitude: Double
    public let publishedAt: Date
    /// The post, when the source says (the mock does; backend#999's answer
    /// will): nil, the stories cannot play it.
    public let postID: PostID?
    /// A text post (no media): one kind of page per reader (#1421).
    public let isText: Bool

    public init(latitude: Double, longitude: Double, publishedAt: Date, postID: PostID? = nil, isText: Bool = false) {
        self.latitude = latitude
        self.longitude = longitude
        self.publishedAt = publishedAt
        self.postID = postID
        self.isText = isText
    }

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

/// Where a person's posts stand across the WHOLE map, not only the viewport
/// (#2703 §3): the flight to their most active group, the row's "most active
/// on the map first".
///
/// ⚠️ NO ENDPOINT ANSWERS THIS YET. The map queries by tile, with no author
/// filter, and `RadarPin` carries no `author_id` (Phase 1). The need is asked
/// of the backend in arnaudmaillet/core-platform-backend#999; until it lands
/// the mock answers (`MockGeoDiscoveryService`'s placements, by author, wired
/// by the composition root) and the fleet gets `MapAuthorPostsUnavailable`:
/// no post, so selecting a person says "No posts on the map yet" and the row
/// stays alphabetical.
public protocol MapAuthorPostLocating: Sendable {
    /// The person's geotagged posts, anywhere on the map.
    func posts(by author: ProfileID) async -> [MapAuthorPost]
    /// Each person's latest geotagged post: the row's order.
    func latestPosts(by authors: [ProfileID]) async -> [ProfileID: Date]
}

/// The map's presence check over its author locator (#2713): a person has
/// posts on the map when the locator knows one.
struct MapPresenceOverAuthorPosts: MapPresenceChecking {
    let authorPosts: any MapAuthorPostLocating

    func hasPostsOnMap(_ person: ProfileID) async -> Bool {
        await !authorPosts.posts(by: person).isEmpty
    }
}

/// The fleet's answer until backend#999: nothing known.
public struct MapAuthorPostsUnavailable: MapAuthorPostLocating {
    public init() {}
    public func posts(by author: ProfileID) async -> [MapAuthorPost] { [] }
    public func latestPosts(by authors: [ProfileID]) async -> [ProfileID: Date] { [:] }
}
