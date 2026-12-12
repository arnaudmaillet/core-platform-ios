import CoreModels
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import PostGrid

/// A carousel always rests on exactly one media (#2849): a freeze that
/// catches the pages moving settles them on one, and a thaw puts back on the
/// nearest any carousel it finds off a rest. Filmed by the owner: a second
/// finger's edge swipe (the side list) while the first paged a gallery left
/// it split between two media, the side list open, closed, and after.
///
/// The motion is handed in (`setScrollEnabled(_:motion:)`): a test cannot put
/// a scroll view under a finger. Off a window, the settle is immediate.
@MainActor
struct CarouselFreezeRestTests {
    private func carousel(_ style: MediaCarouselView.Style = .page, pages count: Int = 10) -> MediaCarouselView {
        let width: CGFloat = 390
        let height = style == .card ? MediaCarouselView.cardHeight(forBoxWidth: width, pageCount: count) : 520
        let view = MediaCarouselView(style: style, frame: CGRect(x: 0, y: 0, width: width, height: height))
        view.configure(
            with: (0..<count).map { GalleryPost.MediaPage(thumbnailURL: URL(string: "mock://t/\($0)")) },
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        view.layoutIfNeeded()
        return view
    }

    /// The offset `fraction` of the way from page `index` to the next.
    private func between(_ view: MediaCarouselView, _ index: Int, _ fraction: CGFloat) -> CGFloat {
        let from = view.debugOffset(forPage: index)
        return from + (view.debugOffset(forPage: index + 1) - from) * fraction
    }

    /// The release of a drag from page `from`, its glide bent to the page the
    /// carousel's own rule picks for `velocity`.
    private func release(_ view: MediaCarouselView, from: Int, velocity: CGFloat) {
        view.setPage(from, animated: false)
        view.scrollViewWillBeginDragging(view.scroller)
        var target = CGPoint(x: view.debugOffset(forPage: from + 1), y: 0)
        withUnsafeMutablePointer(to: &target) {
            view.scrollViewWillEndDragging(
                view.scroller, withVelocity: CGPoint(x: velocity, y: 0), targetContentOffset: $0
            )
        }
    }

    // MARK: - A freeze while the pages move

    /// The owner's case: a finger holds the pages part-way across when the
    /// side list engages. No rest was decided: the nearest page.
    @Test(arguments: [(CGFloat(0.4), 6), (CGFloat(0.6), 7)])
    func aFreezeUnderAFingerRestsOnTheNearestPage(fraction: CGFloat, expected: Int) {
        let view = carousel()
        var pages: [Int] = []
        view.onPageChanged = { pages.append($0) }
        view.debugScroll(toOffsetX: between(view, 6, fraction))

        view.setScrollEnabled(false, motion: .dragged)

        #expect(view.debugContentOffsetX == view.debugOffset(forPage: expected), "halted between two media")
        #expect(view.currentPage == expected)
        #expect(pages.last == expected, "the counter shows another page")
        #expect(!view.scroller.isScrollEnabled, "the freeze did not freeze")
    }

    /// A glide caught mid-way rests where it was going, even while the
    /// nearest page is still the one it left.
    @Test func aFreezeDuringAGlideRestsOnThePageItWasGoingTo() {
        let view = carousel()
        var position: CGFloat?
        view.onScrollPosition = { position = $0 }
        release(view, from: 6, velocity: 2)
        view.debugScroll(toOffsetX: between(view, 6, 0.3))
        #expect(view.currentPage == 6)

        view.setScrollEnabled(false, motion: .coasting)

        #expect(view.debugContentOffsetX == view.debugOffset(forPage: 7), "not on the page the glide was going to")
        #expect(view.currentPage == 7)
        #expect(position == 7, "the page strip shows another position")
    }

    /// A card's strip rests on an item's edge, the strip's own rests.
    @Test func aCardFrozenUnderAFingerRestsOnAnEdge() {
        let view = carousel(.card, pages: 6)
        let anchors = view.debugAnchors()
        let rests = (anchors.leading + anchors.trailing).sorted()
        let mid = (rests[1] + rests[2]) / 2 + 3
        view.debugScroll(toOffsetX: mid)

        view.setScrollEnabled(false, motion: .dragged)

        let offset = view.debugContentOffsetX
        #expect(rests.contains { abs($0 - offset) <= RowEdgeSnap.slack }, "the strip stopped mid-item at \(offset)")
    }

    // MARK: - The thaw

    /// Whatever left the pages off a rest, the thaw puts them on the nearest
    /// before the screen hands them back.
    @Test func aThawOffARestSettlesOnTheNearestPage() {
        let view = carousel()
        view.debugScroll(toOffsetX: between(view, 3, 0.7))
        view.setScrollEnabled(false, motion: .still)
        #expect(view.debugContentOffsetX == between(view, 3, 0.7), "a freeze moved pages that were not moving")

        view.setScrollEnabled(true, motion: .still)

        #expect(view.debugContentOffsetX == view.debugOffset(forPage: 4))
        #expect(view.currentPage == 4)
        #expect(view.scroller.isScrollEnabled)
    }

    // MARK: - At rest

    /// A carousel on a page stays on it through a freeze and a thaw, and no
    /// one hears of a page change.
    @Test(arguments: [MediaCarouselView.Motion.still, .dragged, .coasting])
    func aCarouselAtRestDoesNotMove(motion: MediaCarouselView.Motion) {
        let view = carousel()
        view.setPage(5, animated: false)
        var pages: [Int] = []
        view.onPageChanged = { pages.append($0) }

        view.setScrollEnabled(false, motion: motion)
        view.setScrollEnabled(true, motion: .still)

        #expect(view.debugContentOffsetX == view.debugOffset(forPage: 5))
        #expect(view.currentPage == 5)
        #expect(pages.isEmpty, "a page change at rest: \(pages)")
    }
}
