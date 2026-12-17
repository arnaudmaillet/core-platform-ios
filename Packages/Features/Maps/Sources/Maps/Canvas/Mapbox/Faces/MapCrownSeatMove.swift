import CoreGraphics
import Foundation

/// A satellite changing seat stays in its own sector (#2992, the #2982
/// rule: no target ever drawn on another's path). The crown changes round
/// the same heard face — its one settle, a satellite replaced, a reserve
/// held — and a face's springs carry it in a straight line from where it is
/// to its new seat.
///
/// ⚠️ ON THE 3×3 GRID (#2994) A WAY'S SECTOR IS ITS CELL. Two cells that
/// share a side (E and NE, N and NW…) lie in one column or one row: the
/// straight move between them stays in the two cells it owns — the arc
/// the issue asks for, on a grid. Any other change (E to N, E to W) has no
/// path round the heard face that keeps out of a third cell or the heard
/// face itself; so does a face joining the crown across a neighbour's cell.
/// Those FADE: out where they stood, in at the new seat, never drawn in
/// between (`MapCrownSeatFades`). Under Reduce Motion every seat change
/// fades (the faces' springs would jump).
///
/// Pure: the scene asks at each layout (`MapFacesScene+CrownMoves`).
enum MapCrownSeatMove {
    enum Motion: Equatable {
        /// Its springs carry it: the path stays in the cells it owns.
        case glide
        /// Out where it stands, in at its seat.
        case fade
    }

    /// How far past its seat a glide's spring may carry it, as a share of
    /// the way: the faces' spring (damping 0.8) overshoots by 1.5 %,
    /// `e^(−ζπ/√(1−ζ²))`, from rest.
    static let overshoot = 0.02
    /// How deep, in points, a moving face may graze a cell it does not own
    /// (rounding).
    static let tolerance = 0.5

    /// How a face of `side` points moves from `from` to `to` (centres on
    /// the screen) round `grid`, owning the cells of `own` (its old way's
    /// axis and its new one's, as `MapSatellites.ways`' vectors).
    static func motion(
        from: CGPoint, to: CGPoint, side: Double, grid: PlacementSatellites.Grid, own: [CGVector],
        reducesMotion: Bool
    ) -> Motion {
        guard hypot(Double(to.x - from.x), Double(to.y - from.y)) > tolerance else { return .glide }
        if reducesMotion { return .fade }
        let others = forbidden(grid, own: own)
        return path(from: from, to: to).contains { enters($0, side: side, others) } ? .fade : .glide
    }

    /// What a face owning `own` may not enter: every other way's cell, and
    /// the middle key, the heard face's.
    static func forbidden(_ grid: PlacementSatellites.Grid, own: [CGVector]) -> [CGRect] {
        MapSatellites.ways.map { $0.vector }.filter { !own.contains($0) }.map { grid.frame($0) } + [grid.core]
    }

    /// The straight path from `from` to `to` and `overshoot` past it, a
    /// point about every 2 pt.
    static func path(from: CGPoint, to: CGPoint) -> [CGPoint] {
        let dx = Double(to.x - from.x), dy = Double(to.y - from.y)
        let steps = max(8, Int((hypot(dx, dy) * (1 + overshoot) / 2).rounded(.up)))
        return (0...steps).map { step in
            let share = (1 + overshoot) * Double(step) / Double(steps)
            return CGPoint(x: Double(from.x) + dx * share, y: Double(from.y) + dy * share)
        }
    }

    /// Whether a square of `side` round `centre` enters one of `rects` by
    /// more than `tolerance`.
    static func enters(_ centre: CGPoint, side: Double, _ rects: [CGRect]) -> Bool {
        let half = CGFloat(side / 2 - tolerance)
        let square = CGRect(x: centre.x - half, y: centre.y - half, width: 2 * half, height: 2 * half)
        return rects.contains { $0.intersects(square) }
    }
}

/// The faces fading from one seat to another (#2992, `MapCrownSeatMove`):
/// each drawn where it stood, fading out over `fadeOut`, then at its new
/// place — its springs' target — fading in over `fadeIn`; never anywhere
/// in between, whatever its springs do under the visual layers. Pure.
struct MapCrownSeatFades: Equatable {
    /// One face's fade: where it stood (its offset from its anchor), and
    /// when it began.
    struct Fade: Equatable {
        let from: CGVector
        let start: Double
    }

    /// The fade out, in seconds.
    static let fadeOut = 0.12
    /// The fade in, in seconds.
    static let fadeIn = 0.18

    private(set) var fades: [String: Fade] = [:]

    var isEmpty: Bool { fades.isEmpty }

    /// `id` fades from `from` (its offset now) at `time`.
    mutating func begin(_ id: String, from: CGVector, at time: Double) {
        fades[id] = Fade(from: from, start: time)
    }

    mutating func end(_ id: String) {
        fades[id] = nil
    }

    mutating func removeAll() {
        fades.removeAll()
    }

    /// Where `fade`'s face is drawn at `time` (an offset from its anchor)
    /// and how opaque: at `from` fading out, then at `target` fading in.
    static func look(of fade: Fade, target: CGVector, at time: Double) -> (offset: CGVector, alpha: Double) {
        let elapsed = time - fade.start
        guard elapsed >= fadeOut else { return (fade.from, max(0, 1 - max(0, elapsed) / fadeOut)) }
        return (target, min(1, (elapsed - fadeOut) / fadeIn))
    }

    /// Whether `fade` has faded in by `time`.
    static func isFadedIn(_ fade: Fade, at time: Double) -> Bool {
        time - fade.start >= fadeOut + fadeIn
    }
}
