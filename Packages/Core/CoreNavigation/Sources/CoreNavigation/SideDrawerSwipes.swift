import UIKit

// The drawer's drag back on the swipe contract (#2842, design doc 0018): the
// drawer is the container of the screen it shows, and its `closePan` begins
// only when the resolver names `close`.

extension SideDrawerContainerViewController {
    /// Whether the drag back leaves a touch at `point` (in the container's
    /// view) to the drawer's screen on show, which claims a horizontal drag
    /// there (#2730: a row's swipe action). Asked when the touch lands,
    /// before its direction is known, so the row's swipe never waits.
    func closePanLeavesDrag(at point: CGPoint) -> Bool {
        guard let claimer = drawerViewController.shownSwipeScreen as? any SwipeContentClaiming else { return false }
        return claimer.claimsSwipe(.leftward, at: point, in: view)
            || claimer.claimsSwipe(.rightward, at: point, in: view)
    }

    /// The resolution for a drag that began at `origin` (in the container's
    /// view) at `velocity`, or nil with no direction yet. On the sliver
    /// nothing is read but the drawer; in the drawer, the screen it shows
    /// adds its claims and its table.
    func closeResolution(origin: CGPoint, velocity: CGPoint) -> SwipeResolution? {
        guard let slot = SwipeSlot.classify(
            origin: origin, velocity: velocity, bounds: view.bounds,
            layoutDirection: view.effectiveUserInterfaceLayoutDirection
        ) else { return nil }
        let inDrawer = origin.x < drawerWidth
        let shown = inDrawer ? drawerViewController.shownSwipeScreen : nil
        let claimer = shown as? any SwipeContentClaiming
        let content: SwipeContent = claimer?.claimsSwipe(slot, at: origin, in: view) == true ? .owns : .none
        let table = (shown as? any SwipeDeclaring).flatMap { declaring in
            shown?.viewIfLoaded.map { declaring.swipeTable(at: view.convert(origin, to: $0)) }
        } ?? SwipeTable()
        let stackDepth = (drawerViewController as? UINavigationController)?.viewControllers.count ?? 1
        let context = Self.closeContext(slot: slot, showsPushedScreen: inDrawer && stackDepth > 1)
        let resolution = SwipeResolver.resolve(slot, content: content, screen: table, context: context)
        SwipeTrace.log("drawer close", slot: slot, resolution: resolution)
        return resolution
    }

    /// The containers' answer in the drawer. Pure, for tests.
    ///
    /// Two containers nest there once a screen is pushed on the drawer's own
    /// stack (nothing is, today): the stack answers → with back, as on every
    /// stack (the owner's decision 3, `NativePopGestureEnabler` installed on
    /// it), and the drawer answers the rest with close. Otherwise ← and →
    /// close the drawer; the rightward overshoot is the drag back's own
    /// rubber band past open, as before.
    static func closeContext(slot: SwipeSlot, showsPushedScreen: Bool) -> SwipeContext {
        if showsPushedScreen, slot.interior == .rightward {
            return SwipeContext(place: .pushed, back: .available(.native))
        }
        return SwipeContext(place: .drawer)
    }
}

extension UIViewController {
    /// The screen on show: itself, a navigation stack's top, or the first
    /// child that declares its swipes or claims some.
    fileprivate var shownSwipeScreen: UIViewController? {
        if let stack = self as? UINavigationController { return stack.topViewController?.shownSwipeScreen }
        if self is any SwipeContentClaiming || self is any SwipeDeclaring { return self }
        return children.lazy.compactMap(\.shownSwipeScreen).first
    }
}
