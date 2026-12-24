import CoreLocation
import CoreModels
import UIKit

/// What the preview's map frames for a choice (#3102): the scale the post is
/// seen at, and where its face stands — the very point others receive. Pure.
struct PostPlaceScene: Equatable {
    let region: MapRegion
    /// Nil: no face, the post is on no map.
    let point: PostPlacePoint?

    /// Degrees of latitude framed at a point's levels.
    static let streetSpan = 0.012
    static let neighbourhoodSpan = 0.05
    /// A city whole, and past the scale its posts show at.
    static let citySpan = 0.35

    /// `choice` as `rules` publish it; `bounds` gives a country's.
    static func make(
        for choice: PostPlaceChoice, rules: PostPlaceRules, areas: PostPlaceAreas,
        bounds: (_ countryCode: String) -> MapRegion?
    ) -> PostPlaceScene {
        guard let place = choice.place else { return PostPlaceScene(region: world, point: nil) }
        let level = rules.published(choice.level)
        guard let point = areas.point(latitude: place.latitude, longitude: place.longitude, at: level) else {
            // Off the map: the country round, and no finer.
            let code = areas.country(latitude: place.latitude, longitude: place.longitude)?.countryCode
            return PostPlaceScene(region: code.flatMap(bounds) ?? world, point: nil)
        }
        return PostPlaceScene(region: region(around: point, bounds: bounds), point: point)
    }

    /// What frames a published post's point: its country, or its point at the
    /// scale its level is shown at.
    static func region(
        around point: PostPlacePoint,
        bounds: (_ countryCode: String) -> MapRegion? = { CountryAtlas.shared.country(code: $0).map(region(of:)) }
    ) -> MapRegion {
        if point.level == .country, let region = point.area?.countryCode.flatMap(bounds) { return region }
        let centre = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        return MapRegion(center: centre, span: square(span(point.level)))
    }

    /// What the map shows to look at a published post (#3108): its point on
    /// the reticle — the middle of what `insets`, the chrome's, leave of a
    /// view of `size` — at the scale its level is shown at, wider when the map
    /// asks for more to show it (`MapPlaceScale`).
    static func frame(around point: PostPlacePoint, size: CGSize, insets: UIEdgeInsets) -> MapRect {
        let whole = MapboxCameraMath.rect(of: region(around: point))
        let centre = MapPoint(CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude))
        var wider = 1.0
        while true {
            let (width, height) = (whole.width * wider, whole.height * wider)
            let frame = MapRect(x: centre.x - width / 2, y: centre.y - height / 2, width: width, height: height)
                .fitting(in: size, insets: insets)
            if wider > 8 || shows(point.level, in: frame) { return frame }
            wider *= 1.25
        }
    }

    private static func shows(_ level: PostPlacePrecision, in frame: MapRect) -> Bool {
        let top = MapPoint(x: frame.midX, y: frame.minY).coordinate.latitude
        let bottom = MapPoint(x: frame.midX, y: frame.maxY).coordinate.latitude
        var scale = MapPlaceScale()
        scale.follow(latitudeSpan: top - bottom)
        return scale.shows(level)
    }

    /// Whether the map, showing `now`, flies to `frame`: the face is out of
    /// view, or seen from farther out. Never out from a face in view.
    static func flies(to frame: MapRect, from now: MapRect, isInView: Bool) -> Bool {
        !isInView || now.width > frame.width * 1.1
    }

    /// The least a country is framed at, in degrees of latitude: past the
    /// scale the MAP shows its posts at (`MapPlaceScale`, #3161), not the
    /// server's, which sends them from much closer. Most of Europe's
    /// countries are smaller than that.
    static let countrySpan = MapPlaceScale.countryNamesSpan * 1.1

    /// A country's mainland, a little air round it, never closer than the
    /// scale its posts show at.
    static func region(of country: CountryAtlas.Country) -> MapRegion {
        let bounds = country.mainlandBounds
        let high = max((bounds.maxLat - bounds.minLat) * 1.2, countrySpan)
        let wide = (bounds.maxLon - bounds.minLon) * 1.2
        return MapRegion(
            center: CLLocationCoordinate2D(
                latitude: (bounds.minLat + bounds.maxLat) / 2, longitude: (bounds.minLon + bounds.maxLon) / 2
            ),
            span: MapSpan(latitudeDelta: min(high, 120), longitudeDelta: min(wide, 300))
        )
    }

    private static let world = MapRegion(
        center: CLLocationCoordinate2D(latitude: 30, longitude: 10), span: square(45)
    )

    private static func span(_ level: PostPlacePrecision) -> Double {
        switch level {
        case .precise: streetSpan
        case .neighbourhood: neighbourhoodSpan
        case .city: citySpan
        case .country, .offMap: countrySpan
        }
    }

    private static func square(_ degrees: Double) -> MapSpan {
        MapSpan(latitudeDelta: degrees, longitudeDelta: degrees)
    }
}
