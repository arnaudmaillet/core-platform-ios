import Testing
import UIKit
@testable import DesignSystem

/// `SoftBottomEdge` (#2743): a bar's bottom edge over a list is UIKit's soft
/// scroll edge effect, the bar its pocket — the composers of a conversation,
/// a text page and the comments sheet wear the one mechanism.
@MainActor
struct SoftBottomEdgeTests {
    @Test func wearingMakesEveryListSoftAndTheBarThePocket() {
        let edge = SoftBottomEdge()
        let bar = UIView()
        let popular = UIScrollView()
        let recent = UIScrollView()
        edge.wear(pocket: bar, over: [popular, recent], visible: recent)
        #expect(edge.isWorn)
        for list in [popular, recent] {
            #expect(list.bottomEdgeEffect.style == .soft)
            #expect(!list.bottomEdgeEffect.isHidden)
        }
        #expect(edge.pocket === bar)
        #expect(edge.scrollView === recent)
        let pocket = Self.pockets(on: bar)
        #expect(pocket.count == 1)
        #expect(pocket.first?.edge == .bottom)
    }

    /// Worn once: a second call — every appearance asks — adds nothing.
    @Test func itIsWornOnce() {
        let edge = SoftBottomEdge()
        let bar = UIView()
        let list = UIScrollView()
        edge.wear(pocket: bar, over: [list], visible: list)
        edge.wear(pocket: UIView(), over: [UIScrollView()], visible: UIScrollView())
        #expect(edge.pocket === bar)
        #expect(edge.scrollView === list)
        #expect(Self.pockets(on: bar).count == 1)
    }

    @Test func thePocketFollowsTheListOnScreen() {
        let edge = SoftBottomEdge()
        let popular = UIScrollView()
        let recent = UIScrollView()
        edge.follow(recent)
        #expect(edge.scrollView == nil, "followed before it was worn")
        edge.wear(pocket: UIView(), over: [popular, recent], visible: popular)
        edge.follow(recent)
        #expect(edge.scrollView === recent)
    }

    /// A bar standing in for the bar takes the pocket, and gives it back:
    /// only one view holds it at a time.
    @Test func thePocketMovesToAStandInAndBack() {
        let edge = SoftBottomEdge()
        let bar = UIView()
        let standIn = UIView()
        edge.move(to: standIn)
        #expect(Self.pockets(on: standIn).isEmpty, "moved before it was worn")
        let list = UIScrollView()
        edge.wear(pocket: bar, over: [list], visible: list)
        edge.move(to: standIn)
        #expect(edge.pocket === standIn)
        #expect(Self.pockets(on: bar).isEmpty)
        #expect(Self.pockets(on: standIn).count == 1)
        edge.move(to: bar)
        #expect(edge.pocket === bar)
        #expect(Self.pockets(on: standIn).isEmpty)
        #expect(edge.scrollView === list, "the list changed with the pocket")
    }

    /// Hidden where no bar stands; a choice made before wearing is kept.
    @Test func theEdgeHidesAndShows() {
        let edge = SoftBottomEdge()
        let list = UIScrollView()
        edge.setShown(false)
        edge.wear(pocket: UIView(), over: [list], visible: list)
        #expect(list.bottomEdgeEffect.isHidden)
        edge.setShown(true)
        #expect(!list.bottomEdgeEffect.isHidden)
        #expect(list.bottomEdgeEffect.style == .soft)
        edge.setShown(false)
        #expect(list.bottomEdgeEffect.isHidden)
        #expect(!edge.isShown)
    }

    /// The edge's pockets on `view` (UIKit hangs interactions of its own on
    /// a view that holds one).
    private static func pockets(on view: UIView) -> [UIScrollEdgeElementContainerInteraction] {
        view.interactions.compactMap { $0 as? UIScrollEdgeElementContainerInteraction }
    }
}
