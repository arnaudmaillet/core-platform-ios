import CoreNavigation
import DesignSystem
import UIKit

// Swiping between the main tabs (#2821, `-tab-swipe`): the shell side of the
// contract. A root declares only which way it can be left
// (`TabSwitchParticipant`); the shell, which owns the bar, links it to the
// previous and the next tab — member: Home · Messages · Profile; guest:
// Home · Settings — and drives the switch (`TabSwitchTransition`).

extension ShellTabBarController: TabSwitching {
    func tabSwitch(from root: UIViewController, end: PagerEnd) -> (any PagerEndPullTarget)? {
        guard TabSwitchFlag.isOn, tabSwitchUnderWay == nil, presentedViewController == nil,
              let selected = selectedTab, let stack = selected.viewController,
              Self.root(of: stack) === root
        else { return nil }
        let neighbour = TabNeighbours.neighbour(of: selected, end: end, order: tabs) { tab in
            tab.viewController.map { !Self.exits(of: $0).isEmpty } ?? false
        }
        let transition = TabSwitchTransition(
            host: view, tabBar: tabBar, current: stack.view, neighbour: neighbour?.viewController,
            commit: { [weak self] in
                guard let self, let neighbour, tabs.contains(neighbour) else { return }
                selectedTab = neighbour
                // As a tap on the bar: the shell reconciles the bar and its
                // overlays in `didSelect`, which a programmatic selection skips.
                if let shown = selectedViewController {
                    delegate?.tabBarController?(self, didSelect: shown)
                }
            },
            finish: { [weak self] in self?.tabSwitchUnderWay = nil }
        )
        tabSwitchUnderWay = transition
        return transition
    }

    /// A tab's root when it shows alone: its stack's only screen. A pushed
    /// screen above it keeps its back swipe and takes no part.
    private static func root(of controller: UIViewController) -> UIViewController? {
        guard let stack = controller as? UINavigationController else { return controller }
        return stack.viewControllers.count == 1 ? stack.viewControllers.first : nil
    }

    /// The ways a tab's root can be left; none takes no part (a guest's
    /// Settings): the tab bar only. A tab with a screen pushed on its root
    /// still takes part as a neighbour: the swipe lands on what it shows, as
    /// a tap on the bar does.
    private static func exits(of controller: UIViewController) -> Set<PagerEnd> {
        let first = (controller as? UINavigationController)?.viewControllers.first ?? controller
        return (first as? any TabSwitchParticipant)?.tabSwitchExits ?? []
    }
}
