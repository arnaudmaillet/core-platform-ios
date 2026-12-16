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
/// The ids and their ways only: never worked out again from the layout they
/// change (they grow, push, and would change who is one).
struct PlacementSatellites: Sendable, Equatable {
    /// The heard face they are round.
    let heard: String
    let ids: Set<String>
    /// Each one's way (#2982, the owner 2026-12-16): the unit axis it sits
    /// on round the heard face, on the screen (y down). Absent: it stays
    /// where it was laid.
    var axes: [String: CGVector] = [:]
    /// Whether every other face keeps out of their crown (#2982,
    /// `PlacementConfig.crownClearance`): only while the map is snapped —
    /// free, there is no step to read the crown for.
    var keepsOut = true
}

extension PlacementSatellites {
    /// A satellite's seat in the crown round the heard face drawn at
    /// `centre` (#2982, the owner 2026-12-16 after r17: a satellite ~270 pt
    /// off, ordinary faces nearer, did not read as reachable): on `axis`'s
    /// ray — its way, the centre of its 45° sector — at the least distance
    /// where its `own` outline keeps `gap` from the heard face's `heard` one
    /// (a 4:5 media, a text tile or a circle, as drawn), whatever its true
    /// distance. Its true point shows with a tether
    /// (`PlacementLayout.tethers`).
    ///
    /// Pure: a square root and a bisection.
    static func seat(
        round centre: CGPoint, axis: CGVector, own: PlacementSpread.Outline, heard: PlacementSpread.Outline,
        gap: Double
    ) -> CGPoint {
        let axisLength = (Double(axis.dx) * Double(axis.dx) + Double(axis.dy) * Double(axis.dy)).squareRoot()
        guard axisLength > 1e-9 else { return centre }
        let way = (x: Double(axis.dx) / axisLength, y: Double(axis.dy) / axisLength)
        let reach = nearest(along: way, own: own, heard: heard, gap: gap)
        return CGPoint(x: Double(centre.x) + way.x * reach, y: Double(centre.y) + way.y * reach)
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
}
