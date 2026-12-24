import CoreGraphics
import Foundation

/// The geometry of a place's faces round its dot (#2863, #3161): the dot on
/// the place's true point, the faces on their ring (`PlacementRings`), each
/// joined to it by a short branch the faces' layer draws
/// (`MapFlowerShadows`). Pure.
enum PlacementFlower {
    /// The dot's diameter, in points (the owner 2026-12-12: 12 pt).
    static let dotDiameter = 12.0
    /// The least gap between two faces of one ring, in points, once one of
    /// them is pushed (`PlacementLens`).
    static let petalGap = 6.0
    /// The gap a face of a ring keeps from its dot's edge, in points: what
    /// reads as open. A square face keeps 10.4, a round one 13.
    static let dotClearance = 10.0

    // MARK: - The outline

    /// A face's outline: a rounded rectangle (a circle is one whose corner
    /// is its half side), axis-aligned on the screen.
    struct Outline: Sendable, Equatable {
        let halfWidth: Double
        let halfHeight: Double
        let corner: Double

        /// A circle of `radius`.
        static func circle(_ radius: Double) -> Outline {
            Outline(halfWidth: radius, halfHeight: radius, corner: radius)
        }

        /// How far a disc of `radius` at `offset` from the outline's centre
        /// stands clear of it: negative, an overlap.
        func clearance(of offset: CGVector, radius: Double) -> Double {
            PlacementShape.roundedBoxDistance(
                dx: offset.dx, dy: offset.dy, halfWidth: halfWidth, halfHeight: halfHeight, corner: corner
            ) - radius
        }
    }

    /// The gap between `one` at `at` and `other` at `there`, in points:
    /// negative, an overlap. Exact: the distance to the two outlines'
    /// Minkowski sum, halves and corners added.
    static func gap(_ one: Outline, at: CGVector, _ other: Outline, at there: CGVector) -> Double {
        PlacementShape.roundedBoxDistance(
            dx: there.dx - at.dx, dy: there.dy - at.dy, halfWidth: one.halfWidth + other.halfWidth,
            halfHeight: one.halfHeight + other.halfHeight, corner: one.corner + other.corner
        )
    }

    /// The gap between `outline` at `offset` from the dot and the dot's edge.
    static func dotGap(_ outline: Outline, at offset: CGVector, dot: Double = dotDiameter / 2) -> Double {
        outline.clearance(of: CGVector(dx: -offset.dx, dy: -offset.dy), radius: dot)
    }

    /// The point `radius` from the dot at `degrees`, clockwise from straight
    /// up (the screen's y going down).
    static func spot(degrees: Double, radius: Double) -> CGVector {
        let angle = degrees * Double.pi / 180
        return CGVector(dx: radius * sin(angle), dy: -radius * cos(angle))
    }

    // MARK: - Back to the map

    /// The camera's local projection at an anchor, inverted: screen offsets
    /// from the anchor's point back to map offsets — so a spot's land can be
    /// read. Nil when the projection is flat there (or not visible).
    struct LocalInverse: Sendable {
        let a: Double, b: Double, c: Double, d: Double

        /// From the screen points one map step east and south of the anchor
        /// project to.
        init?(at anchor: CGPoint, east: CGPoint, south: CGPoint, step: Double) {
            // The Jacobian, screen per map point, column by column.
            let jxx = (east.x - anchor.x) / step, jyx = (east.y - anchor.y) / step
            let jxy = (south.x - anchor.x) / step, jyy = (south.y - anchor.y) / step
            let determinant = jxx * jyy - jxy * jyx
            guard determinant.isFinite, abs(determinant) > 1e-12 else { return nil }
            a = jyy / determinant
            b = -jxy / determinant
            c = -jyx / determinant
            d = jxx / determinant
        }

        /// The map offset a screen offset stands for.
        func mapOffset(dx: Double, dy: Double) -> (dx: Double, dy: Double) {
            (a * dx + b * dy, c * dx + d * dy)
        }
    }

    /// The map step the local projection is measured over: about 150 m, well
    /// inside any face at a region's zoom.
    static let inverseStep = 1_024.0
}
