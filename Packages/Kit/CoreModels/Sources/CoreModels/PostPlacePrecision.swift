import Foundation

/// How precisely a post's place reaches other people (#2930): never more
/// precisely than a neighbourhood — always for 13–17, by default for
/// everyone. The server owns the rule (core-platform-backend#1007); the app
/// sends no more than it, and never relies on hiding a point it received.
public enum PostPlacePrecision: String, Sendable, Equatable, Codable {
    /// The neighbourhood's cell (`NeighbourhoodCell`): "around here".
    case neighbourhood
    /// The place as the author chose it. An adult's opt-in, for one post;
    /// nothing offers it yet (its own issue).
    case precise

    /// What a post's place is published at: a teen's is a neighbourhood
    /// whatever was asked; anyone else's is what they asked — a
    /// neighbourhood unless they opted into precise.
    public static func published(requested: PostPlacePrecision, isMinor: Bool) -> PostPlacePrecision {
        isMinor ? .neighbourhood : requested
    }

    /// The point sent for `latitude`, `longitude` at this precision.
    public func point(latitude: Double, longitude: Double) -> (latitude: Double, longitude: Double) {
        switch self {
        case .neighbourhood: return NeighbourhoodCell.centre(latitude: latitude, longitude: longitude)
        case .precise: return (latitude: latitude, longitude: longitude)
        }
    }
}

/// A neighbourhood on the map (#2930): a cell about the size of the H3
/// resolution-7 cell the contracts index the map by (`h3_index_r7`, ~5 km²,
/// "a district"), and the point every place inside it is shown at — its
/// centre. Pure.
///
/// ⚠️ NOT H3. The app has no H3 kernel (`H3CellGeometry` only parses an
/// index); this is a grid of the same scale: rows `latitudeStep` high, and
/// in each row columns as wide on the ground (a step of longitude over the
/// cosine of the row's middle), about 2.2 km × 2.2 km. The server snaps to
/// its own cells; what matters here is that nothing leaves the device, or
/// the mock serves, more precisely than this.
public enum NeighbourhoodCell {
    /// A row's height, in degrees of latitude (~2.2 km).
    public static let latitudeStep = 0.02

    /// The centre of the cell holding `latitude`, `longitude`. A centre is
    /// its own cell's: snapping twice changes nothing.
    public static func centre(latitude: Double, longitude: Double) -> (latitude: Double, longitude: Double) {
        let clampedLatitude = min(max(latitude, -90), 90)
        let rowCount = (180 / latitudeStep).rounded()
        let row = min(((clampedLatitude + 90) / latitudeStep).rounded(.down), rowCount - 1)
        let centreLatitude = -90 + (row + 0.5) * latitudeStep
        let step = longitudeStep(atLatitude: centreLatitude)
        let wrapped = wrap(longitude)
        let column = ((wrapped + 180) / step).rounded(.down)
        let start = -180 + column * step
        // The row's last cell stops at the antimeridian, often short: its
        // centre is the middle of what it has.
        let end = min(start + step, 180)
        return (centreLatitude, (start + end) / 2)
    }

    /// A column's width in a row whose middle is `latitude`: as wide on the
    /// ground as a row is high, and at most 2° near the poles.
    static func longitudeStep(atLatitude latitude: Double) -> Double {
        let cosine = max(cos(latitude * .pi / 180), latitudeStep / 2)
        return latitudeStep / cosine
    }

    /// `longitude` in [-180, 180).
    static func wrap(_ longitude: Double) -> Double {
        var value = longitude.truncatingRemainder(dividingBy: 360)
        if value >= 180 { value -= 360 }
        if value < -180 { value += 360 }
        return value
    }
}
