import CoreGraphics
import Foundation

/// The shape a top face takes by its media (#2785, the owner, 2026-12-07):
/// a vertical media's face is 4:5, a horizontal one's 5:4, anything near
/// square — and a text post — stays square. Light on purpose: the face stays
/// a map marker, not a card (3:2 and 16:9 were ruled out: too wide for a
/// marker, more collisions).
///
/// - **Equal area**: each rank keeps its square's area, not its height, so
///   size still says rank (#2766) — rank 1's 88 pt square becomes about
///   79 × 98 pt or 98 × 79 pt (`halves(radius:)`).
/// - **Only the top three** take it (`MapFacesModel.goal`); every other face,
///   disc and dot keeps its square or circle.
/// - **The outline** is the app's tile at the face's SHORT side, run
///   straight along its long one (`AvatarMarkCut.faceOutline`,
///   `AvatarShape.path(in:cornerSide:)`'s rule, #2610): never a stretched
///   tile. Its corner is that short side's tile's.
///
/// Pure.
enum MapFaceAspect: Sendable, Equatable, Hashable, CaseIterable {
    case square
    case portrait
    case landscape

    /// Below this width over height a media is vertical; above `wideAbove`,
    /// horizontal; between them (edges included), near square.
    static let tallBelow = 0.9
    static let wideAbove = 1.1

    /// The face's width over its height.
    var ratio: Double {
        switch self {
        case .square: 1
        case .portrait: 4.0 / 5.0
        case .landscape: 5.0 / 4.0
        }
    }

    /// The shape of a media `width` × `height`.
    static func of(width: Double, height: Double) -> MapFaceAspect {
        guard width > 0, height > 0 else { return .square }
        let ratio = width / height
        if ratio < tallBelow { return .portrait }
        if ratio > wideAbove { return .landscape }
        return .square
    }

    /// The shape of `image`, the picture a face shows: a text post's
    /// (nil) is square.
    static func of(_ image: CGImage?) -> MapFaceAspect {
        guard let image else { return .square }
        return of(width: Double(image.width), height: Double(image.height))
    }

    /// A face of `ratio` (width over height) whose square would be `radius`
    /// from its centre to each side: half its width and half its height, at
    /// the square's area.
    static func halves(radius: Double, ratio: Double) -> (width: Double, height: Double) {
        PlacementShape.halves(radius: radius, aspect: ratio)
    }

    /// A face of `ratio`'s short half over its square's radius: 1 for the
    /// square, √(5/4)⁻¹ for 4:5 (#2949: the corner is its short side's).
    static func shortShare(of ratio: Double) -> Double {
        ratio == 1 ? 1 : min(ratio, 1 / ratio).squareRoot()
    }

    /// The same for this shape.
    func halves(radius: Double) -> (width: Double, height: Double) {
        Self.halves(radius: radius, ratio: ratio)
    }

    /// The short code the HUD and the logs print: `p`, `l`, nothing square.
    var code: String {
        switch self {
        case .square: ""
        case .portrait: "p"
        case .landscape: "l"
        }
    }

    /// The UV scale a picture of `content` (width over height) is shown at
    /// in a face of `face`: it fills the face, cropped evenly on its long
    /// side — `(1, 1)` when they agree. The MSL `fillScale`'s twin.
    static func fill(face: Double, content: Double) -> SIMD2<Double> {
        guard face > 0, content > 0 else { return SIMD2(1, 1) }
        return face < content ? SIMD2(face / content, 1) : SIMD2(1, content / face)
    }
}
