import CoreGraphics
import Foundation

// The swipe's corridor (#2982, the owner 2026-12-16: "the first face the
// finger points at"): from the focused face's drawn centre, the step's way
// casts a band `MapSnappedNavTuning.corridorHalfWidth` on each side, and a
// face lies on the way when the band meets its drawn frame. The aim ranks the
// faces it meets by where it first meets them (`MapSnappedAim`): a face
// behind another is never the first, it is two steps away. Pure geometry.

enum MapSnappedCorridor {
    /// Where, along `way` from `origin`, a band `halfWidth` on each side
    /// first meets `frame`, in points from `origin` (0 when it starts on
    /// it); nil when it never does ahead. `way` need not be a unit vector;
    /// nil when it is none.
    ///
    /// The frame is a rounded rectangle: its core rectangle inflated by its
    /// corner. The band meets it where the way comes within `corner +
    /// halfWidth` of the core — the core inflated by that much, which is
    /// the union of two crossed rectangles and four discs at the core's
    /// corners; the first of their entries is the band's.
    static func entry(
        of frame: MapSnappedPick.Frame, from origin: CGPoint, way: CGVector, halfWidth: CGFloat
    ) -> Double? {
        let length = Double(hypot(way.dx, way.dy))
        guard length > 0 else { return nil }
        let ux = Double(way.dx) / length, uy = Double(way.dy) / length
        let halfX = Double(max(frame.halves.width, 0)), halfY = Double(max(frame.halves.height, 0))
        let corner = min(Double(max(frame.corner, 0)), halfX, halfY)
        let coreX = halfX - corner, coreY = halfY - corner
        let reach = corner + Double(max(halfWidth, 0))
        let ox = Double(origin.x - frame.centre.x), oy = Double(origin.y - frame.centre.y)
        var first: Double?
        func keep(_ entry: Double?) {
            guard let entry else { return }
            if first.map({ entry < $0 }) ?? true { first = entry }
        }
        keep(box(from: (ox, oy), way: (ux, uy), halves: (coreX + reach, coreY)))
        keep(box(from: (ox, oy), way: (ux, uy), halves: (coreX, coreY + reach)))
        for (cx, cy) in [(coreX, coreY), (-coreX, coreY), (coreX, -coreY), (-coreX, -coreY)] {
            keep(disc(from: (ox - cx, oy - cy), way: (ux, uy), radius: reach))
        }
        return first
    }

    /// The ray from `start` along the unit `way` (ahead only) into the box
    /// of `halves` round the origin: its first point inside, nil if none.
    private static func box(
        from start: (Double, Double), way: (Double, Double), halves: (Double, Double)
    ) -> Double? {
        var low = 0.0, high = Double.infinity
        for (origin, step, half) in [(start.0, way.0, halves.0), (start.1, way.1, halves.1)] {
            guard abs(step) > 1e-12 else {
                if abs(origin) > half { return nil }
                continue
            }
            let near = (-half - origin) / step, far = (half - origin) / step
            low = max(low, min(near, far))
            high = min(high, max(near, far))
            if low > high { return nil }
        }
        return low
    }

    /// The ray from `start` along the unit `way` (ahead only) into the disc
    /// of `radius` round the origin: its first point inside, nil if none.
    private static func disc(from start: (Double, Double), way: (Double, Double), radius: Double) -> Double? {
        let outside = start.0 * start.0 + start.1 * start.1 - radius * radius
        guard outside > 0 else { return 0 }
        let along = start.0 * way.0 + start.1 * way.1
        guard along < 0 else { return nil }
        let discriminant = along * along - outside
        guard discriminant >= 0 else { return nil }
        return -along - discriminant.squareRoot()
    }
}
