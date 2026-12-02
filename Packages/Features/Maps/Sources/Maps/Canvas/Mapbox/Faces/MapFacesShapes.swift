#if DEBUG
import CoreGraphics
import DesignSystem
import Foundation

/// A face's outline (#2648; the owner on the device, 2026-12-01: squares and
/// circles only, squares by default): a media post's face is a rounded
/// square, its side the tier's diameter; a text post's face (its icon, its
/// author, its name) and every dot stay circles. `-map-face-circles` makes
/// every face a circle, as before.
///
/// The square is DRAWN as the app's rounded tile (#2673, the owner,
/// 2026-12-02): the super-ellipse `AvatarShape.roundedTile`, |x|^2.6 + |y|^2.6
/// = 1, sides that bulge and no straight run, as MapKit's media markers and
/// For You's faces wear it. It is PLACED and hit as the rounded square whose
/// circular corner meets the tile on the diagonal (`PinCardView.cornerRadius`
/// over its 56 pt side): that box holds the tile, at most 0.3 pt outside it at
/// 56 pt, so the packing and the taps never changed. Pure.
enum MapFaceShape: Sendable, Equatable, Hashable, CaseIterable {
    case circle
    case square

    /// The media marker's corner over its side: 22.4 pt at 56 pt, 0.40.
    static let cornerRatio = Double(PinCardView.cornerRadius / 56)

    /// The shape of a face showing a post: a media post's a square, from
    /// the model (its pin's kind), whether its cover has arrived or not; a
    /// text post's, or a marker with no post, a circle. Without squares
    /// (`-map-face-circles`), always the circle.
    static func of(isText: Bool?, squares: Bool) -> MapFaceShape {
        squares && isText == false ? .square : .circle
    }

    /// The outline over the tier's radius, as the placement and the shader
    /// read it.
    var outline: PlacementShape {
        switch self {
        case .circle: .circle
        case .square: PlacementShape(corner: 2 * Self.cornerRatio)
        }
    }

    /// The tile's exponent: `AvatarShape.roundedTile`'s, 2.6.
    static let tileExponent: Double = {
        guard case .superellipse(let exponent) = AvatarShape.roundedTile else { return 2 }
        return Double(exponent)
    }()

    /// The square's corner over its radius, as the flags carry it: 0.80.
    static var squareCorner: Double { 2 * cornerRatio }

    /// The super-ellipse's exponent for a corner the flags carry: 2 (the
    /// circle) at a corner of 1, the tile's 2.6 at the square's 0.80, and in
    /// between while a square turns into a dot's circle (#2648).
    static func exponent(corner: Double) -> Double {
        let t = min(max((1 - corner) / (1 - squareCorner), 0), 1)
        return 2 + (tileExponent - 2) * t
    }

    /// The signed distance to a face's outline, in its radii, at `(x, y)`
    /// from its centre: the super-ellipse of `exponent(corner:)`, its value
    /// divided by its gradient's length so a rim and the anti-aliasing stay
    /// one width all round. At the circle it is `hypot(x, y) - 1` to the bit.
    /// The MSL `outline`'s twin, line for line.
    static func outlineDistance(x: Double, y: Double, corner: Double) -> Double {
        let n = exponent(corner: corner)
        let ax = abs(x), ay = abs(y)
        if n < 2.0001 { return (ax * ax + ay * ay).squareRoot() - 1 }
        let g = pow(pow(ax, n) + pow(ay, n), 1 / n)
        if g < 1e-4 { return -1 }
        let gx = pow(ax / g, n - 1), gy = pow(ay / g, n - 1)
        return (g - 1) / max((gx * gx + gy * gy).squareRoot(), 1e-4)
    }

    /// The short name the HUD and the logs count by.
    var code: String {
        switch self {
        case .circle: "c"
        case .square: "s"
        }
    }
}

/// What a face draws, in points (#2648): half its side (its radius) and its
/// corner. A circle's corner is its radius.
struct MapFaceOutline: Equatable {
    let radius: Double
    let corner: Double

    static let none = MapFaceOutline(radius: 0, corner: 0)
}
#endif
