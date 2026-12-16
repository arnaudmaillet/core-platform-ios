import CoreGraphics
import Foundation

/// The heard face's satellites as the placement reads them (#2982, the owner
/// 2026-12-16: a magnifier round the heard face): the faces a step reaches
/// from it, at most one per direction over eight (`MapSatellites`), frozen
/// when the face became heard and held till the next focus.
///
/// While they are the heard face's, every pass and the held layout's relens
/// lay them through the lens (`PlacementLens`), in priority:
///
/// 1. **The heard face**, pinned where it stood (`PlacementPin`), pushes
///    everything.
/// 2. **Its satellites** sit on their way's axis (`seat`) at
///    `PlacementConfig.satelliteDiameter`, as far as they can, and push the
///    others.
/// 3. **Every other face** is pushed aside; out of room, it drops to a dot —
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
}

extension PlacementSatellites {
    /// Where a satellite laid at `laid` sits round the heard face drawn at
    /// `centre` (#2982, the owner 2026-12-16: what you see matches what the
    /// swipe does):
    ///
    /// - **Angle only:** it turns round `centre` onto `axis`'s ray, keeping
    ///   its distance;
    /// - **capped:** by `cap` at most (the chord it travels) — a far one
    ///   moves toward its axis without reaching it;
    /// - **never too near:** its `own` outline keeps `gap` from the heard
    ///   face's `heard` one along the ray it ends on, so two satellites on
    ///   neighbouring axes never stand over the heard face.
    ///
    /// Pure: square roots and bisections only.
    static func seat(
        laid: CGPoint, round centre: CGPoint, axis: CGVector, cap: Double, own: PlacementSpread.Outline,
        heard: PlacementSpread.Outline, gap: Double
    ) -> CGPoint {
        let axisLength = (Double(axis.dx) * Double(axis.dx) + Double(axis.dy) * Double(axis.dy)).squareRoot()
        guard axisLength > 1e-9 else { return laid }
        let unitX = Double(axis.dx) / axisLength, unitY = Double(axis.dy) / axisLength
        let dx = Double(laid.x - centre.x), dy = Double(laid.y - centre.y)
        let distance = (dx * dx + dy * dy).squareRoot()
        var way = (x: unitX, y: unitY)
        if distance > 1e-9 {
            let fromX = dx / distance, fromY = dy / distance
            let apartX = fromX - unitX, apartY = fromY - unitY
            let chord = distance * (apartX * apartX + apartY * apartY).squareRoot()
            if chord > cap {
                // The turn whose chord is `cap`: sin(φ/2) = cap / 2d.
                let half = min(max(cap, 0) / (2 * distance), 1)
                let halfCos = (1 - half * half).squareRoot()
                let sine = 2 * half * halfCos, cosine = 1 - 2 * half * half
                // Toward the axis: the cross product's sign.
                let sign: Double = fromX * unitY - fromY * unitX >= 0 ? 1 : -1
                way = (fromX * cosine - fromY * sine * sign, fromX * sine * sign + fromY * cosine)
            }
        }
        let reach = max(distance, nearest(along: way, own: own, heard: heard, gap: gap))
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
