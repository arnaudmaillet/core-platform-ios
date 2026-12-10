import CoreNavigation
import DesignSystem
import UIKit

// Swiping between the main tabs (#2821, `-tab-swipe`): the profile TAB's
// root is left past either end of its tabs — past the first, the tab before
// (Messages); past the last, the tab after, or a rubber band on black when
// there is none. The shell says which tab stands there: this screen names
// none. A pushed profile takes no part.

extension ProfileViewController: TabSwitchParticipant {
    var tabSwitchExits: Set<PagerEnd> { isTabRoot ? [.leading, .trailing] : [] }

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
