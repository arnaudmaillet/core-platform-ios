import Testing
import UIKit
@testable import Feed

/// The pager's lock is never taken from a finger (#2855, the owner's device
/// check): disabling a dragged scroll view cancels its pan where it stands,
/// between two pages.
@MainActor
struct SnapPagerScrollLockTests {
    /// A scroll view whose finger the test sets.
    final class Pager: UIScrollView {
        var finger = false
        override var isTracking: Bool { finger }
        override var isDragging: Bool { finger }
    }

    @Test func aLockWaitsForTheFingerAndLettingGoDoesNot() {
        let pager = Pager()
        let lock = SnapPagerScrollLock { pager }
        pager.finger = true
        lock.followSettledPage(isText: true)
        #expect(pager.isScrollEnabled, "the lock cancelled the reader's drag")

        pager.finger = false
        lock.reapply()
        #expect(!pager.isScrollEnabled, "the lock never came once the pager stopped")

        pager.finger = true
        lock.followSettledPage(isText: false)
        #expect(pager.isScrollEnabled, "letting go waited for the finger")
    }

    /// A dismissal's grab wins its touch, which is the pager's too: its hold
    /// applies at once, the pager back on the page the grab carries (#2934,
    /// the owner's device check: the feed paged under the dragged window).
    @Test func aGrabsHoldTakesThePagerFromTheFingerBackOnItsPage() {
        let pager = Pager(frame: CGRect(x: 0, y: 0, width: 100, height: 200))
        pager.isPagingEnabled = true
        pager.contentSize = CGSize(width: 100, height: 800)
        let lock = SnapPagerScrollLock { pager }
        pager.contentOffset = CGPoint(x: 0, y: 212)
        pager.finger = true
        #expect(SnapPagerScrollLock.isBetweenPages(pager), "a page scroll under way")

        lock.hold(.dismissal)
        #expect(!pager.isScrollEnabled, "the grab's hold waited for the finger it is taken from")
        #expect(pager.contentOffset.y == 200, "the pager stayed between two pages")
        #expect(!SnapPagerScrollLock.isBetweenPages(pager))

        lock.release(.dismissal)
        #expect(pager.isScrollEnabled, "the grab's release kept the pager")
    }
}
