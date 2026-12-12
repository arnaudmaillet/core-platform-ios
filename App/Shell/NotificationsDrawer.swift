import CoreModels
import CoreNavigation
import DesignSystem
import UIKit

/// Notifications as a LEFT DRAWER behind the whole shell — the tab bar
/// controller slides right to reveal them, the way the Claude and ChatGPT iOS
/// apps reveal their sidebar. It replaced a push onto the selected tab's stack.
///
/// The mechanics are CoreNavigation's `SideDrawerContainerViewController` (see
/// its header for why a custom container: UIKit has no sidebar that shows on
/// an iPhone). This object is the shell's half: what goes in the drawer, WHEN
/// the edge may open it.
///
/// ## How a finger opens it
///
/// ⚠️ IT DOESN'T: THE BELL IS THE ONLY WAY IN (#2821, the owner 2026-12-10).
/// It was "page −1" of the tab roots' pagers (#1739); the pagers' ends now
/// switch between the main tabs, and no swipe opens the drawer — a rule of
/// the swipe grammar since #2842 (the owner's decision 11), and the
/// container has no opening swipe any more. Its closing gestures are
/// unchanged.
///
/// The bell opens it only on a tab ROOT at rest:
/// - on a pushed screen the bell is not there: the drawer belongs to the tab
///   roots;
/// - with anything presented over the shell (a sheet, the composer, a
///   wallet), the drawer is covered and must not open under it;
/// - mid-push, mid-pop or mid tab switch, nothing may start.
///
/// The bell stands only on those same roots, so the button and its gate agree
/// on where notifications are reachable.
@MainActor
final class NotificationsDrawer {
    let container: SideDrawerContainerViewController
    private unowned let tabBarController: UITabBarController
    /// The drawer's stack keeps the one back policy of every stack (#2842,
    /// the owner's decision 3): nothing is pushed on it today. Installed at
    /// the first open, never before: the drawer's views load when it is
    /// first revealed, not at launch.
    private var popGestureEnabler: NativePopGestureEnabler?

    /// - Parameters:
    ///   - list: the notifications screen. Wrapped in its own navigation
    ///     controller here, for its large title; routes it emits go through
    ///     the router onto the TAB stacks, never onto this one.
    init(tabBarController: UITabBarController, list: UIViewController) {
        self.tabBarController = tabBarController
        let navigation = ArbitratedNavigationController(rootViewController: list)
        navigation.navigationBar.prefersLargeTitles = true
        // The blur at the foot of the screen the tab stacks wear (#1002),
        // on the drawer's own stack too (#1576): over its screens, under its
        // bars and its toolbar, at the drawer's width — once, so a screen
        // pushed in the drawer wears it as well.
        BottomEdgeBlurView.install(in: navigation)
        container = SideDrawerContainerViewController(main: tabBarController, drawer: navigation)
        container.dimmingAccessibilityLabel = "Close notifications"
        // The screen it slides aside is still on screen but not watched: its
        // media pauses (#1703, the owner: the feed played on behind it).
        container.onDidOpen = { [weak self] in
            self?.installPopGestureIfNeeded()
            self?.onSetAsideChange?(true)
        }
        container.onDidClose = { [weak self] in self?.onSetAsideChange?(false) }
        // And as it moves (#1914): the clip fades with the share of the
        // screen left showing, and pauses at half — the rule of every screen
        // that covers another.
        container.onMainShareChange = { [weak self] share in self?.onMainShareChange?(share) }
    }

    var isOpen: Bool { container.isOpen }

    private func installPopGestureIfNeeded() {
        guard popGestureEnabler == nil,
              let stack = container.drawerViewController as? UINavigationController else { return }
        popGestureEnabler = NativePopGestureEnabler(taking: stack, rootPlace: .drawer)
    }

    /// The main screen was set aside (true: the drawer is opening or open) or
    /// brought back (false: closed).
    var onSetAsideChange: ((Bool) -> Void)?
    /// The share of the main screen still showing, 0…1, frame by frame.
    var onMainShareChange: ((CGFloat) -> Void)?

    #if DEBUG
    /// How many foot blurs the drawer's stack carries — one (#1576). QA.
    var debugBottomBlurCount: Int {
        (container.drawerViewController as? UINavigationController)?.viewIfLoaded?.subviews
            .filter { $0 is BottomEdgeBlurView }.count ?? 0
    }
    #endif

    /// The bell's action.
    func open() {
        guard edgeBelongsToDrawer else { return }
        // The media fades and pauses with the slide (`onMainShareChange`,
        // #1914), no longer at the tap.
        container.open(animated: true)
    }

    func close(completion: (() -> Void)? = nil) {
        container.close(animated: true, completion: completion)
    }

    /// True on a tab root at rest with nothing over it. See the type's header.
    var edgeBelongsToDrawer: Bool {
        guard tabBarController.presentedViewController == nil,
              tabBarController.transitionCoordinator == nil,
              let stack = tabBarController.selectedViewController as? UINavigationController,
              stack.viewControllers.count == 1,
              stack.transitionCoordinator == nil else { return false }
        return true
    }
}
