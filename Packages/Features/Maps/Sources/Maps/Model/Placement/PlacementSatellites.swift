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
/// 2. **Its satellites** sit in a crown round it, a fixed 3×3 grid
///    (`Grid`, #2994): each on its way's cell, `PlacementConfig
///    .satelliteCrownGap` off the heard face's frame (and the pill's), at
///    the crown's one size, `PlacementConfig.satelliteDiameter`, whatever
///    their true distance, and push the others.
/// 3. **Every other face** is pushed aside, out past the grid by
///    `PlacementConfig.crownClearance`; out of room, it drops to a dot —
///    never gone.
///
/// ⚠️ THE SAME EIGHT PLACES FOR EVERY HEARD POST (#2994, the owner
/// 2026-12-17), in place of r22's seat on the axis inside its 45° sector,
/// whose distance changed with the heard face's shape. A seat is never
/// moved: one the free map's edge, the chrome or the globe refuses is no
/// seat — its way takes its next candidate (which meets the same refusal),
/// else stays empty, a visible gap in the grid (`Way.candidates`). And a
/// satellite whose path from the heard face's centre another satellite's
/// outline lies on is none either (`Outcome.blocked`): only the nearer stays
/// a target — the grid's gaps keep it from happening.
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
        /// satellite on its path when it was blocked, what refused its
        /// grid seat when it found none (`edge`, `pill`, `chrome`, `globe`,
        /// `heard`, a satellite's id).
        struct Miss: Sendable, Equatable {
            let id: String
            let axis: CGVector
            var by: String?
        }

        /// The heard face they are round.
        var heard: String?
        /// The satellites drawn, each with the axis it sits on.
        var seated: [String: CGVector] = [:]
        /// Candidates whose way's grid seat was refused, in the order they
        /// were tried.
        var unseated: [Miss] = []
        /// Satellites seated, then dropped: another lay on their path.
        var blocked: [Miss] = []
        /// The grid the satellites were seated on (#2994), on the screen:
        /// the debug overlay draws its cells.
        var grid: Grid?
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
    /// The crown's grid round the heard face (#2994, the owner 2026-12-17:
    /// « les emplacements des satellites sont les mêmes » — the same eight
    /// places for every heard post, so the viewer knows which gesture
    /// reaches which face). A numeric keypad: the heard face, and the pill
    /// over it, are the middle key; each way's seat is the key round it.
    ///
    ///     NW | N  | NE
    ///     W  | ●  | E
    ///     SW | S  | SE
    ///
    /// With `core` the middle key (`grid`), `c` the heard face's centre,
    /// `s` a cell's side and `g` the crown's gap:
    ///
    ///     x: W, NW, SW   core.minX − g − s/2
    ///        N, S        c.x
    ///        E, NE, SE   core.maxX + g + s/2
    ///     y: N, NW, NE   core.minY − g − s/2   (above the pill)
    ///        W, E        c.y
    ///        S, SW, SE   core.maxY + g + s/2
    ///
    /// So N and S are centred above and below the heard face, E and W on
    /// its sides, and each corner's cell clears both of the middle key's
    /// sides by `g`: its centre on the diagonal outward from that corner.
    /// Every satellite keeps the same gap from the heard face — round,
    /// media or a wide text tile — and from its neighbours.
    struct Grid: Sendable, Equatable {
        /// The middle key: the heard face's drawn frame and the pill's.
        let core: CGRect
        /// The heard face's centre: N and S's column, E and W's row.
        let centre: CGPoint
        /// A cell's side: the crown's one size (`PlacementConfig
        /// .satelliteDiameter`), at the heard face's scale.
        let cell: Double
        /// The gap from the middle key and between two cells.
        let gap: Double

        /// The seat of the way on `axis` (one of `MapSatellites.ways`):
        /// its cell's centre.
        func seat(_ axis: CGVector) -> CGPoint {
            let column = Self.side(Double(axis.dx), Double(axis.dy))
            let row = Self.side(Double(axis.dy), Double(axis.dx))
            let out = gap + cell / 2
            let x = switch column {
            case ..<0: Double(core.minX) - out
            case 0: Double(centre.x)
            default: Double(core.maxX) + out
            }
            let y = switch row {
            case ..<0: Double(core.minY) - out
            case 0: Double(centre.y)
            default: Double(core.maxY) + out
            }
            return CGPoint(x: x, y: y)
        }

        /// The cell of the way on `axis`: a square of `cell` round its seat.
        func frame(_ axis: CGVector) -> CGRect {
            let point = self.seat(axis)
            let half = CGFloat(cell / 2)
            return CGRect(x: point.x - half, y: point.y - half, width: 2 * half, height: 2 * half)
        }

        /// The grid's room: the middle key and a cell on each side — what
        /// the comfort zone keeps in the free map (`MapSnappedCamera
        /// .crownRoom`) and every other face keeps out of (`PlacementLens`).
        var room: CGRect {
            let ring = CGFloat(gap + cell)
            return core.insetBy(dx: -ring, dy: -ring)
        }

        /// −1, 0 or 1: which side of the middle key `along` points, `across`
        /// the other component (a way off its column by under 22.5° is in
        /// it).
        private static func side(_ along: Double, _ across: Double) -> Int {
            let length = (along * along + across * across).squareRoot()
            guard length > 1e-9 else { return 0 }
            // Against the sine of 22.5° (a literal: no transcendental function).
            let share = along / length
            return share > 0.38268343236508984 ? 1 : share < -0.38268343236508984 ? -1 : 0
        }
    }

    /// The grid round the heard face drawn in `face` (#2994), the heard
    /// pill in `pill` over or under it (`pillFrame`), cells of side `cell`
    /// `gap` apart. The middle key is the face's frame and the pill's, at
    /// least `cell / 2 + gap / 2` from the face's centre each way: round a
    /// face smaller than a cell, the cells would touch, and a corner's
    /// path would graze E's or N's (`Outcome.blocked`). Pure.
    static func grid(face: CGRect, pill: CGRect?, cell: Double, gap: Double) -> Grid {
        var core = pill.map { face.union($0) } ?? face
        let least = CGFloat(cell / 2 + gap / 2)
        let middle = CGPoint(x: face.midX, y: face.midY)
        let minX = min(core.minX, middle.x - least), maxX = max(core.maxX, middle.x + least)
        let minY = min(core.minY, middle.y - least), maxY = max(core.maxY, middle.y + least)
        core = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        return Grid(core: core, centre: middle, cell: cell, gap: gap)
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
    /// N way's column, and the grid's top row above it (`grid`). The
    /// pill's own rule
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
