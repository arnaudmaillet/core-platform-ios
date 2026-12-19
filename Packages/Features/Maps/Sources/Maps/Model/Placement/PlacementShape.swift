import Foundation

/// A marker's outline (#2648): a circle, or a rounded square whose side is
/// its tier's diameter — a media face on the packed faces.
///
/// A circle is the rounded square whose corner is half its side, so one
/// distance serves both (`roundedBoxDistance`). A dot is always a circle.
struct PlacementShape: Sendable, Equatable, Hashable {
    /// The corner's radius over the tier's radius: 1 the circle. On a
    /// rectangle (#2785), over its short side's half.
    let corner: Double
    /// Its width over its height at a TOP tier (#2785: one of the top three
    /// at its media's shape, at its square's area); every other tier is
    /// square. 1: square everywhere.
    var aspect: Double = 1
    /// A heard text post's tile (#2952, `MapTextTile`): its own shape and
    /// size at the FIRST top tier — the face the map focuses — and this
    /// shape (its bubble's circle) everywhere else. Nil: none.
    var tile: Tile?
    /// It wears a round badge (#3046, `MapFaceMark`) that hangs below it, at
    /// every face tier but the first top one, where it grows into the heard
    /// look and the badge goes.
    var isBadged = false
    /// At the first top tier, the heard face's speaker seats in its cut
    /// (#3046), hanging below it the same way.
    var seats = false

    /// A tile at the first top tier: its width over its height, the side of
    /// the square of its area (its own size, not the tier's), its corner.
    struct Tile: Sendable, Equatable, Hashable {
        let aspect: Double
        let side: Double
        let corner: Double
    }

    static let circle = PlacementShape(corner: 1)

    /// Its outline at `tier` (#2952): its tile at the first top tier, its
    /// own shape at every other.
    func at(_ tier: PlacementTier) -> PlacementShape {
        guard let tile else { return self }
        guard tier == .topFirst else {
            return PlacementShape(corner: corner, aspect: aspect, isBadged: isBadged, seats: seats)
        }
        return PlacementShape(corner: tile.corner, aspect: tile.aspect, isBadged: isBadged, seats: seats)
    }

    /// The round badge's diameter that hangs below it at `tier`, drawn
    /// `faceDiameter` points wide (its square's side, at scale 1), in points
    /// (#3046): the badge's at a face tier, the speaker's seat's at the first
    /// top one — `MapFaceMark.cutDiameter` at rest. 0: none.
    func markDiameter(at tier: PlacementTier, faceDiameter: Double) -> Double {
        guard tier.isFace else { return 0 }
        let heard = tier == .topFirst
        return MapFaceMark.cutDiameter(
            faceDiameter: faceDiameter, badged: isBadged, seats: seats, growth: heard ? 1 : 0, open: 1
        )
    }

    /// Its own size at `tier`, as a diameter: its tile's at the first top
    /// tier; nil, the tier's.
    func side(at tier: PlacementTier) -> Double? {
        tier == .topFirst ? tile?.side : nil
    }

    /// Whether it is the circle: the placement then keeps its exact circle
    /// arithmetic, so a layout without shapes is the same to the bit.
    var isCircle: Bool { corner == 1 && aspect == 1 }

    /// The signed distance, in points, from a point at (`dx`, `dy`) from a
    /// rounded square's centre to its outline: negative inside. The square
    /// is `half` from its centre to each side, its corners `corner` round (at
    /// most `half`). Exact inside and out, so the Minkowski sum of two rounded
    /// squares — halves and corners added — answers whether two of them
    /// overlap. Arithmetic and one square root: the same on every device.
    static func roundedBoxDistance(dx: Double, dy: Double, half: Double, corner: Double) -> Double {
        roundedBoxDistance(dx: dx, dy: dy, halfWidth: half, halfHeight: half, corner: corner)
    }

    /// Half the width and half the height of a rectangle of `aspect` (width
    /// over height) at the area of the square `radius` from its centre to
    /// each side (#2785: size says rank, whatever the shape).
    static func halves(radius: Double, aspect: Double) -> (width: Double, height: Double) {
        guard aspect != 1 else { return (radius, radius) }
        let root = max(aspect, 1e-4).squareRoot()
        return (radius * root, radius / root)
    }

    /// The same for a rounded rectangle (#2785), `halfWidth` × `halfHeight`
    /// from its centre: the Minkowski sum of two adds their halves, axis by
    /// axis, and their corners.
    static func roundedBoxDistance(
        dx: Double, dy: Double, halfWidth: Double, halfHeight: Double, corner: Double
    ) -> Double {
        let qx = abs(dx) - (halfWidth - corner)
        let qy = abs(dy) - (halfHeight - corner)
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
        exitDistance(px: px, py: py, ux: ux, uy: uy, halfWidth: half, halfHeight: half, corner: corner)
    }

    /// The same out of a rounded rectangle (#2785).
    static func exitDistance(
        px: Double, py: Double, ux: Double, uy: Double, halfWidth: Double, halfHeight: Double, corner: Double
    ) -> Double? {
        let innerX = halfWidth - corner
        let innerY = halfHeight - corner
        var exit: Double?
        func take(_ value: Double?) {
            guard let value, value >= 0 else { return }
            exit = max(exit ?? value, value)
        }
        take(slabExit(px: px, py: py, ux: ux, uy: uy, halfX: halfWidth, halfY: innerY))
        take(slabExit(px: px, py: py, ux: ux, uy: uy, halfX: innerX, halfY: halfHeight))
        for (cx, cy) in [(innerX, innerY), (-innerX, innerY), (innerX, -innerY), (-innerX, -innerY)] {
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
