import CoreNavigation
import DesignSystem
import PostGrid
import UIKit

// Its swipes (#2842, design doc 0018). Swiping between the main tabs (#2821,
// #2943): the profile TAB's root is left past either end of its tabs
// — past the first, the tab before (Messages); past the last, the tab after,
// or the pager's own rubber band when there is none (0018 Q4). The shell
// says which tab stands there: this screen names none. A pushed profile
// takes no part: the stack's back answers its leading side.
//
// ⚠️ A PUSHED PROFILE IS A PLAIN PUSH, SO IT POPS WITH THE SYSTEM'S SWIPE
// (#1324): anywhere on the first tab, never a drag a carousel takes; on the
// others, → is the previous tab (#2843).

extension ProfileViewController: SwipeDeclaring {
    /// At the top, ↓ refreshes the profile, with VoiceOver's "Refresh" (the
    /// owner's decision 8). In select mode (History, Saved), which holds the
    /// viewer on the pile: no page and no tab beside, either way.
    func swipeTable(at origin: CGPoint) -> SwipeTable {
        // The tab root's pager hands its end to the shell mid-drag: no page is
        // declared there (`previousTab`).
        let previous: SwipeAnswer = isTabRoot
            ? .passThrough : .previousTab(before: galleryPager.activePageIndex, titles: tabs.map(\.title))
        return Self.swipeTable(selecting: isSelectingPile, previousTab: previous)
    }

    /// The table for a select mode on or off, and what → does. Pure, for tests.
    static func swipeTable(selecting: Bool, previousTab: SwipeAnswer = .passThrough) -> SwipeTable {
        var table = SwipeTable([.downward: .action(.refresh), .rightward: previousTab])
        guard selecting else { return table }
        let held = SwipeAnswer.block(reason: "select mode")
        table[.leftward] = held
        table[.rightward] = held
        return table
    }

    /// A declared action, without its swipe: the header's pull to refresh.
    func performSwipeAction(_ kind: SwipeAction.Kind) -> Bool {
        kind == .refresh && pullIndicator.refreshOnRequest()
    }

    private var isTabRoot: Bool { navigationController?.viewControllers.first === self }

    /// The pager's edges for where this profile stands (every appearance):
    /// a tab root has no back swipe to leave the leading strip to, and its
    /// ends pull the tab beside. And its swipes' VoiceOver equivalents, root
    /// or pushed (idempotent).
    func applyTabRootEdges() {
        installSwipeEquivalents { [weak self] kind in self?.performSwipeAction(kind) ?? false }
        let isTabRoot = isTabRoot
        galleryPager.reservesLeadingEdge = !isTabRoot
        // A pushed profile's first tab belongs to its dismissal: no pull.
        galleryPager.endPullTarget = isTabRoot ? galleryPager.endPullTarget ?? makeTabSwitchPull() : nil
    }
}

extension ProfileViewController: SwipeContentClaiming {
    /// A carousel with a photograph to its left keeps a rightward drag that
    /// began past the edge strip (#691, `ProfileDismissalPolicy`).
    ///
    /// On a later tab the pager's own travel is the table's page, not a claim.
    /// On the first, a pager still settling keeps the drag from the back swipe.
    func claimsSwipe(_ slot: SwipeSlot, at point: CGPoint, in space: UIView) -> Bool {
        guard slot == .rightward else { return false }
        let pager = galleryPager.activePageIndex > 0 ? galleryPager.horizontalPan.view as? UIScrollView : nil
        return !ProfileDismissalPolicy.dragMayDismiss(originX: point.x) {
            MediaCarouselTouchRouting.dragPassesThroughCarousel(
                at: point, in: space, towardsPageDelta: -1, ignoring: pager
            )
        }
    }
}
