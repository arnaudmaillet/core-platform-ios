import CoreGraphics
import Testing
@testable import Maps

/// Where the speaker sits on the heard face (#2929): inside it, on its
/// bottom-trailing corner, clear of its edge — a round face's arc too.
@MainActor
struct MapSoundToggleTests {
    /// The disc stays inside the face's outline, `margin` from its edge.
    private static func insideRoundedRect(_ centre: CGPoint, frame: CGRect, corner: CGFloat) -> Bool {
        let radius = MapSoundToggle.disc / 2 + MapSoundToggle.margin - 0.001
        let straight = min(centre.x - frame.minX, frame.maxX - centre.x, centre.y - frame.minY, frame.maxY - centre.y)
        // In a corner's square, the edge is its arc: the distance from the
        // arc's centre counts too.
        let cx = min(max(centre.x, frame.minX + corner), frame.maxX - corner)
        let cy = min(max(centre.y, frame.minY + corner), frame.maxY - corner)
        let dx = centre.x - cx, dy = centre.y - cy
        guard dx != 0, dy != 0 else { return straight >= radius }
        return min(corner - (dx * dx + dy * dy).squareRoot(), straight) >= radius
    }

    @Test func aRoundFaceWearsItInItsArc() {
        let frame = CGRect(x: 100, y: 200, width: 120, height: 120)
        let centre = MapSoundToggle.centre(in: frame, corner: 60)
        #expect(centre.x > frame.midX && centre.y > frame.midY, "bottom-trailing")
        #expect(abs((centre.x - frame.midX) - (centre.y - frame.midY)) < 0.001, "on the diagonal")
        #expect(Self.insideRoundedRect(centre, frame: frame, corner: 60))
    }

    @Test func aSquareFaceWearsItInItsCorner() {
        let frame = CGRect(x: 0, y: 0, width: 134, height: 168)
        let centre = MapSoundToggle.centre(in: frame, corner: 12)
        #expect(centre == CGPoint(x: 134 - 6 - 14, y: 168 - 6 - 14))
        #expect(Self.insideRoundedRect(centre, frame: frame, corner: 12))
    }

    @Test func aRoundedMediaFaceKeepsItClearOfItsEdge() {
        let frame = CGRect(x: 10, y: 10, width: 134, height: 168)
        let centre = MapSoundToggle.centre(in: frame, corner: 30)
        #expect(Self.insideRoundedRect(centre, frame: frame, corner: 30))
    }
}
