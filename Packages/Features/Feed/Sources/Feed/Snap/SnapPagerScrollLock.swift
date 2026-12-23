import UIKit

/// The one owner of the full-screen feed's pager `isScrollEnabled` (#2387).
///
/// Four things hold the pager still, each for a reason of its own:
/// - **the comments sheet**, for as long as it is up (#2087);
/// - **a text page's resting panel**, once its page has settled: its own
///   stream would chain with the pager (see `ScrollLock`);
/// - **a dismissal grab**, for the length of the gesture;
/// - **the reaction rail** (#3077), for as long as it is up.
///
/// The pager scrolls only while nobody holds it. A release lets go of its
/// own hold and of nothing else, so a sheet that ends during a grab, or an
/// engagement torn down under one, no longer hands the pager back scrollable
/// in the middle of the gesture, and a grab's release no longer puts back a
/// value another holder has changed since (a sheet that ended meanwhile left
/// the pager locked on a media page with nothing holding it).
///
/// ⚠️ THE SETTLED PAGE HAS THE LAST WORD (`followSettledPage`), as the
/// reconcile always had: it says, at every settle, what is true now — held by
/// the resting panel on a text page, by nobody otherwise — and every hold is
/// re-stated from that. A hold whose release was missed costs one settle,
/// not the rest of the session.
@MainActor
final class SnapPagerScrollLock {
    enum Holder: Hashable {
        case sheet
        case restingPanel
        case dismissal
        case reactionRail
    }

    /// Asked at every write, never kept: the lock can be built before the
    /// screen's view loads, and the pager it writes is the one there then.
    private let pager: @MainActor () -> UIScrollView?
    private(set) var holders: Set<Holder> = []

    init(pager: @escaping @MainActor () -> UIScrollView?) {
        self.pager = pager
    }

    /// Whether anybody holds the pager.
    var isLocked: Bool { !holders.isEmpty }

    /// Takes `holder`'s hold.
    ///
    /// ⚠️ A dismissal's hold is re-entrant and changes nothing the second time,
    /// as `ScrollLock.freeze` was: a gesture that reports its start twice
    /// must not write anything.
    func hold(_ holder: Holder) {
        if holder == .dismissal, holders.contains(.dismissal) { return }
        holders.insert(holder)
        apply()
    }

    /// Lets go of `holder`'s hold, and only of it.
    ///
    /// ⚠️ A dismissal's release with no hold outstanding writes nothing, as
    /// `ScrollLock.thaw` did: it must never be a way to enable scrolling.
    func release(_ holder: Holder) {
        if holder == .dismissal, !holders.contains(.dismissal) { return }
        holders.remove(holder)
        apply()
    }

    /// The settled page's answer, which every hold is re-stated from: the
    /// resting panel holds a text page's pager, and nothing else survives.
    func followSettledPage(isText: Bool) {
        holders = isText ? [.restingPanel] : []
        apply()
    }

    /// The lock as it stands, applied now unless the pager is moving
    /// (`apply`): the pager's settle calls it once it stops.
    func reapply() { apply() }

    /// ⚠️ NEVER TAKEN FROM A FINGER (#2855, the owner's device check): a page
    /// mounting its panel while the reader drags past it settled the lock
    /// mid-pan, and disabling the pager cancelled the pan where it stood —
    /// between two pages (`-swipe-trace`: `pan end v=0.00 target=2092`). A
    /// lock waits for the pager to stop; letting go never waits.
    ///
    /// ⚠️ EXCEPT A DISMISSAL'S (#2934, the owner's device check 2026-12-14:
    /// "on grab to dismiss, we can scroll the feed at the same time"). Its
    /// hold is taken BY a finger: the grab recognises alongside the pager's
    /// pan, and the touch it begins on is the pager's too (`isTracking`), so
    /// the rule above kept every grab from locking anything and the feed
    /// paged to the next post under the window being dragged — every
    /// hero-dismissed reader since #2855. The grab won that gesture: its
    /// hold applies at once, cancelling the pager's pan, and puts the pager
    /// back on the page the grab carries (`restingPage`). A page scroll under
    /// way never starts a grab (`SnapZoomDestination.isReadyForInteractiveDismissal`).
    private func apply() {
        guard let pager = pager() else { return }
        let enabled = holders.isEmpty
        if !enabled, holders.contains(.dismissal), pager.isScrollEnabled {
            let page = Self.restingOffset(of: pager)
            pager.isScrollEnabled = false
            if pager.contentOffset != page { pager.setContentOffset(page, animated: false) }
            #if DEBUG
            SnapSwipeTrace.log("lock ON \(holders) from a grab")
            #endif
            return
        }
        if !enabled, pager.isTracking || pager.isDragging || pager.isDecelerating { return }
        #if DEBUG
        if pager.isScrollEnabled != enabled { SnapSwipeTrace.log("lock \(enabled ? "off" : "ON \(holders)")") }
        #endif
        pager.isScrollEnabled = enabled
    }

    /// The offset of the page `pager` rests nearest to: a paging pager's
    /// pages are its height apart — and so are those of a pager with its own
    /// settle (`SnapSharpSettle`, #3052). Pure.
    static func restingOffset(of pager: UIScrollView) -> CGPoint {
        let height = pager.bounds.height
        let pages = pager.isPagingEnabled || (pager as? SnapFeedCollectionView)?.sharpSettle != nil
        guard pages, height > 0 else { return pager.contentOffset }
        let top = -pager.adjustedContentInset.top
        let page = ((pager.contentOffset.y - top) / height).rounded()
        return CGPoint(x: pager.contentOffset.x, y: top + page * height)
    }

    /// Whether `pager` is between two pages: a page scroll under way, a
    /// finger's or a spring's.
    static func isBetweenPages(_ pager: UIScrollView) -> Bool {
        abs(restingOffset(of: pager).y - pager.contentOffset.y) > 0.5
    }
}
