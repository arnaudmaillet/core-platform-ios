#if DEBUG
import CoreGraphics

/// A face's outline (#2648; the owner on the device, 2026-12-01: squares and
/// circles only, squares by default): a media post's face is a rounded
/// square, its side the tier's diameter; a text post's face (its icon, its
/// author, its name) and every dot stay circles. `-map-face-circles` makes
/// every face a circle, as before.
///
/// The corner is the MapKit media marker's ratio (`PinCardView.cornerRadius`
/// over its 56 pt side, the rounded tile's circular match) of the side. Pure.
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
