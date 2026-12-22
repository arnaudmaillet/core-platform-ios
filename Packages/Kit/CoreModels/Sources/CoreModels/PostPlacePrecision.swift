import Foundation

/// How precisely a post's place reaches other people (#2930, #3098): the
/// author's choice for one post, among five levels, finest first. A
/// neighbourhood unless they say otherwise.
///
/// ⚠️ **NOTHING FINER THAN THE LEVEL LEAVES THE DEVICE.** What may be sent is
/// `PostPlaceRules.sent(_:in:)`'s answer alone: the app never sends a point
/// and relies on the server, or on itself, to hide it.
public enum PostPlacePrecision: String, Sendable, Equatable, Codable, CaseIterable {
    /// The place exactly as the author chose it. One post at a time: it is
    /// never a default, nor carried over to the next post.
    case precise
    /// The neighbourhood's cell (`NeighbourhoodCell`): "around here".
    case neighbourhood
    /// The city the place is in, or the area around it where there is no
    /// city (`PostPlaceAreas`). On the map from the city's scale up.
    case city
    /// The country the place is in. On the map from the country's scale up.
    case country
    /// Not on the map: no place is sent at all. The post lives on the
    /// profile, in search and behind its link.
    case offMap

    /// The level of a post whose author chose none.
    public static let standard = PostPlacePrecision.neighbourhood

    /// Whether this level says more about the place than `other`.
    public func isFiner(than other: PostPlacePrecision) -> Bool {
        rank < other.rank
    }

    private var rank: Int {
        switch self {
        case .precise: 0
        case .neighbourhood: 1
        case .city: 2
        case .country: 3
        case .offMap: 4
        }
    }

    /// Whether a post at this level is on a map framing `latitudeSpan`
    /// degrees from top to bottom: a point's at any scale, a city's only when
    /// the map frames the city or more, a country's the country or more.
    public func isShown(latitudeSpan: Double) -> Bool {
        switch self {
        case .precise, .neighbourhood: true
        case .city: latitudeSpan >= Self.cityLatitudeSpan
        case .country: latitudeSpan >= Self.countryLatitudeSpan
        case .offMap: false
        }
    }

    /// The least a map frames, in degrees of latitude, to show a city's
    /// posts: about 28 km, Paris within its ring road and a little more.
    public static let cityLatitudeSpan = 0.25
    /// The same for a country's: about 550 km.
    public static let countryLatitudeSpan = 5.0
}

/// A neighbourhood on the map (#2930): a cell about the size of the H3
/// resolution-7 cell the contracts index the map by (`h3_index_r7`, ~5 km²,
/// "a district"), and the point every place inside it is shown at — its
/// centre. Pure.
///
/// ⚠️ NOT H3. The app has no H3 kernel (`H3CellGeometry` only parses an
/// index); this is a grid of the same scale (`PlaceGrid`), about 2.2 km ×
/// 2.2 km. The server snaps to its own cells; what matters here is that
/// nothing leaves the device, or the mock serves, more precisely than this.
public enum NeighbourhoodCell {
    /// A row's height, in degrees of latitude (~2.2 km).
    public static let latitudeStep = 0.02

    /// The centre of the cell holding `latitude`, `longitude`. A centre is
    /// its own cell's: snapping twice changes nothing.
    public static func centre(latitude: Double, longitude: Double) -> (latitude: Double, longitude: Double) {
        PlaceGrid.centre(latitude: latitude, longitude: longitude, step: latitudeStep)
    }
}

/// The area a place outside every known city stands for at City level
/// (#3100): a cell about 55 km × 55 km, so a village is one of many in it and
/// its name or point is never what others see. The same grid as
/// `NeighbourhoodCell`, twenty-five times wider.
public enum CityAreaCell {
    /// A row's height, in degrees of latitude (~55 km).
    public static let latitudeStep = 0.5

    /// The centre of the area holding `latitude`, `longitude`; its own
    /// area's, so snapping twice changes nothing.
    public static func centre(latitude: Double, longitude: Double) -> (latitude: Double, longitude: Double) {
        PlaceGrid.centre(latitude: latitude, longitude: longitude, step: latitudeStep)
    }
}

/// A grid of cells as wide as they are high on the ground: rows `step`
/// degrees of latitude high, and in each row columns of `step` over the
/// cosine of the row's middle. Pure.
enum PlaceGrid {
    static func centre(latitude: Double, longitude: Double, step: Double) -> (latitude: Double, longitude: Double) {
        let clampedLatitude = min(max(latitude, -90), 90)
        let rowCount = (180 / step).rounded()
        let row = min(((clampedLatitude + 90) / step).rounded(.down), rowCount - 1)
        let centreLatitude = -90 + (row + 0.5) * step
        let width = longitudeStep(atLatitude: centreLatitude, step: step)
        let wrapped = wrap(longitude)
        let column = ((wrapped + 180) / width).rounded(.down)
        let start = -180 + column * width
        // The row's last cell stops at the antimeridian, often short: its
        // centre is the middle of what it has.
        let end = min(start + width, 180)
        return (centreLatitude, (start + end) / 2)
    }

    /// A column's width in a row whose middle is `latitude`: as wide on the
    /// ground as a row is high, and at most 2° near the poles.
    static func longitudeStep(atLatitude latitude: Double, step: Double) -> Double {
        let cosine = max(cos(latitude * .pi / 180), step / 2)
        return step / cosine
    }

    /// `longitude` in [-180, 180).
    static func wrap(_ longitude: Double) -> Double {
        var value = longitude.truncatingRemainder(dividingBy: 360)
        if value >= 180 { value -= 360 }
        if value < -180 { value += 360 }
        return value
    }
}
