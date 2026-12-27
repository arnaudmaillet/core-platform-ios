import CoreNavigation
import DesignSystem
import UIKit

// Swiping between the main tabs (#2821, always on since #2943): the shell
// side of the contract, the tab roots' container (#2842, design doc 0018). A
// root declares its swipes (`SwipeDeclaring`); the shell, which owns the bar,
// says whether the switch is available and which way a tab stands — member:
// Home · Messages · Profile; guest: Home · Settings, which joins since 0018
// Q5 — and drives the switch (`TabSwitchTransition`). With no tab that way it
// answers nothing, and the root's content rubber-bands as it does past any
// other end (0018 Q4).

extension ShellTabBarController: TabSwitching {
    func tabSwitchContext(for root: UIViewController) -> SwipeContext {
        guard let selected = shownTab(of: root) else { return SwipeContext(place: .tabRoot) }
        let steps = TabNeighbours.steps(of: selected, order: tabs) { tab in
            tab.viewController.map(Self.participates) ?? false
        }
        return SwipeContext(place: .tabRoot, tabSwitch: .available(neighbours: steps))
    }

    func tabSwitch(from root: UIViewController, end: PagerEnd) -> (any PagerEndPullTarget)? {
        guard let selected = shownTab(of: root), let stack = selected.viewController,
              let neighbour = TabNeighbours.neighbour(of: selected, end: end, order: tabs, participates: { tab in
                  tab.viewController.map(Self.participates) ?? false
              })
        else { return nil }
        let transition = TabSwitchTransition(
            host: view, tabBar: tabBar, current: stack.view, neighbour: neighbour.viewController,
            commit: { [weak self] in
                guard let self, tabs.contains(neighbour) else { return }
                onTabSwiped?(neighbour)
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

    /// The selected tab, when the switch is available from `root`: nothing
    /// presented, no switch under way, and `root` its tab's shown root.
    private func shownTab(of root: UIViewController) -> UITab? {
        guard tabSwitchUnderWay == nil, presentedViewController == nil,
              let selected = selectedTab, let stack = selected.viewController,
              Self.root(of: stack) === root
        else { return nil }
        return selected
    }

    /// A tab's root when it shows alone: its stack's only screen. A pushed
    /// screen above it keeps its back swipe and takes no part.
    private static func root(of controller: UIViewController) -> UIViewController? {
        guard let stack = controller as? UINavigationController else { return controller }
        return stack.viewControllers.count == 1 ? stack.viewControllers.first : nil
    }

    /// Whether a tab takes part as a neighbour: its root declares its swipes.
    /// A tab with a screen pushed on its root still does: the swipe lands on
    /// what it shows, as a tap on the bar does.
    private static func participates(_ controller: UIViewController) -> Bool {
        let first = (controller as? UINavigationController)?.viewControllers.first ?? controller
        return TabSwitchRoots.participates(first)
    }
}
