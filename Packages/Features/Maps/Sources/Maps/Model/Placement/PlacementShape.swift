import Foundation

/// A marker's outline (#2648): a circle, or a rounded square whose side is
/// its tier's diameter — a media face on the packed faces.
///
/// A circle is the rounded square whose corner is half its side, so one
/// distance serves both (`roundedBoxDistance`). A dot is always a circle.
struct PlacementShape: Sendable, Equatable, Hashable {
    /// The corner's radius over the tier's radius: 1 the circle.
    let corner: Double

    static let circle = PlacementShape(corner: 1)

    /// Whether it is the circle: the placement then keeps its exact circle
    /// arithmetic, so a layout without shapes is the same to the bit.
    var isCircle: Bool { corner == 1 }

    /// The signed distance, in points, from a point at (`dx`, `dy`) from a
    /// rounded square's centre to its outline: negative inside. The square
    /// is `half` from its centre to each side, its corners `corner` round (at
    /// most `half`). Exact inside and out, so the Minkowski sum of two rounded
    /// squares — halves and corners added — answers whether two of them
    /// overlap. Arithmetic and one square root: the same on every device.
    static func roundedBoxDistance(dx: Double, dy: Double, half: Double, corner: Double) -> Double {
        let qx = abs(dx) - (half - corner)
        let qy = abs(dy) - (half - corner)
        let ox = max(qx, 0)
        let oy = max(qy, 0)
        return (ox * ox + oy * oy).squareRoot() + min(max(qx, qy), 0) - corner
    }

    /// How far, along the unit direction (`ux`, `uy`), a point at (`px`,
    /// `py`) inside a rounded square (centred on the origin) must move to
    /// leave it: the ray's exit. The square is two crossed rectangles and
    /// four corner discs; the exit is the farthest of theirs. Nil when the
    /// point is not inside. Pure.
    static func exitDistance(
        px: Double, py: Double, ux: Double, uy: Double, half: Double, corner: Double
    ) -> Double? {
        let inner = half - corner
        var exit: Double?
        func take(_ value: Double?) {
            guard let value, value >= 0 else { return }
            exit = max(exit ?? value, value)
        }
        take(slabExit(px: px, py: py, ux: ux, uy: uy, halfX: half, halfY: inner))
        take(slabExit(px: px, py: py, ux: ux, uy: uy, halfX: inner, halfY: half))
        for (cx, cy) in [(inner, inner), (-inner, inner), (inner, -inner), (-inner, -inner)] {
            take(discExit(px: px - cx, py: py - cy, ux: ux, uy: uy, radius: corner))
        }
        return exit
    }

    /// Where a ray from (`px`, `py`) leaves the rectangle `±halfX × ±halfY`,
    /// if it crosses it at or after its start.
    private static func slabExit(
        px: Double, py: Double, ux: Double, uy: Double, halfX: Double, halfY: Double
    ) -> Double? {
        guard halfX >= 0, halfY >= 0 else { return nil }
        var near = -Double.infinity
        var far = Double.infinity
        for (position, direction, half) in [(px, ux, halfX), (py, uy, halfY)] {
            if direction == 0 {
                guard abs(position) <= half else { return nil }
                continue
            }
            let first = (-half - position) / direction
            let second = (half - position) / direction
            near = max(near, min(first, second))
            far = min(far, max(first, second))
        }
        return far >= max(near, 0) ? far : nil
    }

    /// Where a ray from (`px`, `py`) (relative to the disc's centre) leaves a
    /// disc of `radius`, if it crosses it at or after its start.
    private static func discExit(px: Double, py: Double, ux: Double, uy: Double, radius: Double) -> Double? {
        let along = px * ux + py * uy
        let reach = along * along - (px * px + py * py - radius * radius)
        guard reach >= 0 else { return nil }
        let far = -along + reach.squareRoot()
        return far >= 0 ? far : nil
    }
}
