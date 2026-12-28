import Testing
import UIKit
@testable import DesignSystem

/// #2686, the owner 2026-12-03: a fast swipe back up the profile that reached
/// the top refreshed by accident, its loader drawn at once. Only a drag that
/// begins with the list at its top draws the loader and refreshes; a drag that
/// began down the list does neither, however far past the top it carries.
@MainActor
struct PullRefreshFromTopTests {
    private let threshold = PullRefreshRule.threshold

    @Test func aDragFromDownTheListNeitherDrawsNorRefreshes() {
        let trigger = PullRefreshTrigger()
        var fired = false
        for pulled in stride(from: CGFloat(-600), through: threshold + 60, by: 20) {
            fired = trigger.update(pulled: pulled, isTracking: true, isRefreshing: false) || fired
            #expect(trigger.progress(pulled: pulled) == 0, "drew at \(pulled)")
        }
        #expect(!fired, "a drag that began down the list refreshed at the top")
        // The bounce after it draws nothing either.
        trigger.update(pulled: threshold / 2, isTracking: false, isRefreshing: false)
        #expect(trigger.progress(pulled: threshold / 2) == 0)
    }

    @Test func theNextDragFromTheTopDoes() {
        let trigger = PullRefreshTrigger()
        trigger.update(pulled: -400, isTracking: true, isRefreshing: false)
        trigger.update(pulled: threshold + 20, isTracking: true, isRefreshing: false)
        trigger.update(pulled: 0, isTracking: false, isRefreshing: false)
        // Lifted, then pulled again from the top.
        trigger.update(pulled: 0, isTracking: true, isRefreshing: false)
        #expect(trigger.progress(pulled: PullRefreshRule.pulled(forProgress: 0.5)) == 0.5)
        #expect(trigger.progress(pulled: PullRefreshRule.drawStart) == 0, "drew before half way")
        #expect(!trigger.update(pulled: threshold - 1, isTracking: true, isRefreshing: false))
        #expect(trigger.update(pulled: threshold, isTracking: true, isRefreshing: false))
    }

    @Test func aDragFromWithinAPixelOfTheTopIsFromTheTop() {
        let trigger = PullRefreshTrigger()
        trigger.update(pulled: -0.33, isTracking: true, isRefreshing: false)
        #expect(trigger.pullBeganAtTop)
        let scrolled = PullRefreshTrigger()
        scrolled.update(pulled: -PullRefreshRule.topTolerance - 1, isTracking: true, isRefreshing: false)
        #expect(!scrolled.pullBeganAtTop)
    }

    /// The owner's device: a quick flick back up the inbox from just under
    /// its search field refreshed — the field folded away, the list's top
    /// inset with it, the page read as at its top.
    @Test func aDragOnAListWithItsSearchFieldFoldedIsNotFromTheTop() {
        let trigger = PullRefreshTrigger()
        trigger.listIsFullyOpen = false
        var fired = false
        for pulled in stride(from: CGFloat(0), through: threshold + 40, by: 10) {
            fired = trigger.update(pulled: pulled, isTracking: true, isRefreshing: false) || fired
        }
        #expect(!fired)
        #expect(trigger.progress(pulled: threshold) == 0)
        trigger.update(pulled: 0, isTracking: false, isRefreshing: false)
        // The field out again: the next pull from the top refreshes.
        trigger.listIsFullyOpen = true
        trigger.update(pulled: 0, isTracking: true, isRefreshing: false)
        #expect(trigger.update(pulled: threshold, isTracking: true, isRefreshing: false))
    }

    /// The owner's device: a drag from the top folded the search field, the
    /// finger lifted with the list still — no reading said so — and the next
    /// drag, a flick back up from under the field, unfolded the field before
    /// its first reading. The pan's start decides, on the reading before it.
    @Test func aNewDragStartsWhereThePanFoundTheList() {
        let trigger = PullRefreshTrigger()
        trigger.update(pulled: 0, isTracking: false, isRefreshing: false)
        trigger.debugPanBegan()
        #expect(trigger.pullBeganAtTop, "from the top, fully open")
        trigger.update(pulled: 0, isTracking: true, isRefreshing: false)
        // The drag folds the field; the finger lifts with nothing moving after.
        trigger.listIsFullyOpen = false
        trigger.update(pulled: 0, isTracking: true, isRefreshing: false)
        trigger.debugPanEnded()
        // The flick back down: the field unfolds before its first reading.
        trigger.debugPanBegan()
        #expect(!trigger.pullBeganAtTop, "the drag kept the drag before's start, or read it late")
        trigger.listIsFullyOpen = true
        trigger.update(pulled: 14, isTracking: true, isRefreshing: false)
        #expect(!trigger.update(pulled: threshold + 20, isTracking: true, isRefreshing: false))
        #expect(trigger.progress(pulled: threshold) == 0)
    }

    /// The owner's device: a quick flick down from the top pulled 50pt under
    /// the finger, the momentum carried the list to 138pt and the ring
    /// followed it to full — no refresh, but it read as one.
    @Test func aFlingsBounceNeverFillsTheRing() {
        let trigger = PullRefreshTrigger()
        trigger.update(pulled: 0, isTracking: true, isRefreshing: false)
        trigger.update(pulled: 120, isTracking: true, isRefreshing: false)
        let underFinger = trigger.progress(pulled: 120)
        #expect(underFinger > 0)
        for pulled in stride(from: CGFloat(130), through: threshold + 30, by: 10) {
            trigger.update(pulled: pulled, isTracking: false, isRefreshing: false)
            #expect(trigger.progress(pulled: pulled) <= underFinger, "the bounce filled the ring at \(pulled)")
        }
        for pulled in stride(from: threshold + 30, through: 0, by: -10) {
            trigger.update(pulled: pulled, isTracking: false, isRefreshing: false)
            #expect(trigger.progress(pulled: pulled) <= PullRefreshRule.progress(pulled: pulled) + 0.0001)
        }
    }

    @Test func theRefreshControlReadsTheTopAsTheListFullyOpen() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let list = UIScrollView(frame: window.bounds)
        list.contentSize = CGSize(width: 390, height: 2000)
        list.contentInset.top = 60  // the field out
        window.addSubview(list)
        window.isHidden = false
        defer { window.isHidden = true }
        let control = AppRefreshControl()
        list.refreshControl = control
        let top = list.adjustedContentInset.top
        list.contentOffset.y = -top
        // The field folds away: the inset narrows, the list at its new top.
        list.contentInset.top = 0
        list.contentOffset.y = -list.adjustedContentInset.top
        control.debugFollow(list, isTracking: true)
        #expect(!control.debugPullBeganAtTop, "a drag under the folded field counted from the top")
        control.debugFollow(list, isTracking: false)
        list.contentInset.top = 60
        list.contentOffset.y = -top
        control.debugFollow(list, isTracking: true)
        #expect(control.debugPullBeganAtTop)
    }

    /// Relationships and the person lists (#2843): the titled blur's
    /// clearance stands at its full depth over an empty list, and shrinks to
    /// what the first row lacks once it is laid out. That is the first row's
    /// rest, not a piece folding away: a pull from there is from the top.
    @Test func theTitledClearanceIsNotAPieceFoldingAway() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let list = UIScrollView(frame: window.bounds)
        window.addSubview(list)
        window.isHidden = false
        defer { window.isHidden = true }
        let control = AppRefreshControl()
        list.refreshControl = control
        list.installTopFadeClearance()
        let empty = list.topFadeClearance
        try #require(empty > PullRefreshRule.topTolerance)
        list.contentOffset.y = -list.adjustedContentInset.top

        let row = UILabel(frame: CGRect(x: 0, y: 12, width: 390, height: 40))
        row.text = "First row"
        list.addSubview(row)
        list.contentSize = CGSize(width: 390, height: 2000)
        list.layoutIfNeeded()
        try #require(list.topFadeClearance < empty - PullRefreshRule.topTolerance)
        list.contentOffset.y = -list.adjustedContentInset.top
        control.debugFollow(list, isTracking: true)
        #expect(control.debugPullBeganAtTop, "no pull on a titled list ever counted as from the top")
    }

    @Test func theProfileIndicatorWearsTheSameRule() {
        let indicator = HeroPullToRefreshView()
        indicator.minimumShown = 0
        var refreshes = 0
        indicator.onRefresh = { refreshes += 1 }
        indicator.setPull(-500, isTracking: true)
        indicator.setPull(threshold + 40, isTracking: true)
        #expect(refreshes == 0, "a fast swipe back up refreshed at the top")
        #expect(indicator.debugLoader.isHidden, "the loader drew for a drag from down the page")
        indicator.setPull(0, isTracking: false)
        indicator.setPull(0, isTracking: true)
        indicator.setPull(threshold, isTracking: true)
        #expect(refreshes == 1)
    }
}
