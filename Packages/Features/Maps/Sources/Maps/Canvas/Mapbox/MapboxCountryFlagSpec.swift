#if DEBUG
import CoreLocation
@preconcurrency import MapboxMaps
import UIKit

/// The empty countries' round flags on Mapbox (#2613): one `SymbolLayer` fed
/// by a `GeoJSONSource`, one feature per country that wears a disc
/// (`CountryFlagRules`), its picture the MapKit disc's twin
/// (`MapboxCountryFlags`).
///
/// - **Mapbox's own placement thins them**: no overlap, collided against
///   each other and the basemap's labels, with `collisionPadding` of room
///   round each disc (MapKit's collision margin).
/// - **The busiest first** (`symbol-sort-key` = the rank, Mapbox places the
///   lowest key first): Germany, Spain and Italy keep their place next to
///   Monaco and the Vatican. MapKit's priority tied every rank past 239 at its
///   floor and kept whichever came first — `giveWay(to:)` and those ties are
///   MapKit's alone.
/// - **Under the post markers, not yielding to them**: the markers' layer
///   sits above and ignores placement (#2612, option (a)), so a marker is
///   drawn over a flag rather than pushing it away. Making the markers block
///   the flags hid the basemap's labels under every marker too, and the owner
///   declined it (2026-11-30): the packed faces (#2628) settle what gives way.
enum MapboxCountryFlagSpec {
    static let sourceID = "country-flags"
    static let layerID = "country-flags-layer"
    static let iconKey = "icon"
    static let sortKeyKey = "rank"
    static let lockedKey = "locked"

    /// Room round the disc in its bitmap, for the pin's shadow (radius 4,
    /// 2 down) and the lock badge riding over its edge.
    static let imagePad: CGFloat = 10

    /// The empty map Mapbox keeps round each disc's picture: MapKit's
    /// collision margin (14 × 12 round the disc), less the bitmap's own pad.
    static var collisionPadding: Double {
        let margin = CountryFlagAnnotationView.collisionMargin
        return Double((margin.width + margin.height) / 2 - imagePad)
    }

    /// One picture per country and lock: only the one a country wears now is
    /// drawn and added.
    static func imageID(code: String, isLocked: Bool) -> String {
        "country-flag-\(code)" + (isLocked ? "-locked" : "")
    }

    /// The order Mapbox places the discs in: by rank, the busiest first, and
    /// between equal ranks (two unranked countries) the more populous.
    static func sortKey(rank: Int, populationRank: Int) -> Double {
        Double(max(rank, 0)) + Double(min(max(populationRank, 0), 9_999)) / 10_000
    }

    /// One country's disc: at its label point, its code (the tap's), its
    /// picture and its order.
    static func feature(
        code: String, coordinate: CLLocationCoordinate2D, choice: CountryFlagChoice, populationRank: Int
    ) -> Feature {
        var feature = Feature(geometry: .point(Point(coordinate)))
        feature.identifier = .string(code)
        feature.properties = [
            MapboxCountrySpec.codeKey: .string(code),
            iconKey: .string(imageID(code: code, isLocked: choice.isLocked)),
            sortKeyKey: .number(sortKey(rank: choice.rank, populationRank: populationRank)),
            lockedKey: .boolean(choice.isLocked),
        ]
        return feature
    }

    static func source() -> GeoJSONSource {
        var source = GeoJSONSource(id: sourceID)
        source.data = .featureCollection(FeatureCollection(features: []))
        source.promoteId2 = .constant(MapboxCountrySpec.codeKey)
        return source
    }

    static func layer() -> SymbolLayer {
        var layer = SymbolLayer(id: layerID, source: sourceID)
        layer.iconImage = .expression(Exp(.get) { iconKey })
        layer.iconAllowOverlap = .constant(false)
        layer.iconIgnorePlacement = .constant(false)
        layer.iconPadding = .constant(collisionPadding)
        layer.symbolSortKey = .expression(Exp(.get) { sortKeyKey })
        return layer
    }
}
#endif
