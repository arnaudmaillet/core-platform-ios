import CoreContracts
import CoreModels
import CoreNetworking
import Foundation
import PlaceInterface
import PostGrid

/// Why a page of a place's posts did not come: the call failed on the way to
/// or at the server, and `failure` keeps why (#794).
public enum PlacePostsError: Error, Equatable, Sendable {
    case transport(message: String, failure: NetworkFailure? = nil)
}

/// A page of a place's posts past the map's pins (#643).
struct PlacePostsPage: Equatable, Sendable {
    let posts: [GalleryPost]
    /// Nil on the last page.
    let nextPageToken: String?
}

/// A place's posts, page by page: geo_discovery.v1 `ListPlacePosts`.
public protocol PlacePostsListing: Sendable {
    /// One page of ids, most popular first, and the token of the next (nil:
    /// the last). A page can come back short — or empty — with a token.
    /// `since`: only the posts published from then on (#3103). Nil: all.
    func placePostIDs(
        _ place: PlaceQuery, since: Date?, after pageToken: String?
    ) async throws -> (ids: [PostID], next: String?)
}

public extension PlacePostsListing {
    /// Every post of the place, whenever it was published.
    func placePostIDs(_ place: PlaceQuery, after pageToken: String?) async throws -> (ids: [PostID], next: String?) {
        try await placePostIDs(place, since: nil, after: pageToken)
    }
}

/// `PlacePostsListing` over the edge.
public struct PlacePostsRepository: PlacePostsListing {
    private let geoClient: any GeoDiscovery_V1_GeoDiscoveryServiceClientInterface
    /// Posts per page: the server's most.
    static let pageSize: Int32 = 50
    /// The recent period a page asks for (#3103), in milliseconds since 1970:
    /// the map's own header (`MapRecentWindow.headerName`, #2980), since
    /// `ListPlacePostsRequest` has no such field either (backend#1010). The
    /// mock honours it; a server that doesn't lists every post.
    static let sinceHeader = "x-map-since"

    public init(geoClient: any GeoDiscovery_V1_GeoDiscoveryServiceClientInterface) {
        self.geoClient = geoClient
    }

    public func placePostIDs(
        _ place: PlaceQuery, since: Date?, after pageToken: String?
    ) async throws -> (ids: [PostID], next: String?) {
        var request = GeoDiscovery_V1_ListPlacePostsRequest()
        switch place {
        case .country(let code):
            request.countryCode = code
        case .city(let latitude, let longitude):
            var point = GeoDiscovery_V1_PlacePoint()
            point.lat = latitude
            point.lng = longitude
            point.scale = .city
            request.point = point
        }
        // The page leads with what the place is known for, as its grid does.
        request.sort = .popular
        request.limit = Self.pageSize
        request.pageToken = pageToken ?? ""
        var headers: [String: [String]] = [:]
        if let since { headers[Self.sinceHeader] = [String(Int64((since.timeIntervalSince1970 * 1000).rounded(.down)))] }
        let response = await geoClient.listPlacePosts(request: request, headers: headers)
        switch response.result {
        case .success(let body):
            // POPULAR reads the ranking again per page: a post can come back.
            var seen = Set<String>()
            let ids = body.cards.map(\.postID).filter { seen.insert($0).inserted }.map { PostID($0) }
            return (ids, body.nextPageToken.isEmpty ? nil : body.nextPageToken)
        case .failure(let error):
            throw PlacePostsError.transport(message: error.message ?? "code \(error.code)", failure: NetworkFailure(error))
        }
    }
}
