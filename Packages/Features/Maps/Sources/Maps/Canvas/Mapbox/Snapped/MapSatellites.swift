import CoreGraphics
import Foundation

// The heard face's satellites (#2982, the owner 2026-12-16: a magnifier
// round the heard face): the faces a step reaches from it — its EIGHT
// NEAREST laid faces by true distance (the owner after r18: keeping each
// direction's first face left a face first two ways kept once and the other
// way empty, so near faces up-right could not be reached), each given ONE of
// the eight crown axes (E, NE, N, NW, W, SW, S, SE), one face per axis, by
// the assignment that fits their true bearings best (`assign`).
//
// ⚠️ NEVER PAST `maxOffAxis` (67.5°, the owner after r19: Δ99° and Δ68°
// read as wrong ways, tethers ~200 pt). A face goes on an axis only if its
// true bearing lies within it; one of the eight that fits no free axis is
// no satellite. An axis none of the eight takes takes the next nearest face
// that fits it, among the `reach` nearest; none, it stays empty.
//
// ⚠️ NEVER FARTHER THAN `maxTrueDistance` (#2991): a face whose true
// place lies farther from the heard face than that, in points at the zoom
// of the freeze, joins no crown — drawn in its cell beside the heard face,
// a face kilometres away read as a neighbour, its tether alone telling the
// truth. Its way takes a nearer face that fits, else stays empty. Points on
// the screen, so the cap follows the zoom: the same reach on the screen at
// a street's zoom and a city's.
//
// ⚠️ FROZEN. Worked out ONCE when a face becomes heard — the step's commit,
// the opening's pick, the halo back after the viewer's own pan or zoom —
// from the faces as LAID then (the pass's layout before the lens: a face
// the crown's keep-out dropped to a dot, or whose picture has not landed,
// counts), and held till the next. Never from the layout they change: they
// grow, push the others, and would change who is one, again and again.
//
// ⚠️ ONE SETTLE, THEN HELD (`owesSettle`, the owner after r22: « un seul
// recalcul »). Frozen while the faces still arrive — the opening's, a
// step's commit — a crown held one satellite, or none on a way a face
// showed (r19, r21); worked out again at every pass that laid a new face
// (r21), it re-formed up to six times within seconds of a landing, a
// back-and-forth. Now each crown is worked out again exactly ONCE, when
// the faces have stopped arriving (`MapCrownSettle`: a quiet spell after
// the last pass at rest, never later than its cap after the landing),
// unless a finger has landed on the map since (`touches`); then it is held
// till the next focus.
//
// ⚠️ NO AXIS POINTS TO A FACE NOT DRAWN (`replacing`, the owner after r21:
// after a step, E's satellite was laid no more — the pass hid it — and a
// swipe right met nothing while a face stood there). A satellite the pass
// no longer lays gives its axis to the nearest face drawn on the screen
// that fits it and is no satellite drawn, as a freeze would; none, the
// axis stays empty. Only a satellite really gone: a drawn one is never
// swapped for a better one (r23) — and a way's reserve the lens drew is
// held as its satellite (`holdingDrawn`), so its first candidate seated
// again never takes the way back.
//
// They are the step's targets (`target`): a swipe lands on the satellite
// whose axis lies nearest its own way, within ±45°; an empty axis, its
// neighbour within ±45° answers; none, the way is empty (#2989): nothing
// steps, the heard face leans and springs back (`MapEmptyWayLean`). Pure.
//
// ⚠️ A TARGET IS ONLY WHAT IS DRAWN ON ITS AXIS (r22, the owner: « a target
// must never be reachable if another target lies on its path »). Each way
// owns its cell of the crown's grid (#2994); the lens seats a satellite
// there or not at all, and drops one whose path another satellite lies on
// (`PlacementSatellites.Outcome`). A way whose satellite found no seat
// takes its next reserve that does (`reserves`, the next nearest faces that
// fit it), else stays empty. The targets are the crown as drawn (`drawn`):
// a satellite the layout did not seat on its way is none.
//
// They are drawn in a crown round the heard face, a fixed 3×3 grid, each
// on its way's cell (`PlacementSatellites.Grid`, #2994, the owner 2026-12-17):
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
    /// Each way's next candidates (#2982, r22): the next nearest faces
    /// whose bearing fits it within `maxOffAxis`, no satellite, nearest
    /// first, `reservesPerWay` at most — the way's satellite when the one
    /// before finds no seat on its grid cell. By way, then nearest.
    var reserves: [Satellite] = []
    /// The fingers that had landed on the map at the freeze
    /// (`MapFingerWatch.touches`): one landed since, they owe no settle —
    /// they are held as they stand.
    var touches = 0
    /// Frozen as the heard face came (the opening's pick, a step's commit,
    /// the halo back): worked out again ONCE, when the faces have stopped
    /// arriving (#2982, r23, `MapCrownSettle`), then held.
    var owesSettle = false

    var ids: Set<String> { Set(satellites.map(\.id)) }

    /// Whether its one settle works it out again (#2982, r23): owed, and no
    /// finger landed on the map since its freeze (`touches` then,
    /// `touchesNow` now) — else it is held as it stands.
    func recomputesAtSettle(touchesNow: Int) -> Bool {
        owesSettle && touches == touchesNow
    }

    /// What the placement reads (`PlacementSatellites`): each way's axis
    /// and its candidates, its satellite first, then its reserves.
    var placement: PlacementSatellites {
        let crown = Self.ways.indices.compactMap { way -> PlacementSatellites.Way? in
            let ids = (satellites + reserves).filter { $0.way == way }.map(\.id)
            return ids.isEmpty ? nil : PlacementSatellites.Way(axis: Self.ways[way].vector, candidates: ids)
        }
        return PlacementSatellites(heard: heard, ways: crown)
    }

    /// The crown as the layout drew it (#2982, r22): on each way, the
    /// candidate the lens seated on that way's axis — its satellite, else a
    /// reserve — none when none was (its grid seat refused, or another
    /// satellite on its path). What the steps reach and the overlay rings.
    func drawn(_ seated: [String: CGVector]) -> MapSatellites {
        let picks = Self.ways.indices.compactMap { way -> Satellite? in
            let axis = Self.ways[way].vector
            return (satellites + reserves).first { $0.way == way && seated[$0.id] == axis }
        }
        var drawn = MapSatellites(heard: heard, origin: origin, zoom: zoom, satellites: picks)
        drawn.touches = touches
        drawn.owesSettle = owesSettle
        return drawn
    }

    /// The same crown, each way whose drawn candidate (`seated`) is a
    /// reserve given it as its satellite (#2982, r23, the owner: never a
    /// drawn satellite swapped for a better one): its satellite before
    /// becomes its first reserve, so a later pass that could seat it again
    /// keeps the one drawn. Unchanged when every way draws its satellite.
    func holdingDrawn(_ seated: [String: CGVector]) -> MapSatellites {
        var picks = satellites
        var spare = reserves
        for way in Self.ways.indices {
            let axis = Self.ways[way].vector
            guard let shown = spare.first(where: { $0.way == way && seated[$0.id] == axis }) else { continue }
            let before = picks.firstIndex { $0.way == way }
            let demoted = before.map { picks[$0] }
            if let before { picks.remove(at: before) }
            picks.append(shown)
            spare.removeAll { $0.id == shown.id }
            if let demoted { spare.insert(demoted, at: spare.firstIndex { $0.way == way } ?? spare.endIndex) }
        }
        guard picks != satellites else { return self }
        var held = MapSatellites(heard: heard, origin: origin, zoom: zoom, satellites: Self.sorted(picks))
        held.reserves = Self.ways.indices.flatMap { way in spare.filter { $0.way == way }.prefix(Self.reservesPerWay) }
        held.touches = touches
        held.owesSettle = owesSettle
        return held
    }

    /// The most reserves a way keeps (#2982, r22).
    static let reservesPerWay = 2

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

    /// The most a satellite's true bearing lies off its axis (#2982, the
    /// owner after r19): 67.5°, radians.
    static let maxOffAxis = 67.5 * Double.pi / 180

    /// How many of the nearest faces a freeze looks at (#2982): the eight
    /// nearest, then the next ones for an axis none of them takes.
    static let reach = 24

    /// The farthest a satellite's true place lies from the heard face's,
    /// centre to centre, in points on the screen at the freeze's zoom
    /// (#2991): a face farther is no satellite, nor a reserve. The tunable
    /// the owner picks on the device; 220 pt is about twice the crown's
    /// reach round a heard media (a corner cell's centre ~150 pt out).
    static let maxTrueDistance = 220.0

    /// `heard`'s satellites among `candidates` (the faces laid now, at
    /// their true places), at `zoom`: of the `ways.count` nearest to it
    /// within `maxTrueDistance`,
    /// centre to centre (ties: the id), each on the axis `assign` gives it,
    /// if any; then each axis left empty takes the next nearest face whose
    /// bearing fits it within `maxOffAxis`, up to the `reach` nearest — a
    /// face fitting two, the one it fits best (`fill`). Nil when `heard` is
    /// not laid.
    static func freeze(
        heard: String, among candidates: [MapSnappedPick.Candidate], zoom: Double
    ) -> MapSatellites? {
        guard let origin = candidates.first(where: { $0.id == heard })?.aimCentre else { return nil }
        let ranked = Self.ranked(candidates, from: origin, heard: heard)
        let nearest = ranked.prefix(ways.count)
        var picks: [Satellite] = zip(nearest, assign(nearest.map(\.bearing))).compactMap { near, way in
            way.map { Satellite(id: near.face.id, way: $0, bearing: near.bearing, frame: near.face.aimFrame) }
        }
        // The axes left empty: the next nearest that fits, if any.
        var empty = Set(ways.indices).subtracting(picks.map(\.way))
        picks += Self.fill(&empty, from: ranked.dropFirst(ways.count))
        var frozen = MapSatellites(heard: heard, origin: origin, zoom: zoom, satellites: Self.sorted(picks))
        frozen.reserves = Self.reserves(besides: picks, from: ranked)
        return frozen
    }

    /// The same crown, each satellite in `undrawn` (the pass lays it no
    /// more) replaced (#2982, the owner after r21): its axis takes the
    /// nearest face of `candidates` (the faces laid now, at their true
    /// places) that is `shown` — drawn on the screen now — and no satellite,
    /// none `drawn` in the crown now either (r23: a drawn satellite never
    /// changes way), among the `reach` nearest, whose bearing fits it within
    /// `maxOffAxis`; a face fitting two freed axes, the one it fits best
    /// (`fill`). None: the axis stays empty. The others stay as frozen,
    /// their reserves too; a freed axis takes new ones.
    func replacing(
        _ undrawn: Set<String>, among candidates: [MapSnappedPick.Candidate], shown: Set<String>,
        drawn: Set<String> = []
    ) -> MapSatellites {
        let kept = satellites.filter { !undrawn.contains($0.id) }
        guard kept.count < satellites.count else { return self }
        let centre = candidates.first(where: { $0.id == heard })?.aimCentre ?? origin
        let taken = Set(kept.map(\.id)).union(drawn)
        let free = Self.ranked(candidates, from: centre, heard: heard).filter { near in
            shown.contains(near.face.id) && !taken.contains(near.face.id)
        }
        let freed = Set(satellites.filter { undrawn.contains($0.id) }.map(\.way))
        var empty = freed
        let picks = kept + Self.fill(&empty, from: free)
        let ids = Set(picks.map(\.id))
        var replaced = MapSatellites(heard: heard, origin: origin, zoom: zoom, satellites: Self.sorted(picks))
        let held = reserves.filter { !freed.contains($0.way) && !ids.contains($0.id) && !undrawn.contains($0.id) }
        let fresh = Self.reserves(besides: picks, from: free).filter { freed.contains($0.way) }
        replaced.reserves = Self.ways.indices.flatMap { way in (held + fresh).filter { $0.way == way } }
        replaced.touches = touches
        replaced.owesSettle = owesSettle
        return replaced
    }

    /// A face round the heard one: how far, and its true bearing.
    private struct Near {
        let face: MapSnappedPick.Candidate
        let distance: Double
        let bearing: Double
    }

    /// The `reach` nearest of `candidates` to `origin`, centre to centre
    /// (ties: the id), `heard` left out, none past `maxTrueDistance`
    /// (#2991).
    private static func ranked(
        _ candidates: [MapSnappedPick.Candidate], from origin: CGPoint, heard: String
    ) -> [Near] {
        let near = candidates.filter { $0.id != heard }.map { candidate in
            let centre = candidate.aimCentre
            let dx = Double(centre.x - origin.x), dy = Double(centre.y - origin.y)
            return Near(face: candidate, distance: (dx * dx + dy * dy).squareRoot(), bearing: atan2(dy, dx))
        }.filter { $0.distance <= maxTrueDistance }
        return Array(near.sorted { ($0.distance, $0.face.id) < ($1.distance, $1.face.id) }.prefix(reach))
    }

    /// Each of `ranked` in turn, nearest first, on the axis of `empty` its
    /// bearing fits best within `maxOffAxis`, if any; that axis no longer
    /// empty.
    private static func fill(_ empty: inout Set<Int>, from ranked: some Sequence<Near>) -> [Satellite] {
        var picks: [Satellite] = []
        for near in ranked where !empty.isEmpty {
            let fits = empty.map { (way: $0, angle: angle(near.bearing, way: $0)) }
                .filter { $0.angle <= maxOffAxis + 1e-9 }
            guard let best = fits.min(by: { ($0.angle, $0.way) < ($1.angle, $1.way) }) else { continue }
            picks.append(Satellite(id: near.face.id, way: best.way, bearing: near.bearing, frame: near.face.aimFrame))
            empty.remove(best.way)
        }
        return picks
    }

    /// Each way's reserves among `ranked` (nearest first): the faces that
    /// are no satellite in `picks` and whose bearing fits the way within
    /// `maxOffAxis`, `reservesPerWay` at most — a face may stand by for two
    /// ways; the lens seats it on one at most.
    private static func reserves(besides picks: [Satellite], from ranked: [Near]) -> [Satellite] {
        let taken = Set(picks.map(\.id))
        return ways.indices.flatMap { way in
            ranked.filter { !taken.contains($0.face.id) && angle($0.bearing, way: way) <= maxOffAxis + 1e-9 }
                .prefix(reservesPerWay)
                .map { Satellite(id: $0.face.id, way: way, bearing: $0.bearing, frame: $0.face.aimFrame) }
        }
    }

    /// By way, then id.
    private static func sorted(_ satellites: [Satellite]) -> [Satellite] {
        satellites.sorted { ($0.way, $0.id) < ($1.way, $1.id) }
    }

    /// One axis in `ways`, or none, for each of `bearings` (radians; at
    /// most `ways.count`, nearest the heard face first), one face per axis,
    /// an axis only within `maxOffAxis` of the bearing: the assignment that
    /// gives the most faces an axis; ties, the least total angle between
    /// each bearing and its axis; then the least sum of their squares (no
    /// two tethers crossing for nothing); then the nearer face's angle the
    /// smaller, face by face (none, last); then the axes in `ways`' order.
    /// Searched with each face's best axes first and none last, the
    /// hopeless pruned: a face fits four axes at most, so 5⁸ leaves at
    /// worst, far fewer pruned, once a freeze.
    static func assign(_ bearings: [Double]) -> [Int?] {
        let count = min(bearings.count, ways.count)
        guard count > 0 else { return [] }
        let tolerance = 1e-9
        let off = bearings.prefix(count).map { bearing in ways.indices.map { angle(bearing, way: $0) } }
        // Each face's axes within the limit, the best fitting first: a good
        // assignment early prunes the rest.
        let order = off.map { angles in
            ways.indices.filter { angles[$0] <= maxOffAxis + tolerance }.sorted { (angles[$0], $0) < (angles[$1], $1) }
        }
        var best: Assignment?
        var current = Assignment()
        var used = 0
        func search(_ face: Int) {
            if let best {
                // Even every face left given an axis cannot reach the best.
                let reachable = current.given + count - face
                if reachable < best.given || (reachable == best.given && current.total > best.total + tolerance) {
                    return
                }
            }
            guard face < count else {
                if best.map({ current.beats($0, tolerance: tolerance) }) ?? true { best = current }
                return
            }
            for axis in order[face] where used & (1 << axis) == 0 {
                used |= 1 << axis
                current.push(axis, angle: off[face][axis])
                search(face + 1)
                current.pop()
                used &= ~(1 << axis)
            }
            // No axis fits: this face is no satellite.
            current.push(nil, angle: .infinity)
            search(face + 1)
            current.pop()
        }
        search(0)
        return best?.axes ?? []
    }

    /// An assignment under way in `assign`: each face's axis or none, and
    /// what ranks it.
    private struct Assignment {
        var axes: [Int?] = []
        /// Each face's angle off its axis; none, infinity.
        var angles: [Double] = []
        var given = 0
        var total = 0.0
        var squares = 0.0

        mutating func push(_ axis: Int?, angle: Double) {
            axes.append(axis)
            angles.append(angle)
            guard axis != nil else { return }
            given += 1
            total += angle
            squares += angle * angle
        }

        mutating func pop() {
            let angle = angles.removeLast()
            guard axes.removeLast() != nil else { return }
            given -= 1
            total -= angle
            squares -= angle * angle
        }

        /// Whether it ranks before `other`: more faces given an axis, then
        /// less total angle, then less sum of squares, then face by face
        /// the smaller angle. Equal: no (the first found, in axis order).
        func beats(_ other: Assignment, tolerance: Double) -> Bool {
            if given != other.given { return given > other.given }
            if abs(total - other.total) > tolerance { return total < other.total }
            if abs(squares - other.squares) > tolerance { return squares < other.squares }
            for (angle, held) in zip(angles, other.angles) where angle != held {
                if angle.isInfinite || held.isInfinite { return held.isInfinite }
                if abs(angle - held) > tolerance { return angle < held }
            }
            return false
        }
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

/// When a crown's one settle comes (#2982, r23, the owner: « un seul
/// recalcul »): after its landing — the first pass at rest once it was
/// frozen — the faces still arrive, a pass at rest each; the settle waits
/// for `quiet` without one, never past `cap` after the landing, so it never
/// waits forever. Then the canvas works the crown out again, once
/// (`MapboxCanvas.settleCrown`).
@MainActor
final class MapCrownSettle {
    /// The quiet spell, in seconds, that tells the faces have arrived.
    nonisolated static let quiet: CFTimeInterval = 0.4
    /// The latest the settle comes after the landing, in seconds.
    nonisolated static let cap: CFTimeInterval = 1.5

    private var landedAt: CFTimeInterval?
    private var task: Task<Void, Never>?

    /// When the settle is due after a pass at rest at `now`, the crown
    /// having landed at `landed`. Pure.
    nonisolated static func due(now: CFTimeInterval, landed: CFTimeInterval) -> CFTimeInterval {
        min(now + quiet, landed + cap)
    }

    /// A new crown, or none owed any more: no settle waits.
    func reset() {
        task?.cancel()
        task = nil
        landedAt = nil
    }

    /// A pass at rest at `now` (the first is the landing): `settle` runs
    /// when due, unless another pass comes first or `reset`.
    func passAtRest(now: CFTimeInterval, settle: @escaping @MainActor @Sendable () -> Void) {
        let landed = landedAt ?? now
        landedAt = landed
        let wait = max(0, Self.due(now: now, landed: landed) - now)
        task?.cancel()
        task = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.task = nil
            settle()
        }
    }
}
