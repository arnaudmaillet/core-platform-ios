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
}
