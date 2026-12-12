import DesignSystem
import UIKit

// A carousel always rests on exactly one media (#2849, the owner
// 2026-12-11): never between two, after any freeze, any thaw, any
// interruption. One rule here, for every freezer that reaches it
// (`setContentScrollEnabled` → `CarouselFreezeLedger`): the side list, the
// dismissal grab, the comments' engagement, the zoom destination.
extension MediaCarouselView {
    /// How the pages move when the screen freezes or thaws them.
    enum Motion: Equatable, Sendable {
        /// At rest, or moved by an animation of the carousel's own.
        case still
        /// Under a finger: no rest is decided yet.
        case dragged
        /// Gliding after a release, towards `coastTarget`.
        case coasting
    }

    /// The pages' motion now.
    var motion: Motion {
        if scroller.isDragging { return .dragged }
        return scroller.isDecelerating ? .coasting : .still
    }

    /// Freezes the pages under the finger — for a dismissal, the side list's
    /// drag, the comments' engagement — or lets them move again.
    ///
    /// ⚠️ A DISMISS GRAB AND THIS CAROUSEL WANT THE SAME DRAG (#1738). The
    /// grab is horizontal and so is this, and this scroll view is directly
    /// under the finger on any post whose media has more than one page — so a
    /// drag that begins a dismissal also pages the media, and the two share a
    /// gesture neither can finish. Filmed as the close tearing in half: the
    /// page frozen part-way across with the grid showing beside it.
    ///
    /// ⚠️ A FREEZE SETTLES, IT NEVER HALTS IN PLACE (#2849). It used to stop
    /// the pages where they stood, "which is now its rest" — and nothing ever
    /// brought them back onto a page: a second finger's edge swipe while the
    /// first paged the media left the carousel split between two media, the
    /// side list open, closed, and after. Now the pages the freeze catches
    /// moving settle on the rest their glide was bent to, or the nearest one
    /// when a finger still held them, and stop there; the thaw puts any
    /// carousel it finds off a rest back on the nearest. The pan is off for
    /// the whole freeze, so the finger no longer drives the pages, and the
    /// rest is the offset at once: anything that reads the page after the
    /// freeze — a flight staging — reads the page it lands on.
    public func setScrollEnabled(_ enabled: Bool) {
        setScrollEnabled(enabled, motion: motion)
    }

    /// `setScrollEnabled` with the motion handed in: a test cannot put a
    /// scroll view under a finger.
    func setScrollEnabled(_ enabled: Bool, motion: Motion) {
        guard scroller.isScrollEnabled != enabled else { return }
        scroller.isScrollEnabled = enabled
        switch motion {
        case .dragged:
            settle(onRestNear: scroller.contentOffset.x)
        case .coasting:
            settle(onRestNear: coastTarget ?? scroller.contentOffset.x)
        case .still:
            // A carousel at rest stays where it is; one left off a rest by
            // anything (a path that halted it, a move cut short) goes to the
            // nearest when the screen hands it back. Never under an animation
            // of the carousel's own, which is already on its way to a rest.
            guard enabled, !cardMotion.isSnappingByHand,
                  abs(restOffset(near: scroller.contentOffset.x) - scroller.contentOffset.x) > RowEdgeSnap.slack
            else { return }
            settle(onRestNear: scroller.contentOffset.x)
        }
    }

    /// The rest nearest `offset`: a page's origin, or on a card the nearest
    /// item edge (`RowEdgeSnap`, the strip's own rests).
    func restOffset(near offset: CGFloat) -> CGFloat {
        guard pageViews.count > 1, bounds.width > 0 else { return 0 }
        if style == .card {
            return RowEdgeSnap.target(
                projected: offset, direction: nil, items: itemExtents,
                viewport: bounds.width, margin: 0, offsets: offsetRange
            )
        }
        return self.offset(forPage: page(nearest: offset))
    }

    /// Stops the pages wherever they are, then brings them onto the rest
    /// nearest `offset`: in a short glide on the paging curve, at once under
    /// Reduce Motion or off screen. The offset is the rest from here on, so
    /// the page, its counter and its strip are that rest's at once.
    private func settle(onRestNear offset: CGFloat) {
        let rest = restOffset(near: offset)
        scroller.setContentOffset(scroller.contentOffset, animated: false)
        coastTarget = nil
        if style == .card { focusFollowsOffset = true }
        let pages = scroller
        let move = { pages.contentOffset.x = rest }
        if MotionPreference.reducesMotion || window == nil
            || abs(rest - scroller.contentOffset.x) <= RowEdgeSnap.slack {
            move()
        } else {
            UIView.animate(
                withDuration: Self.settleDuration, delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction],
                animations: move
            )
        }
        scrollViewDidScroll(scroller)
        if style == .card { markRested() }
        cardMotion.reset()
    }

    /// The settle's length: the issue's "about 0.2 s", a page's own short
    /// glide rather than a flight.
    static let settleDuration: TimeInterval = 0.2
}
