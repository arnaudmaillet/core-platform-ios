import Testing
import UIKit
@testable import DesignSystem

/// The face's cut for its badge (#2719; the owner 2026-12-05): the round face
/// less a disc round the badge, tips rounded, opening from nothing so the
/// morph has no jump.
struct FaceBadgeCutTests {
    private static let diameter: CGFloat = 56
    private static let center = CGPoint(x: 28 + 28 * cos(CGFloat.pi / 4), y: 28 + 28 * cos(CGFloat.pi / 4))

    private static func cut(_ progress: CGFloat) -> CGPath {
        FaceBadgeCut.path(diameter: diameter, center: center, cutRadius: 13.5, tipRadius: 3, progress: progress)
    }

    private static func elements(_ path: CGPath) -> Int {
        var count = 0
        path.applyWithBlock { _ in count += 1 }
        return count
    }

    /// Every progress draws the same number of points: Core Animation morphs
    /// a closed cut into an open one point by point.
    @Test func everyProgressHasTheSamePoints() {
        let counts = [0, 0.25, 0.5, 1].map { Self.elements(Self.cut($0)) }
        #expect(Set(counts).count == 1, "\(counts)")
    }

    /// Closed, it is the whole face; open, the check's place is cut out and
    /// the rest of the face stays.
    @Test func openTheCheckIsCutOutAndTheFaceStays() {
        let closed = Self.cut(0)
        #expect(closed.contains(CGPoint(x: 46, y: 46)), "closed: the face reaches its edge")
        let open = Self.cut(1)
        #expect(!open.contains(Self.center), "the check's place is cut")
        #expect(!open.contains(CGPoint(x: Self.center.x - 10, y: Self.center.y - 2)), "the gap round the check too")
        #expect(open.contains(CGPoint(x: 28, y: 28)), "the face's middle stays")
        #expect(open.contains(CGPoint(x: 6, y: 28)), "its far side stays")
        let box = open.boundingBoxOfPath
        #expect(box.minX < 1 && box.minY < 1, "the face keeps its size")
    }
}
