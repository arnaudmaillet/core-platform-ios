import DesignSystem
import UIKit

public extension SwipeDeclaring where Self: UIViewController {
    /// A tab root with no pager joins the tab swipe from its WHOLE SURFACE
    /// (#2842: a guest's Settings, the owner 2026-12-11, 0018 Q5): a leftward
    /// swipe anywhere reaches the tab after, a rightward one the tab before.
    /// The first 8 pt decide, as on the map's edge (`TabSwitchEdgeRecognizer`),
    /// and the resolver grants it with this screen's table and the content
    /// under the start: a switch or a slider keeps its drag, a block keeps
    /// it from the shell, no tab that way leaves the screen still.
    ///
    /// `scrollViews` — the screen's lists — wait for it. It fails at once off
    /// the stack's root and within 8 pt of a vertical start, so a scroll is
    /// never held past its own threshold, and a member's pushed Settings
    /// keeps UIKit's back swipe untouched. Nothing with the swipe off.
    @discardableResult
    func installTabSwitchSurface(holding scrollViews: [UIScrollView]) -> [TabSwitchEdgeRecognizer] {
        guard let pull = makeTabSwitchPull() else { return [] }
        return installTabSwitchSurface(holding: scrollViews, pull: pull)
    }

    /// The same with `pull` given: the flag already read. Tests.
    internal func installTabSwitchSurface(
        holding scrollViews: [UIScrollView], pull: TabSwitchPull
    ) -> [TabSwitchEdgeRecognizer] {
        [PagerEnd.leading, .trailing].map { end in
            let recognizer = TabSwitchEdgeRecognizer(end: end)
            recognizer.pullTarget = pull
            recognizer.inStrip = { [weak self] _ in
                guard let self, let stack = navigationController else { return false }
                return stack.viewControllers.first === self && stack.topViewController === self
            }
            view.addGestureRecognizer(recognizer)
            for scrollView in scrollViews {
                scrollView.panGestureRecognizer.require(toFail: recognizer)
            }
            return recognizer
        }
    }
}
