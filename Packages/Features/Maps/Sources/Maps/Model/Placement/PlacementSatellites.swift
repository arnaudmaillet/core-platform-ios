import CoreGraphics
import Foundation

/// The heard face's satellites as the placement reads them (#2982, the owner
/// 2026-12-16: a magnifier round the heard face): the faces a step reaches
/// from it, its eight nearest, each on the crown axis that best fits its
/// bearing (`MapSatellites`), frozen when the face became heard and held
/// till the next focus.
///
/// While they are the heard face's, every pass and the held layout's relens
/// lay them through the lens (`PlacementLens`), in priority:
///
/// 1. **The heard face**, pinned where it stood (`PlacementPin`), pushes
///    everything.
/// 2. **Its satellites** sit in a crown round it (`seat`), each on its way's
///    axis just outside its outline, at `PlacementConfig.satelliteDiameter`,
///    whatever their true distance, and push the others.
/// 3. **Every other face** is pushed aside, out past the crown by
///    `PlacementConfig.crownClearance`; out of room, it drops to a dot —
///    never gone.
///
/// ⚠️ ONE SECTOR PER WAY (the owner after r21: « a target must never be
/// reachable if another target lies on its path »). Each way owns the 45°
/// sector centred on its axis; a satellite is drawn on its axis, wholly
/// inside its sector (`sectorDistance`), as near the heard face as the crown
/// allows — never turned into a neighbour's. One that finds no seat there
/// (the free map's edge, the chrome, the heard pill, the room) is no
/// satellite: its way takes its next candidate that can be seated, else
/// stays empty (`Way.candidates`). And one whose path from the heard face's
/// centre another satellite's outline lies on is none either (`Outcome
/// .blocked`): only the nearer stays a target.
///
/// The ids and their ways only: never worked out again from the layout they
/// change (they grow, push, and would change who is one).
struct PlacementSatellites: Sendable, Equatable {
    /// One way of the crown: its axis and the faces that may sit on it, the
    /// frozen satellite first, then its reserves, nearest first.
    struct Way: Sendable, Equatable {
        /// The unit axis, on the screen (y down).
        let axis: CGVector
        let candidates: [String]
    }

    /// What the lens made of the crown (#2982, r22): who sits where, and
    /// who could not. The targets and the debug overlay read it, so they
    /// agree with what is drawn.
    struct Outcome: Sendable, Equatable {
        /// A face left out of the crown on `axis`; `by`, the nearer
        /// satellite on its path when it was blocked, what refused its seat
        /// then its farthest slide when it found none (`edge`, `pill`,
        /// `chrome`, `heard`, a face's id, `dot:` a flower's).
        struct Miss: Sendable, Equatable {
            let id: String
            let axis: CGVector
            var by: String?
        }

        /// The heard face they are round.
        var heard: String?
        /// The satellites drawn, each with the axis it sits on.
        var seated: [String: CGVector] = [:]
        /// Candidates that found no seat in their way's sector, in the
        /// order they were tried.
        var unseated: [Miss] = []
        /// Satellites seated, then dropped: another lay on their path.
        var blocked: [Miss] = []
    }

    /// The heard face they are round.
    let heard: String
    /// Its ways that have a candidate, in the crown's order.
    let ways: [Way]
    /// Whether every other face keeps out of their crown (#2982,
    /// `PlacementConfig.crownClearance`): only while the map is snapped —
    /// free, there is no step to read the crown for.
    var keepsOut = true
    /// The heard pill's size (#2948), standing over the heard face
    /// (`pillFrame`): no satellite is seated on it, while snapped. Nil: none.
    var pill: CGSize?
}

extension PlacementSatellites {
    /// The sine and cosine of 22.5°, half a way's sector (literals: no
    /// transcendental function).
    private static let halfSectorSin = 0.38268343236508984
    private static let halfSectorCos = 0.9238795325112867

    /// A satellite's seat in the crown round the heard face drawn at
    /// `centre` (#2982, the owner 2026-12-16 after r17: a satellite ~270 pt
    /// off, ordinary faces nearer, did not read as reachable): on `axis`'s
    /// ray — its way, the centre of its 45° sector — at the least distance
    /// where its `own` outline keeps `gap` from the heard face's `heard` one
    /// (a 4:5 media, a text tile or a circle, as drawn) and stands wholly
    /// inside its sector (`sectorDistance`, r22), whatever its true
    /// distance. Its true point shows with a tether
    /// (`PlacementLayout.tethers`).
    ///
    /// Pure: a square root, a bisection and a few products.
    static func seat(
        round centre: CGPoint, axis: CGVector, own: PlacementSpread.Outline, heard: PlacementSpread.Outline,
        gap: Double
    ) -> CGPoint {
        let axisLength = (Double(axis.dx) * Double(axis.dx) + Double(axis.dy) * Double(axis.dy)).squareRoot()
        guard axisLength > 1e-9 else { return centre }
        let way = (x: Double(axis.dx) / axisLength, y: Double(axis.dy) / axisLength)
        let reach = max(
            nearest(along: way, own: own, heard: heard, gap: gap), sectorDistance(along: way, own: own)
        )
        return CGPoint(x: Double(centre.x) + way.x * reach, y: Double(centre.y) + way.y * reach)
    }

    /// The least distance along the unit `way` from the heard face's centre
    /// at which `own` stands wholly inside the way's 45° sector (r22: never
    /// spilling into a neighbour's): each of its four corner discs keeps
    /// its corner's radius inside both of the sector's edges. Farther out,
    /// it stays inside. Exact for a rounded rectangle; closed form.
    static func sectorDistance(along way: (x: Double, y: Double), own: PlacementSpread.Outline) -> Double {
        let corner = min(own.corner, own.halfWidth, own.halfHeight)
        let insideX = own.halfWidth - corner, insideY = own.halfHeight - corner
        // The edges' inward normals: the axis turned 67.5° either way.
        let normals = [
            (x: way.x * halfSectorSin + way.y * halfSectorCos, y: -way.x * halfSectorCos + way.y * halfSectorSin),
            (x: way.x * halfSectorSin - way.y * halfSectorCos, y: way.x * halfSectorCos + way.y * halfSectorSin),
        ]
        var least = 0.0
        for normal in normals {
            for signX in [-1.0, 1.0] {
                for signY in [-1.0, 1.0] {
                    let along = normal.x * signX * insideX + normal.y * signY * insideY
                    least = max(least, (corner - along) / halfSectorSin)
                }
            }
        }
        return least
    }

    /// The least distance along the unit `way` at which `own` keeps `gap`
    /// from `heard` at the origin (a bisection).
    private static func nearest(
        along way: (x: Double, y: Double), own: PlacementSpread.Outline, heard: PlacementSpread.Outline, gap: Double
    ) -> Double {
        func clears(_ distance: Double) -> Bool {
            let spot = CGVector(dx: way.x * distance, dy: way.y * distance)
            return PlacementSpread.gap(own, at: spot, heard, at: .zero) >= gap
        }
        guard !clears(0) else { return 0 }
        func extent(_ outline: PlacementSpread.Outline) -> Double {
            (outline.halfWidth * outline.halfWidth + outline.halfHeight * outline.halfHeight).squareRoot()
        }
        var low = 0.0, high = extent(own) + extent(heard) + max(gap, 0) + 1
        for _ in 0..<30 {
            let middle = (low + high) / 2
            if clears(middle) { high = middle } else { low = middle }
        }
        return high
    }

    /// The gap between the heard pill and its heard face (`pillFrame`).
    static let pillGap: CGFloat = 8

    /// Where the heard pill of `size` stands round the heard face drawn in
    /// `face` (#2948): centred OVER it, `pillGap` above (#2982, r23, the owner:
    /// « pastille au-dessus » — under it, it took the S and SW satellites'
    /// seats) — under it only where it would pass the free map's top (a
    /// heard face landed high in the comfort zone) — and inside the free
    /// map's sides. The pill is never wider than its heard face (the view
    /// controller truncates its words, `dressHeardPill`): it stands in the
    /// N way's column, so the NW and NE satellites keep a seat — for a
    /// 134 × 168 heard media, slid out along their axis by ≈ 13 pt (a
    /// media satellite) to ≈ 20 pt (a round one) past their clean seat; the
    /// N satellite slides out past the pill. The pill's own rule
    /// (`MapsViewController.pillFrame` reads it). Pure.
    static func pillFrame(over face: CGRect, size: CGSize, free: CGRect) -> CGRect {
        var y = face.minY - pillGap - size.height
        if y < free.minY { y = face.maxY + pillGap }
        let x = min(max(face.midX - size.width / 2, free.minX), free.maxX - size.width)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// The least distance from `outline` at `centre` to the segment from
    /// `start` to `end` (negative: it crosses it). The distance to a convex
    /// outline is convex along a segment: a ternary search.
    static func distance(
        of outline: PlacementSpread.Outline, at centre: CGPoint, toSegment start: CGPoint, _ end: CGPoint
    ) -> Double {
        func gap(_ share: Double) -> Double {
            let x = Double(start.x) + (Double(end.x) - Double(start.x)) * share
            let y = Double(start.y) + (Double(end.y) - Double(start.y)) * share
            return PlacementShape.roundedBoxDistance(
                dx: x - Double(centre.x), dy: y - Double(centre.y), halfWidth: outline.halfWidth,
                halfHeight: outline.halfHeight, corner: outline.corner
            )
        }
        var low = 0.0, high = 1.0
        for _ in 0..<40 {
            let one = low + (high - low) / 3, two = high - (high - low) / 3
            if gap(one) <= gap(two) { high = two } else { low = one }
        }
        return min(gap((low + high) / 2), gap(0), gap(1))
    }
}
