import CoreModels
import Foundation

/// The map's post filter: one person's posts — the row's selection
/// (`MapRowSelection`). `nil` in the selection APIs means everyone.
///
/// ⚠️ ONE CASE SINCE #2703. The Friends, Following and Places filters and
/// the place categories, the unreachable "nearby", and the second row's
/// multi-selection (its comma-joined tokens and their merging) went with
/// that row: the row
/// selects one person or one place, and a place filters nothing — no place
/// filter exists on the wire, the camera flies there instead.
///
/// Phase-1 contract note: `geo_discovery.v1.QueryTileRequest` has no filter
/// field on the wire, and `RadarPin` carries no `author_id` yet. Until one
/// of those lands, the selection travels as the `x-map-filter` request
/// header: the fleet edge ignores unknown headers (pins stay unfiltered
/// there), while the mock BFF honors it so the feature is fully exercisable
/// offline. `wireToken` is the wire encoding — `MockGeoDiscoveryService`
/// matches these strings literally (it cannot import this package).
public enum MapFilter: Hashable, Sendable {
    /// One person's posts.
    case profile(ProfileID)

    /// The request-header channel the selection travels on (see above).
    public static let headerName = "x-map-filter"
    private static let profileTokenPrefix = "profile:"

    /// The wire encoding sent in `headerName`.
    public var wireToken: String {
        switch self {
        case .profile(let id): Self.profileTokenPrefix + id.rawValue
        }
    }

    public init?(wireToken: String) {
        guard wireToken.hasPrefix(Self.profileTokenPrefix) else { return nil }
        let id = String(wireToken.dropFirst(Self.profileTokenPrefix.count))
        guard !id.isEmpty else { return nil }
        self = .profile(ProfileID(id))
    }
}

/// One person in the map's row and its sheet: a favourite, a friend or a
/// follow. No dedicated "favourites" contract exists — the list is
/// client-persisted (`MapFavoritesStore`) and hydrated from the social graph.
public struct MapFavorite: Sendable, Equatable {
    public let profileID: ProfileID
    /// The name the long press and the sheet show — display name, falling
    /// back to @handle upstream.
    public let title: String
    /// Avatar thumbnail, rendered in the row and the sheet.
    public let avatarURL: URL?
    /// Raw handle, no "@" sigil — the consumer applies presentation (the
    /// sheet's subtitle line, the profile route's identity stub). Optional:
    /// a profile that failed to hydrate a handle is still a valid person.
    public let handle: String?

    public init(profileID: ProfileID, title: String, avatarURL: URL? = nil, handle: String? = nil) {
        self.profileID = profileID
        self.title = title
        self.avatarURL = avatarURL
        self.handle = handle
    }
}
