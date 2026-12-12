import CoreNavigation
import DesignSystem
import UIKit

// Its swipes (#2842, design doc 0018). Swiping between the main tabs (#2821,
// `-tab-swipe`): the profile TAB's root is left past either end of its tabs
// — past the first, the tab before (Messages); past the last, the tab after,
// or the pager's own rubber band when there is none (0018 Q4). The shell
// says which tab stands there: this screen names none. A pushed profile
// takes no part: the stack's back answers its leading side.

extension ProfileViewController: SwipeDeclaring {
    /// Nothing of its own but in select mode (History, Saved), which holds
    /// the viewer on the pile: no page and no tab beside, either way.
    func swipeTable(at origin: CGPoint) -> SwipeTable {
        Self.swipeTable(selecting: isSelectingPile)
    }

    /// The table for a select mode on or off. Pure, for tests.
    static func swipeTable(selecting: Bool) -> SwipeTable {
        guard selecting else { return SwipeTable() }
        let held = SwipeAnswer.block(reason: "select mode")
        return SwipeTable([.leftward: held, .rightward: held])
    }

    private var isTabRoot: Bool { navigationController?.viewControllers.first === self }

    /// The pager's edges for where this profile stands (every appearance):
    /// a tab root has no back swipe to leave the leading strip to, and its
    /// ends pull the tab beside.
    func applyTabRootEdges() {
        let isTabRoot = isTabRoot
        galleryPager.reservesLeadingEdge = !isTabRoot
        // A pushed profile's first tab belongs to its dismissal: no pull.
        galleryPager.endPullTarget = isTabRoot ? galleryPager.endPullTarget ?? makeTabSwitchPull() : nil
    }
}
