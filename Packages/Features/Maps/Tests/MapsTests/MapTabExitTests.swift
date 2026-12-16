import CoreNavigation
import DesignSystem
import Testing
import UIKit
@testable import Maps

/// The map's right edge strip is shared (#2821): its first points decide —
/// within 20° of vertical for 12 pt is the edge zoom (#2668, #2941),
/// leftward within 8 pt the switch to the tab after, never both, and a
/// rightward start is neither (the map's).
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

    /// Under 8 pt and inside the edge zoom's cone, nothing is decided yet.
    @Test func underEightPointsNothingIsDecided() {
        let still = Self.verdicts(at: CGPoint(x: 388, y: 423))
        #expect(still.zoom == .undecided && still.exit == .undecided)
    }

    /// The exit's strip is the edge zoom's right strip: the left edge does
    /// nothing, the map being the first tab.
    @Test func theExitListensInTheRightStripOnly() {
        let strips = MapEdgeZoomStrips(bounds: CGRect(x: 0, y: 0, width: 402, height: 874), band: 120...700)
        #expect(strips.contains(CGPoint(x: 395, y: 400)))
        #expect(!strips.contains(CGPoint(x: 6, y: 400)))
        #expect(!strips.contains(CGPoint(x: 395, y: 60)), "under the top bar's items")
    }

    /// ⚠️ ONE STRIP, THE CONTRACT'S (0018 Q2): the exit and the edge zoom
    /// listen where the resolver reads the edge slot, 28 pt
    /// (`PagedScreenDismissalPolicy.edgeZone`), so a leftward start anywhere
    /// in the strip is `fromTrailingEdge` — never the canvas's interior.
    @Test func theStripIsTheContractsEdgeSlot() {
        let bounds = CGRect(x: 0, y: 0, width: 402, height: 874)
        let strips = MapEdgeZoomStrips(bounds: bounds, band: 120...700)
        #expect(MapEdgeZoomStrips.width == PagedScreenDismissalPolicy.edgeZone)
        for x in stride(from: CGFloat(374), through: 402, by: 1) {
            let origin = CGPoint(x: x, y: 400)
            #expect(strips.contains(origin))
            #expect(SwipeSlot.classify(origin: origin, velocity: CGPoint(x: -300, y: 20), bounds: bounds,
                                       layoutDirection: .leftToRight) == .fromTrailingEdge)
        }
        #expect(!strips.contains(CGPoint(x: 373, y: 400)))
    }
}

/// The map's swipe table (#2842, 0018 § Step 2's tables): its right edge is
/// the tab switch, its interior the canvas's, at its tab's root; pushed, the
/// canvas's blocks only.
@MainActor
struct MapSwipeTableTests {
    private static let bothSides = SwipeContext(
        place: .tabRoot, tabSwitch: .available(neighbours: [.previous, .next])
    )

    /// The ends the shell may take from the edge strips, with a tab on both
    /// sides: what `tabSwitchExits` listed before #2842.
    private static func exits(_ table: SwipeTable) -> Set<PagerEnd> {
        Set([PagerEnd.leading, .trailing].filter { end in
            SwipeResolver.resolve(end.slot(fromEdge: true), content: .none, screen: table, context: bothSides).winner
                == .action(.switchTab(end.tabStep))
        })
    }

    @Test func atItsRootTheMapIsLeftByItsRightEdgeOnly() {
        let root = MapsViewController.swipeTable(isStackRoot: true)
        #expect(Self.exits(root) == [.trailing], "as before #2842")
        #expect(root[.fromTrailingEdge] == .action(SwipeAction(.switchTab(.next), equivalent: .tabBar)))
        let edge = SwipeResolver.resolve(.fromTrailingEdge, content: .scrolls, screen: root, context: Self.bothSides)
        #expect(edge.level == .edgeSlot, "the edge beats the canvas under it")
        #expect(root.violations(at: .tabRoot).isEmpty)
    }

    /// Every interior slot is the canvas's: the shell never takes ← or →
    /// from inside the map, and the left edge folds into that block.
    @Test func theInteriorIsTheCanvas() {
        for isStackRoot in [true, false] {
            let table = MapsViewController.swipeTable(isStackRoot: isStackRoot)
            for slot in [SwipeSlot.leftward, .rightward, .upward, .downward] {
                #expect(table[slot] == .block(reason: "map canvas"))
                let resolution = SwipeResolver.resolve(slot, content: .none, screen: table, context: Self.bothSides)
                #expect(resolution.winner == .block(reason: "map canvas"))
            }
            #expect(table[.fromLeadingEdge] == .passThrough, "F1's on a pushed map")
        }
    }

    @Test func aPushedMapTakesNoPart() {
        let pushed = MapsViewController.swipeTable(isStackRoot: false)
        #expect(Self.exits(pushed).isEmpty, "as before #2842")
        #expect(pushed[.fromTrailingEdge] == .passThrough)
        #expect(pushed.violations(at: .pushed).isEmpty, "F1: no leading-edge entry")
    }

    /// With the switch unavailable (something presented), or no tab after the
    /// map (0018 Q4): nothing answers the edge, and the touch is the canvas's
    /// again.
    @Test func withNoTabBesideTheEdgeIsTheCanvas() {
        let root = MapsViewController.swipeTable(isStackRoot: true)
        for context in [
            SwipeContext(place: .tabRoot, tabSwitch: .unavailable),
            SwipeContext(place: .tabRoot, tabSwitch: .available(neighbours: [.previous]))
        ] {
            let resolution = SwipeResolver.resolve(.fromTrailingEdge, content: .none, screen: root, context: context)
            #expect(resolution.winner == .block(reason: "map canvas"))
        }
    }
}
