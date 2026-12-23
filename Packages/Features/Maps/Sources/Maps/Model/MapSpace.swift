import CoreGraphics

/// What stands behind a point of the screen, the map or space (#3137): zoomed
/// all the way out, the globe leaves the foot of the screen, and what is
/// written there is on space — dark in light mode too.
///
/// Told from the camera (`MapFacesFrame.globeDisc`), never from the pixels.
/// Pure.
enum MapSpace {
    enum Side: Equatable, Sendable {
        case map, space
    }

    /// What the camera sees of the world.
    enum World: Equatable, Sendable {
        /// The flat map: it fills the screen.
        case flat
        /// Between the flat map and the globe, or a globe with no outline on
        /// the screen: nothing is known of its edge.
        case turning
        case globe(PlacementProjection.Disc)
    }

    /// How far past the globe's edge a point goes before it changes side, in
    /// points: a finger resting at the limit changes nothing. No more than
    /// that: 3 points past, most of the (i) stood dark on black.
    static let margin = 1.0

    /// The side `point` is on, `last` being where it was: kept within the
    /// margin, and while the edge isn't known.
    static func side(at point: CGPoint, of world: World, last: Side?) -> Side {
        switch world {
        case .flat: return .map
        case .turning: return last ?? .map
        case .globe(let disc):
            let past = Double(hypot(point.x - disc.centre.x, point.y - disc.centre.y)) - disc.radius
            if let last, abs(past) <= margin { return last }
            return past > 0 ? .space : .map
        }
    }

    /// Where the globe's edge is about a point: how far past it the point
    /// is, in points (negative on the map), and which way space lies.
    struct Edge: Equatable, Sendable {
        var past: Double
        /// A unit vector.
        var outward: CGVector

        /// The edge nowhere near.
        static let onMap = Edge(past: -.infinity, outward: CGVector(dx: 0, dy: 1))
        static let onSpace = Edge(past: .infinity, outward: CGVector(dx: 0, dy: 1))
    }

    /// The edge about `point`, `last` while it isn't known.
    static func edge(at point: CGPoint, of world: World, last: Edge?) -> Edge {
        switch world {
        case .flat: return .onMap
        case .turning: return last ?? .onMap
        case .globe(let disc):
            let dx = point.x - disc.centre.x, dy = point.y - disc.centre.y
            let far = hypot(dx, dy)
            guard far > 0 else { return .onMap }
            return Edge(past: Double(far) - disc.radius, outward: CGVector(dx: dx / far, dy: dy / far))
        }
    }
}

extension MapFacesFrame {
    /// The world as this frame draws it.
    var world: MapSpace.World {
        guard phase > 0 else { return .flat }
        return globeDisc.map(MapSpace.World.globe) ?? .turning
    }
}
