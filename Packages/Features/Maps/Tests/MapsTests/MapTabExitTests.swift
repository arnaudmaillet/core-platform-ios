import CoreNavigation
import DesignSystem
import Testing
import UIKit
@testable import Maps

/// The map's right edge strip is shared (#2821): its first 8 pt decide —
/// vertical is the edge zoom (#2668), leftward the switch to the tab after,
/// never both, and a rightward start is neither (the map's).
struct MapTabExitTests {
    private static let origin = CGPoint(x: 392, y: 420)

    private static func verdicts(at point: CGPoint) -> (zoom: MapEdgeZoomStart.Verdict, exit: TabSwitchEdgeStart.Verdict) {
        (MapEdgeZoomStart(origin: origin).verdict(at: point),
         TabSwitchEdgeStart(origin: origin, end: .trailing).verdict(at: point))
    }

    @Test func aVerticalStartIsTheEdgeZoom() {
        let up = Self.verdicts(at: CGPoint(x: 390, y: 405))
        #expect(up.zoom == .begin && up.exit == .fail)
        let down = Self.verdicts(at: CGPoint(x: 393, y: 433))
        #expect(down.zoom == .begin && down.exit == .fail)
    }

    @Test func aLeftwardStartIsTheTabSwitch() {
        let left = Self.verdicts(at: CGPoint(x: 380, y: 424))
        #expect(left.zoom == .fail && left.exit == .exit)
    }

    @Test func aRightwardStartIsNeither() {
        let right = Self.verdicts(at: CGPoint(x: 401, y: 421))
        #expect(right.zoom == .fail && right.exit == .fail)
    }

    @Test func underEightPointsNothingIsDecided() {
        let still = Self.verdicts(at: CGPoint(x: 388, y: 423))
        #expect(still.zoom == .undecided && still.exit == .undecided)
    }

    /// The exit's strip is the edge zoom's right strip: the left edge does
    /// nothing, the map being the first tab.
    @Test func theExitListensInTheRightStripOnly() {
        let strips = MapEdgeZoomStrips(bounds: CGRect(x: 0, y: 0, width: 402, height: 874), band: 120...700,
                                       leftEdgeZooms: false)
        #expect(strips.side(at: CGPoint(x: 395, y: 400)) == .right)
        #expect(strips.side(at: CGPoint(x: 6, y: 400)) == nil)
        #expect(strips.side(at: CGPoint(x: 395, y: 60)) == nil, "under the top bar's items")
    }
}
