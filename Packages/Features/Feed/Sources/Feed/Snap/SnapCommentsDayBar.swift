import CoreNavigation
import DesignSystem
import ThreadKit
import UIKit

/// What the comments' day asks of its screen (#2387): the panel that holds the
/// engagement, and what stands beside the day on the bar, which the arithmetic
/// of its width reads.
@MainActor
protocol SnapCommentsDayBarHost: UIViewController {
    var commentsContentVC: UIViewController? { get }
    var backItem: UIBarButtonItem? { get }
    var engagedChromeOnBar: Bool { get }
    var engagedChromeHasMedia: Bool { get }
    var isCommentSortAvailable: Bool { get }
    var commentTabs: CommentTabsSelector { get }
    var walletBadge: WalletBadgeButton { get }
    var walletBadgeItem: UIBarButtonItem? { get }
    /// The navigation bar's trailing run as the bars stand.
    func engagedTrailingItems() -> [UIBarButtonItem]
    func applyTrailingNavItems(_ items: [UIBarButtonItem], animated: Bool)
}

/// The day under the header (#757): the open thread's, as a pill on the
/// navigation bar's trailing run (`SnapNavigationBarComposer`, its only
/// writer), and the width the run leaves it.
@MainActor
final class SnapCommentsDayBar {
    private unowned let host: any SnapCommentsDayBarHost

    init(host: any SnapCommentsDayBarHost) {
        self.host = host
    }

    /// The engaged thread's day: the last chip gone under the header, none
    /// before one has. ⚠️ ONE ITEM PER DAY, EACH UNDER ITS OWN IDENTIFIER, as
    /// a conversation's (#755): a new identifier gets the native Liquid Glass
    /// morph. Placed once per turn and never mid-transition (#756).
    private(set) var commentsDay: Date?
    private(set) var commentsDayItem: UIBarButtonItem?
    private var trailingPlacementScheduled = false

    /// The engaged panel's day, as it changes. Internal for tests.
    func setCommentsDay(_ day: Date?) {
        guard day != commentsDay else { return }
        commentsDay = day
        commentsDayItem = day.map(makeCommentsDayItem)
        applyWidth()
        scheduleTrailingPlacement()
    }

    private func makeCommentsDayItem(_ day: Date) -> UIBarButtonItem {
        let pill = SnapBarDayPill(day: day)
        pill.addAction(UIAction { [weak self] _ in
            (self?.host.commentsContentVC as? PostDetailViewController)?.scrollToDay(day)
        }, for: .primaryActionTriggered)
        return BarItems.container(id: "snap.comments.day.\(Int(day.timeIntervalSince1970))", view: pill)
    }

    /// Hears the day off the panel that holds the engagement.
    ///
    /// ⚠️ ONLY THE CURRENT PAGE'S PANEL DRIVES THE BAR, at the mount too. A
    /// preview mounts while the page being left still owns the engagement,
    /// and reading ITS day there cleared the pill mid-swipe; a cancelled
    /// swipe never brought it back. A preview is heard at its promotion
    /// instead (`syncCommentsDay`).
    func observeCommentsDay(of detail: PostDetailViewController?) {
        detail?.onDayUnderHeaderChange = { [weak self, weak detail] day in
            guard let self, let detail, self.host.commentsContentVC === detail else { return }
            self.setCommentsDay(day)
        }
        guard let detail, host.commentsContentVC === detail else { return }
        setCommentsDay(detail.dayUnderHeader)
    }

    /// Reads the day off the panel that holds the engagement, whichever
    /// route made it the one: a promotion, a settle, a cancelled swipe.
    func syncCommentsDay() {
        setCommentsDay((host.commentsContentVC as? PostDetailViewController)?.dayUnderHeader)
    }

    private func scheduleTrailingPlacement() {
        guard host.view.window != nil else {
            return host.applyTrailingNavItems(host.engagedTrailingItems(), animated: false)
        }
        guard !trailingPlacementScheduled else { return }
        trailingPlacementScheduled = true
        // The next turn: scrolls and layouts reach here inside diffable
        // applies' `performWithoutAnimation` (#756).
        DispatchQueue.main.async { [weak self] in self?.placeTrailingAfterTransition() }
    }

    /// Not during a push: items set then land unanimated at its end (#756).
    private func placeTrailingAfterTransition() {
        if let coordinator = host.transitionCoordinator,
           coordinator.animate(alongsideTransition: nil, completion: { [weak self] _ in
               DispatchQueue.main.async { self?.placeTrailingAfterTransition() }
           }) {
            return
        }
        trailingPlacementScheduled = false
        host.applyTrailingNavItems(host.engagedTrailingItems(), animated: true)
    }

    // MARK: - Its width

    /// ⚠️ THE DAY GIVES WAY FIRST (#757): it takes what the run leaves — bar
    /// margins, the back arrow and the sort on the left, the ✕ and the points
    /// on the right — and truncates in it. The bar does not negotiate: the
    /// instant a run does not fit it hides a whole item behind a `•••` menu.
    ///
    /// Idempotent, and cheap enough for every layout pass: an unchanged width
    /// writes nothing. Called wherever the bar's geometry can move — a layout
    /// pass of this screen, the sort joining or leaving (`setEngagedChrome`,
    /// `setCommentTabsAvailable`), the wallet badge growing a digit.
    func applyWidth() {
        guard let pill = commentsDayItem?.customView as? SnapBarDayPill else { return }
        // The first width that is real: the bar's, else its navigation
        // controller's (already on screen when this screen's view loads for a
        // push), else this screen's own.
        let bar = [
            host.navigationController?.navigationBar.bounds.width,
            host.navigationController?.view.bounds.width,
            host.view.bounds.width,
        ].compactMap { $0 }.first { $0 > 0 } ?? 0
        guard bar > 0 else { return }
        let padding: CGFloat = 18
        let gap = Spacing.sm
        var used: CGFloat = 16 * 2 + padding
        if host.backItem != nil { used += 44 + padding }
        // The sort is on the bar only while a thread that offers it holds the
        // engaged chrome (`CommentSortPolicy`).
        if host.engagedChromeOnBar, host.isCommentSortAvailable { used += gap + padding + host.commentTabs.width }
        if host.engagedChromeOnBar, host.engagedChromeHasMedia { used += 44 + padding + gap }
        if host.walletBadgeItem != nil {
            used += host.walletBadge.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width + padding + gap
        }
        pill.setMaxWidth(bar - used - gap)
    }
}
