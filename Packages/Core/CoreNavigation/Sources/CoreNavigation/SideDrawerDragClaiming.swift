import UIKit

/// A drawer screen whose own horizontal drags beat the drawer's drag back
/// (#2730): a list row's swipe action (the notifications' Clear). The drag
/// back (`closePan`) wins every other horizontal drag in the drawer; a touch
/// that lands where the screen claims the drag is left to the screen, and
/// the drawer still closes from the sliver, a tap on it, or a drag anywhere
/// else.
@MainActor
public protocol SideDrawerDragClaiming: AnyObject {
    /// Whether a horizontal drag starting at `point`, in `space`'s
    /// coordinates, is the screen's own — false outside its rows.
    func claimsHorizontalDrag(at point: CGPoint, in space: UIView) -> Bool
}

extension SideDrawerContainerViewController {
    /// Whether the drag back leaves a touch at `point` (in the container's
    /// view) to the drawer's screen on show, which claims it.
    func closePanLeavesDrag(at point: CGPoint) -> Bool {
        drawerViewController.shownDragClaimer?.claimsHorizontalDrag(at: point, in: view) == true
    }
}

extension UIViewController {
    /// The screen on show that claims drags: itself, a navigation stack's
    /// top, or the first child that does.
    fileprivate var shownDragClaimer: SideDrawerDragClaiming? {
        if let claimer = self as? SideDrawerDragClaiming { return claimer }
        if let stack = self as? UINavigationController { return stack.topViewController?.shownDragClaimer }
        return children.lazy.compactMap(\.shownDragClaimer).first
    }
}
