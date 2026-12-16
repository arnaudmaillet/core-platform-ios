import CoreGraphics
import Foundation

// The heard face's satellites (#2982, the owner 2026-12-16: a magnifier
// round the heard face): the faces a step reaches from it — its EIGHT
// NEAREST laid faces by true distance (the owner after r18: keeping each
// direction's first face left a face first two ways kept once and the other
// way empty, so near faces up-right could not be reached), each given ONE of
// the eight crown axes (E, NE, N, NW, W, SW, S, SE), one face per axis, by
// the assignment that fits their true bearings best (`assign`). Fewer than
// eight faces drawn: all of them, some axes empty.
//
// ⚠️ FROZEN. Worked out ONCE when a face becomes heard — the step's commit,
// the opening's pick, the halo back after the viewer's own pan or zoom —
// from the faces as LAID then (the pass's layout before the lens: a face
// the crown's keep-out dropped to a dot, or whose picture has not landed,
// counts), and held till the next. Never from the layout they change: they
// grow, push the others, and would change who is one, again and again.
//
// ⚠️ THE OPENING SETTLES (`settles`, the owner after r19): frozen while
// the opening's faces still arrive, a crown held one satellite. A crown
// that came without a step is worked out again after a pass at rest that
// lays a face its freezes never saw (`outgrown`), till the first step; the
// faces seen only grow (`considered`), so it never loops.
//
// They are the step's targets (`target`): a swipe lands on the satellite
// whose axis lies nearest its own way, within ±45°; an empty axis, its
// neighbour within ±45° answers; none, the map looks off the screen and
// farther, as before. Pure.
//
// They are drawn in a crown round the heard face, each on its axis just
// outside its outline (`PlacementSatellites.seat`, the owner 2026-12-16):
// the target is read from the axis frozen here, never from where a satellite
// is drawn, so the crown never changes which face a swipe reaches. They are
// frozen from the faces' true places (the canvas's `freezeSatellites`),
// never from a crown's seats: steps never drift.

struct MapSatellites: Equatable {
    /// One satellite: its face, the axis it was given, its true bearing
    /// from the heard face and its frame, as they stood at the freeze.
    struct Satellite: Equatable {
        let id: String
        /// Its axis in `ways`: the one the assignment gave it (`assign`).
        let way: Int
        /// Its true bearing, radians, on the screen (y down):
        /// `atan2(dy, dx)` — its tether's and the debug overlay's.
        let bearing: Double
        let frame: MapSnappedPick.Frame

        /// Its true bearing's angle off its axis (radians, 0 to π).
        var offAxis: Double { MapSatellites.angle(bearing, way: way) }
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
    /// Whether a pass at rest may work them out again (`outgrown`): the
    /// heard face came without a step — the opening, the halo back — and
    /// none was made since. A step's are held.
    var settles = false
    /// The faces they were frozen among, with every earlier freeze's for
    /// this heard face while it settles.
    var considered: Set<String> = []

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

    /// `heard`'s satellites among `candidates` (the faces laid now, at
    /// their true places), at `zoom`: the `ways.count` nearest to it, centre
    /// to centre (ties: the id), each on the axis `assign` gives it. Nil
    /// when `heard` is not laid. `settles` and the faces `seen` before:
    /// `settles`, `considered`.
    static func freeze(
        heard: String, among candidates: [MapSnappedPick.Candidate], zoom: Double, settles: Bool = false,
        seen: Set<String> = []
    ) -> MapSatellites? {
        guard let origin = candidates.first(where: { $0.id == heard })?.aimCentre else { return nil }
        let nearest = candidates.filter { $0.id != heard }.map { candidate in
            let centre = candidate.aimCentre
            let dx = Double(centre.x - origin.x), dy = Double(centre.y - origin.y)
            return (face: candidate, distance: (dx * dx + dy * dy).squareRoot(), bearing: atan2(dy, dx))
        }.sorted { ($0.distance, $0.face.id) < ($1.distance, $1.face.id) }.prefix(ways.count)
        let axes = assign(nearest.map { $0.bearing })
        let satellites = zip(nearest, axes).map { near, way in
            Satellite(id: near.face.id, way: way, bearing: near.bearing, frame: near.face.aimFrame)
        }.sorted { ($0.way, $0.id) < ($1.way, $1.id) }
        var frozen = MapSatellites(heard: heard, origin: origin, zoom: zoom, satellites: satellites)
        frozen.settles = settles
        frozen.considered = seen.union(candidates.map(\.id))
        return frozen
    }

    /// Whether a pass at rest that lays `candidates` asks for them again
    /// (#2982, after r19): they settle, and it lays a face none of their
    /// freezes saw. A face gone (a dot, out of the screen) asks nothing:
    /// `considered` only grows, so a crown never re-freezes in a loop.
    func outgrown(by candidates: [MapSnappedPick.Candidate]) -> Bool {
        settles && candidates.contains { !considered.contains($0.id) }
    }

    /// One axis in `ways` for each of `bearings` (radians; at most
    /// `ways.count`, nearest the heard face first), one face per axis: the
    /// assignment with the least total angle between each bearing and its
    /// axis; ties, the least sum of their squares (no two tethers crossing
    /// for nothing), then the nearer face's angle the smaller, face by
    /// face, then the axes in `ways`' order. Every injective assignment is
    /// tried, each face's best axes first and the hopeless pruned: 8! =
    /// 40 320 at most, once a freeze.
    static func assign(_ bearings: [Double]) -> [Int] {
        let count = min(bearings.count, ways.count)
        guard count > 0 else { return [] }
        let axes = ways.map { atan2(Double($0.vector.dy), Double($0.vector.dx)) }
        let off = bearings.prefix(count).map { bearing in axes.map { difference(bearing, $0) } }
        // Each face's axes, the best fitting first: a good assignment early
        // prunes the rest.
        let order = off.map { angles in axes.indices.sorted { (angles[$0], $0) < (angles[$1], $1) } }
        var best: (axes: [Int], total: Double, squares: Double, angles: [Double])?
        var chosen: [Int] = [], angles: [Double] = [], used = 0
        func better(total: Double, squares: Double) -> Bool {
            guard let best else { return true }
            let tolerance = 1e-9
            if abs(total - best.total) > tolerance { return total < best.total }
            if abs(squares - best.squares) > tolerance { return squares < best.squares }
            for (angle, held) in zip(angles, best.angles) where abs(angle - held) > tolerance { return angle < held }
            return false
        }
        func search(_ face: Int, total: Double, squares: Double) {
            if let best, total > best.total + 1e-9 { return }
            guard face < count else {
                if better(total: total, squares: squares) { best = (chosen, total, squares, angles) }
                return
            }
            for axis in order[face] where used & (1 << axis) == 0 {
                let angle = off[face][axis]
                chosen.append(axis)
                angles.append(angle)
                used |= 1 << axis
                search(face + 1, total: total + angle, squares: squares + angle * angle)
                used &= ~(1 << axis)
                angles.removeLast()
                chosen.removeLast()
            }
        }
        search(0, total: 0, squares: 0)
        return best?.axes ?? []
    }

    /// The satellite a step `direction` lands on, as drawn now among
    /// `drawn`: the one whose axis — the one it is drawn on — lies nearest
    /// the step's, within `fallbackCone` (±45°); so with eight, every way
    /// answers, and an empty axis falls to its neighbour. A step exactly
    /// between two axes (a tie, to a rounding): the true bearing nearer the
    /// step's, then the nearer at the freeze, then the id. Nil: none answers
    /// that way (or it is no longer drawn).
    func target(
        _ direction: CGVector, among drawn: [MapSnappedPick.Candidate], tuning: MapSnappedNavTuning
    ) -> MapSnappedPick.Candidate? {
        guard hypot(direction.dx, direction.dy) > 0 else { return nil }
        let way = atan2(Double(direction.dy), Double(direction.dx))
        let half = tuning.fallbackCone * .pi / 180
        let tolerance = 1e-9
        var best: (face: MapSnappedPick.Candidate, angle: Double, bearing: Double, distance: Double)?
        for satellite in satellites {
            let angle = Self.angle(way, way: satellite.way)
            guard angle <= half + tolerance, let face = drawn.first(where: { $0.id == satellite.id }) else { continue }
            let bearing = Self.difference(satellite.bearing, way)
            let centre = satellite.frame.centre
            let distance = hypot(Double(centre.x - origin.x), Double(centre.y - origin.y))
            if let held = best {
                if abs(angle - held.angle) > tolerance {
                    if angle > held.angle { continue }
                } else if abs(bearing - held.bearing) > tolerance {
                    if bearing > held.bearing { continue }
                } else if (distance, face.id) >= (held.distance, held.face.id) {
                    continue
                }
            }
            best = (face, angle, bearing, distance)
        }
        return best?.face
    }

    /// `bearing`'s angle off way `way` (radians).
    static func angle(_ bearing: Double, way: Int) -> Double {
        let vector = ways[way].vector
        return difference(bearing, atan2(Double(vector.dy), Double(vector.dx)))
    }

    /// The angle between two bearings, 0 to π.
    static func difference(_ lhs: Double, _ rhs: Double) -> Double {
        let turn = abs(lhs - rhs).truncatingRemainder(dividingBy: 2 * .pi)
        return min(turn, 2 * .pi - turn)
    }
}
