import UIKit

/// On a push, the search field's magnifier leaves with its text (#3220).
///
/// ⚠️ **UIKIT TAKES THE FIELD AWAY IN THREE PIECES.** A conversation has no
/// search field, so the bar folds the inbox's: the text goes in one frame, the
/// grey ground fades in a few, and the magnifier fades over about nine while
/// it climbs, alone on an empty ground. The system's own magnifier does the
/// same as ours (`SearchFieldStyle`), filmed side by side. The ground keeps
/// UIKit's fade; the magnifier is hidden as the push starts, in the turn the
/// text goes.
///
/// ⚠️ HIDDEN, NOT CLEAR: UIKit animates the opacity of the field's parts, and
/// would bring an alpha back.
extension MessagesInboxViewController {
    /// From `viewWillDisappear`: only for a page pushed over the inbox in its
    /// own stack. A tab switch, a sheet and the search itself leave it.
    func hideMagnifierForPush() {
        guard isLeavingByPush, let search = navigationItem.searchController, !search.isActive else { return }
        search.searchBar.searchTextField.leftView?.isHidden = true
    }

    /// From `viewWillAppear`, before any return is drawn: a pop, a swipe back
    /// from its first frame (landed or given up), a push taken back, a tab.
    func showMagnifier() {
        navigationItem.searchController?.searchBar.searchTextField.leftView?.isHidden = false
    }

    /// Told by the transition, as a pop is (`isAppearingByPop`). A push with
    /// no animation has none, and nothing to watch leave.
    private var isLeavingByPush: Bool {
        guard let coordinator = transitionCoordinator, coordinator.isAnimated,
              let stack = navigationController else { return false }
        return coordinator.viewController(forKey: .from) === self
            && stack.topViewController !== self && stack.viewControllers.contains(self)
    }
}
