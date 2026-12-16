import CoreGraphics
import Foundation

// The heard face's satellites (#2982, the owner 2026-12-16: a magnifier
// round the heard face): the faces a step reaches from it — at most one per
// direction over eight (E, NE, N, NW, W, SW, S, SE), each direction's first
// face by the corridor's rule (`MapSnappedAim`: the first the way meets,
// else the nearest within ±45°), a face found two ways kept once, with the
// way nearest its bearing.
//
// ⚠️ FROZEN. Worked out ONCE when a face becomes heard — the step's commit,
// the opening's pick, the halo back after the viewer's own pan or zoom —
// from the faces as drawn then, and held till the next. Never from the
// layout they change: they grow, push the others, and would change who is
// one, again and again.
//
// They are the step's targets (`target`): a swipe lands on the satellite
// whose way lies nearest its own, within ±45°; none that way, the map looks
// off the screen and farther, as before. Pure.
//
// They are drawn in a crown round the heard face, each on its way's axis
// just outside its outline (`PlacementSatellites.seat`, the owner
// 2026-12-16): the target is read from the way frozen here, never from where
// a satellite is drawn, so the crown never changes which face a swipe
// reaches. They are frozen from the faces' true places (the canvas's
// `freezeSatellites`), never from a crown's seats: steps never drift.

struct MapSatellites: Equatable {
    /// One satellite: its face, the way it was found, its bearing from the
    /// heard face and its frame, as they stood at the freeze.
    struct Satellite: Equatable {
        let id: String
        /// Its way in `ways`.
        let way: Int
        /// Radians, on the screen (y down): `atan2(dy, dx)`.
        let bearing: Double
        let frame: MapSnappedPick.Frame
    }

    /// The heard face they are round.
    let heard: String
    /// The heard face's drawn centre at the freeze.
    let origin: CGPoint
    /// The camera's zoom at the freeze: past `PlacementFreeze.zoomTolerance`,
    /// they are worked out again at the next rest.
    let zoom: Double
    /// By way.
    let satellites: [Satellite]

    var ids: Set<String> { Set(satellites.map(\.id)) }

    /// What the placement reads (`PlacementSatellites`): the ids and each
    /// one's way, the axis it sits on round the heard face.
    var placement: PlacementSatellites {
        var axes: [String: CGVector] = [:]
        for satellite in satellites { axes[satellite.id] = Self.ways[satellite.way].vector }
        return PlacementSatellites(heard: heard, ids: ids, axes: axes)
    }

    /// The eight ways, on the screen (y down), with their names.
    static let ways: [(name: String, vector: CGVector)] = {
        let diagonal = CGFloat(0.5.squareRoot())
        return [
            ("E", CGVector(dx: 1, dy: 0)), ("NE", CGVector(dx: diagonal, dy: -diagonal)),
            ("N", CGVector(dx: 0, dy: -1)), ("NW", CGVector(dx: -diagonal, dy: -diagonal)),
            ("W", CGVector(dx: -1, dy: 0)), ("SW", CGVector(dx: -diagonal, dy: diagonal)),
            ("S", CGVector(dx: 0, dy: 1)), ("SE", CGVector(dx: diagonal, dy: diagonal)),
        ]
    }()

    /// `heard`'s satellites among `candidates` (the faces drawn now, as
    /// drawn), at `zoom`. Nil when `heard` is not drawn.
    static func freeze(
        heard: String, among candidates: [MapSnappedPick.Candidate], zoom: Double, tuning: MapSnappedNavTuning
    ) -> MapSatellites? {
        guard let origin = candidates.first(where: { $0.id == heard })?.aimCentre else { return nil }
        var picks: [String: Satellite] = [:]
        for (way, entry) in ways.enumerated() {
            guard let first = MapSnappedAim.ranked(
                from: origin, direction: entry.vector, onScreen: candidates, offScreen: { [] }, reach: 0,
                excluding: heard, seen: [], tuning: tuning, whole: false
            ).first else { continue }
            let centre = first.aimCentre
            let bearing = atan2(Double(centre.y - origin.y), Double(centre.x - origin.x))
            let found = Satellite(id: first.id, way: way, bearing: bearing, frame: first.aimFrame)
            // Found two ways: kept once, with the way nearest its bearing.
            if let held = picks[first.id], angle(bearing, way: held.way) <= angle(bearing, way: way) { continue }
            picks[first.id] = found
        }
        let satellites = picks.values.sorted { ($0.way, $0.id) < ($1.way, $1.id) }
        return MapSatellites(heard: heard, origin: origin, zoom: zoom, satellites: satellites)
    }

    /// The satellite a step `direction` lands on, as drawn now among
    /// `drawn`: the one whose way — the axis it is drawn on — lies nearest
    /// the step's, within `fallbackCone` (±45°); ties, the recorded bearing
    /// nearer the step's, then the nearer at the freeze. Nil: none answers
    /// that way (or it is no longer drawn).
    func target(
        _ direction: CGVector, among drawn: [MapSnappedPick.Candidate], tuning: MapSnappedNavTuning
    ) -> MapSnappedPick.Candidate? {
        guard hypot(direction.dx, direction.dy) > 0 else { return nil }
        let way = atan2(Double(direction.dy), Double(direction.dx))
        let half = tuning.fallbackCone * .pi / 180
        var best: (face: MapSnappedPick.Candidate, angle: Double, bearing: Double, distance: Double)?
        for satellite in satellites {
            let angle = Self.angle(way, way: satellite.way)
            guard angle <= half + 1e-9, let face = drawn.first(where: { $0.id == satellite.id }) else { continue }
            let bearing = Self.difference(satellite.bearing, way)
            let centre = satellite.frame.centre
            let distance = hypot(Double(centre.x - origin.x), Double(centre.y - origin.y))
            if let held = best, (held.angle, held.bearing, held.distance) <= (angle, bearing, distance) { continue }
            best = (face, angle, bearing, distance)
        }
        return best?.face
    }

    /// `bearing`'s angle off way `way` (radians).
    private static func angle(_ bearing: Double, way: Int) -> Double {
        let vector = ways[way].vector
        return difference(bearing, atan2(Double(vector.dy), Double(vector.dx)))
    }

    /// The angle between two bearings, 0 to π.
    static func difference(_ lhs: Double, _ rhs: Double) -> Double {
        let turn = abs(lhs - rhs).truncatingRemainder(dividingBy: 2 * .pi)
        return min(turn, 2 * .pi - turn)
    }
}

extension MapSnappedPick.Candidate {
    /// Its drawn frame, at its drawn size, moved to where the pass laid it
    /// (`centre`): its true place (#2982), what the satellites are frozen
    /// from.
    var atLaidPlace: MapSnappedPick.Candidate {
        var moved = self
        moved.drawn = drawn.map { MapSnappedPick.Frame(centre: centre, halves: $0.halves, corner: $0.corner) }
        return moved
    }
}
