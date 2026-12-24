import CoreLocation
@preconcurrency import MapboxMaps

/// What the marker store hands the packed faces for each marker (#2628): one
/// feature per marker, its id, coordinate and order, and the one state flag a
/// marker takes. Was the spec of #2624's symbol layer, which #2676 removed
/// with its bitmaps: the faces are the map's only markers.
enum MapboxMarkerFeature {
    /// A transition's twin flies in the marker's place (`setMarkerHidden`).
    static let concealedKey = "concealed"

    /// A locked country's marker under every open one; among either, the
    /// most liked on top — under the posts the viewer has just published
    /// (#3108, `published`: `MapPin.publishedRank`), the newest over them
    /// all. Higher draws over lower when markers overlap.
    static func sortKey(isLocked: Bool, likes: Int, published: Int? = nil) -> Double {
        (isLocked ? 0 : 1_000_000 * Double(1 + (published ?? 0))) + Double(min(max(likes, 0), 999_999))
    }

    /// One marker's feature: its id and its order (`MapFacesScene.marker`
    /// reads both back).
    static func feature(id: String, coordinate: CLLocationCoordinate2D, sortKey: Double) -> Feature {
        var feature = Feature(geometry: .point(Point(coordinate)))
        feature.identifier = .string(id)
        feature.properties = [
            "id": .string(id),
            "rank": .number(sortKey),
        ]
        return feature
    }
}
