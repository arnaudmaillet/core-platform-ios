import CoreGraphics
import DesignSystem
import Foundation

/// A face's outline (#2648; the owner on the device, 2026-12-01: squares and
/// circles only, squares by default): a media post's face is a rounded
/// square, its side the tier's diameter; a text post's face (its icon, its
/// author, its name) and every dot stay circles.
///
/// The square is DRAWN as the app's rounded tile (#2673, the owner,
/// 2026-12-02): the super-ellipse `AvatarShape.roundedTile`, |x|^2.6 + |y|^2.6
/// = 1, sides that bulge and no straight run, as the app's avatars wear it. It is PLACED and hit as the rounded square whose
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
    /// text post's, or a marker with no post, a circle. The only mode since
    /// #2676: `-map-face-circles` (circles everywhere) went, not approved.
    static func of(isText: Bool?) -> MapFaceShape {
        isText == false ? .square : .circle
    }

    /// The outline over the tier's radius, as the placement and the shader
    /// read it.
    var outline: PlacementShape {
        switch self {
        case .circle: .circle
        case .square: PlacementShape(corner: 2 * Self.cornerRatio)
        }
    }

    /// The same, a top face at its picture's `aspect` (#2785): only a
    /// rounded square takes one.
    func outline(aspect: MapFaceAspect) -> PlacementShape {
        switch self {
        case .circle: .circle
        case .square: PlacementShape(corner: 2 * Self.cornerRatio, aspect: aspect.ratio)
        }
    }

    /// The tile's exponent: `AvatarShape.roundedTile`'s, 2.6.
    static let tileExponent: Double = {
        guard case .superellipse(let exponent) = AvatarShape.roundedTile else { return 2 }
        return Double(exponent)
    }()

    /// The square's corner over its radius, as the flags carry it: 0.80.
    static var squareCorner: Double { 2 * cornerRatio }

    /// The squarest corner a face takes, and the exponent's step past the
    /// tile's there (#2811: the heard media's corner, a little tighter, the
    /// owner 2026-12-10: "réduire un peu le radius, garder l'effet ellipse").
    static let squarestCorner = 0.5
    static var maxCornerStep: Double { (1 - squarestCorner) / (1 - squareCorner) }

    /// The super-ellipse's exponent for a corner the flags carry: 2 (the
    /// circle) at a corner of 1, the tile's 2.6 at the square's 0.80, and in
    /// between while a square turns into a dot's circle (#2648); past the
    /// tile, a tighter super-ellipse — still no straight corner — down to
    /// `squarestCorner` (3.5).
    static func exponent(corner: Double) -> Double {
        let t = min(max((1 - corner) / (1 - squareCorner), 0), maxCornerStep)
        return 2 + (tileExponent - 2) * t
    }

    /// The signed distance to a face's outline, in its radii, at `(x, y)`
    /// from its centre: the super-ellipse of `exponent(corner:)`, its value
    /// divided by its gradient's length so a rim and the anti-aliasing stay
    /// one width all round. At the circle it is `hypot(x, y) - 1` to the bit.
    /// The MSL `outline`'s twin, line for line. A top face at its media's
    /// shape (#2785) is `halfWidth` × `halfHeight` radii: the tile of its
    /// short side, run straight along its long one (`AvatarMarkCut.faceOutline`).
    static func outlineDistance(
        x: Double, y: Double, corner: Double, halfWidth: Double = 1, halfHeight: Double = 1
    ) -> Double {
        if halfWidth != 1 || halfHeight != 1 {
            let short = max(min(halfWidth, halfHeight), 1e-4)
            let qx = max(abs(x) - (halfWidth - short), 0)
            let qy = max(abs(y) - (halfHeight - short), 0)
            return short * outlineDistance(x: qx / short, y: qy / short, corner: corner)
        }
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

/// What a face draws, in points (#2648): half its square's side (its
/// radius), its corner, and its width over its height (#2785: a top face at
/// its media's shape, at its square's area). A circle's corner is its
/// radius; a rectangle's corner is its short side's tile's.
struct MapFaceOutline: Equatable {
    let radius: Double
    let corner: Double
    var aspect: Double = 1

    static let none = MapFaceOutline(radius: 0, corner: 0)

    /// Half its width and half its height, in points.
    var halves: (width: Double, height: Double) { MapFaceAspect.halves(radius: radius, ratio: aspect) }
}
