import DesignSystem
import Testing
import UIKit
@testable import CoreNavigation

/// The swipe contract's content input (design doc 0018): the screen's claim,
/// then the one hit-test walk the tab pager yields by (`DragContentWalk`),
/// extended to vertical travel. Views off any window: a hit test needs none.
@MainActor
struct SwipeContentProbeTests {
    /// A control that scrubs with its own pan: nothing to measure, so it
    /// declares.
    private final class Scrubber: UIView, HorizontalDragOwning {}

    /// A screen whose list rows take leftward swipes (their native actions).
    private final class RowSwipes: SwipeContentClaiming {
        var rows: CGRect = .zero
        func claimsSwipe(_ slot: SwipeSlot, at point: CGPoint, in space: UIView) -> Bool {
            slot.interior == .leftward && rows.contains(point)
        }
    }

    /// A row's own swipe (a comment's reply, #3043): its recogniser claims.
    private final class ReplyPan: UIPanGestureRecognizer, SwipeContentClaiming {
        func claimsSwipe(_ slot: SwipeSlot, at point: CGPoint, in space: UIView) -> Bool { slot == .leftward }
    }

    private let space = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))

    /// ⚠️ CONTENT THAT CLAIMS ITS DRAG ON ITSELF (#3043): a recogniser on the
    /// view under the finger, or on an ancestor, declares the claim; the
    /// probe reads it as owned, and the screen's stages never see it.
    @Test func aRecogniserThatClaimsMakesTheDragTheContents() {
        let cell = UIView(frame: CGRect(x: 0, y: 100, width: 400, height: 80))
        let body = UIView(frame: CGRect(x: 60, y: 10, width: 300, height: 40))
        cell.addSubview(body)
        let pan = ReplyPan()
        cell.addGestureRecognizer(pan)
        space.addSubview(cell)
        let point = CGPoint(x: 100, y: 120)
        #expect(SwipeContent.isClaimed(at: point, slot: .leftward, in: space))
        #expect(probe(.leftward, at: point) == .owns)
        #expect(!SwipeContent.isClaimed(at: point, slot: .rightward, in: space))
        #expect(!SwipeContent.isClaimed(at: CGPoint(x: 100, y: 400), slot: .leftward, in: space), "off the row")
        pan.isEnabled = false
        #expect(!SwipeContent.isClaimed(at: point, slot: .leftward, in: space), "a disabled recogniser claimed")
    }

    /// A carousel across the screen, 200 pt high at y 100, three pages wide.
    private func carousel(page: Int) -> UIScrollView {
        let carousel = UIScrollView(frame: CGRect(x: 0, y: 100, width: 400, height: 200))
        carousel.contentSize = CGSize(width: 1200, height: 200)
        carousel.contentOffset = CGPoint(x: CGFloat(page) * 400, y: 0)
        space.addSubview(carousel)
        return carousel
    }

    /// A list over the whole screen under a 100 pt bar, 2000 pt of content.
    private func list(offsetY: CGFloat) -> UIScrollView {
        let list = UIScrollView(frame: space.bounds)
        list.contentInsetAdjustmentBehavior = .never
        list.contentInset = UIEdgeInsets(top: 100, left: 0, bottom: 0, right: 0)
        list.contentSize = CGSize(width: 400, height: 2000)
        list.contentOffset = CGPoint(x: 0, y: offsetY)
        space.addSubview(list)
        return list
    }

    private func probe(_ slot: SwipeSlot, at point: CGPoint, claimer: RowSwipes? = nil) -> SwipeContent {
        SwipeContent.probe(at: point, slot: slot, in: space, claimer: claimer)
    }

    /// A switch or a slider tracks its own touches (#2842): a swipe that
    /// begins on one is the control's — a guest's Settings row keeps its
    /// toggle under the tab swipe — and the screen around it is nothing.
    @Test func aSwitchOrASliderOwnsItsDrag() {
        let row = UIView(frame: CGRect(x: 0, y: 100, width: 400, height: 60))
        let toggle = UISwitch(frame: CGRect(x: 320, y: 10, width: 60, height: 40))
        row.addSubview(toggle)
        let slider = UISlider(frame: CGRect(x: 20, y: 300, width: 300, height: 40))
        space.addSubview(row)
        space.addSubview(slider)
        #expect(probe(.rightward, at: CGPoint(x: 345, y: 130)) == .owns)
        #expect(probe(.leftward, at: CGPoint(x: 150, y: 320)) == .owns)
        #expect(probe(.leftward, at: CGPoint(x: 150, y: 130)) == .none, "the row beside the switch")
    }

    @Test func aCarouselScrollsOnlyTheWayItHasTravel() {
        _ = carousel(page: 0)
        let onIt = CGPoint(x: 200, y: 200)
        #expect(probe(.leftward, at: onIt) == .scrolls)
        #expect(probe(.rightward, at: onIt) == .none, "on its first page it has nothing to the left")
        #expect(probe(.fromTrailingEdge, at: CGPoint(x: 390, y: 200)) == .scrolls, "an edge slot asks as its interior")
        #expect(probe(.leftward, at: CGPoint(x: 200, y: 500)) == .none, "off the carousel")
    }

    @Test func aCarouselOnItsLastPageScrollsBackOnly() {
        _ = carousel(page: 2)
        #expect(probe(.leftward, at: CGPoint(x: 200, y: 200)) == .none)
        #expect(probe(.rightward, at: CGPoint(x: 200, y: 200)) == .scrolls)
    }

    @Test func aDeclaredDraggerOwnsHorizontalDragsOnly() {
        let scrubber = Scrubber(frame: CGRect(x: 0, y: 600, width: 400, height: 40))
        space.addSubview(scrubber)
        let onIt = CGPoint(x: 10, y: 620)
        #expect(probe(.rightward, at: onIt) == .owns)
        #expect(probe(.fromLeadingEdge, at: onIt) == .owns, "it keeps even the edge")
        #expect(probe(.downward, at: onIt) == .none)
    }

    @Test func aListScrollsVerticallyByItsTravelUnderItsInsets() {
        let list = list(offsetY: -100)
        let middle = CGPoint(x: 200, y: 400)
        #expect(probe(.downward, at: middle) == .none, "at its top: where a pull to refresh lives")
        #expect(probe(.upward, at: middle) == .scrolls)
        #expect(probe(.leftward, at: middle) == .none, "as wide as it is: no horizontal travel")
        list.contentOffset = CGPoint(x: 0, y: 300)
        #expect(probe(.downward, at: middle) == .scrolls, "not at its top")
        list.contentOffset = CGPoint(x: 0, y: 1200)
        #expect(probe(.upward, at: middle) == .none, "at its bottom")
    }

    @Test func theInnermostContentAnswersFirst() {
        let list = list(offsetY: 300)
        let carousel = UIScrollView(frame: CGRect(x: 0, y: 400, width: 400, height: 200))
        carousel.contentSize = CGSize(width: 1200, height: 200)
        list.addSubview(carousel)
        let onCarousel = CGPoint(x: 200, y: 500 - 300)
        #expect(probe(.leftward, at: onCarousel) == .scrolls, "the carousel")
        #expect(probe(.downward, at: onCarousel) == .scrolls, "the list around it")
    }

    @Test func theScreensClaimOwnsWhatTheWalkCannotSee() {
        _ = list(offsetY: -100)
        let rows = RowSwipes()
        rows.rows = CGRect(x: 0, y: 100, width: 400, height: 300)
        #expect(probe(.leftward, at: CGPoint(x: 200, y: 200), claimer: rows) == .owns)
        #expect(probe(.fromTrailingEdge, at: CGPoint(x: 395, y: 200), claimer: rows) == .owns)
        #expect(probe(.rightward, at: CGPoint(x: 200, y: 200), claimer: rows) == .none)
        #expect(probe(.leftward, at: CGPoint(x: 200, y: 600), claimer: rows) == .none, "outside the rows")
    }

    @Test func nothingUnderTheFingerIsNone() {
        #expect(probe(.leftward, at: CGPoint(x: 200, y: 400)) == .none)
        #expect(probe(.leftward, at: CGPoint(x: 900, y: 400)) == .none, "outside the screen")
    }

    @Test func thePagerYieldsExactlyWhereTheWalkFindsContent() throws {
        let page = UIView()
        let pager = HorizontalPagerView(pages: [page])
        pager.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
        pager.layoutIfNeeded()
        let nested = UIScrollView(frame: CGRect(x: 0, y: 100, width: 400, height: 200))
        nested.contentSize = CGSize(width: 1200, height: 200)
        page.addSubview(nested)
        let scrollView = try #require(pager.pagingScrollView as? HorizontalPagerScrollView)
        let point = CGPoint(x: 200, y: 200)
        let hit = try #require(scrollView.hitTest(point, with: nil))
        for velocity in [CGPoint(x: -800, y: 0), CGPoint(x: 800, y: 0)] {
            let walk = DragContentWalk.hold(under: hit, within: scrollView, velocity: velocity)
            #expect(scrollView.shouldYield(at: point, velocity: velocity) == (walk != nil), "\(velocity)")
        }
        #expect(scrollView.shouldYield(at: point, velocity: CGPoint(x: -800, y: 0)), "the carousel has travel left")
        #expect(!scrollView.shouldYield(at: point, velocity: CGPoint(x: 800, y: 0)), "and none back")
    }
}
