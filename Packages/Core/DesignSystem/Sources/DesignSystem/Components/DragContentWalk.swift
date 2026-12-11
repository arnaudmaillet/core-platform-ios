import UIKit

/// WHAT THE CONTENT UNDER A TOUCH DOES WITH A DRAG HEADING ONE WAY, found by
/// ONE hit-test walk.
///
/// Two callers ask it, and they must never disagree:
/// - the tab pager's yield (`HorizontalPagerScrollView.shouldYield`), which
///   gives a drag away to the content it starts on;
/// - the swipe contract's content input (CoreNavigation's
///   `SwipeContent.probe`, design doc 0018), which ranks that content against
///   the screen's edges and the container.
///
/// One walk for both (ADR 0007, one implementation per concept): a second
/// copy is a band where the pager believes the content has the drag
/// and the resolver believes nobody does.
public enum DragContentWalk {
    /// How the content holds the drag.
    public enum Hold: Sendable, Equatable {
        /// It drags without scrolling, or declares the drag its own
        /// (`HorizontalDragOwning`, `HorizontalDragClaiming`): a slider, a
        /// crop surface, a scrub. It keeps even a screen's edge.
        case owns
        /// It scrolls that way and has travel left: a carousel off its end, a
        /// pager page, a list not at its top. A screen's edge beats it.
        case scrolls
    }

    /// The axis a drag is asked about.
    public enum Axis: Sendable, Equatable {
        case horizontal
        case vertical
    }

    /// The hold of the first view, from `view` up to `container` (excluded),
    /// that holds a drag heading the way `velocity` says along `axis` — nil
    /// when none does.
    ///
    /// Horizontal: a view that declares it owns drags, or claims this one
    /// (itself or its controller), owns it; a scroll view with horizontal
    /// travel that way scrolls it. Vertical: a scroll view with vertical
    /// travel that way scrolls it. No vertical declaration exists, so no
    /// vertical drag is owned here: a screen claims one through the
    /// contract instead.
    ///
    /// ⚠️ THE DECLARED CASE IS UNCONDITIONAL, and must stay so: a control that
    /// scrubs with a pan recognizer rather than by scrolling has no content
    /// size and no offset to interrogate, so there is no direction in which it
    /// can be shown to have "nothing left". Asking it the travel question would
    /// answer from a `contentOffset` of zero it never moves, and silently take
    /// every rightward drag away from it.
    ///
    /// The travel test matters twice over. A vertical list is a scroll view on
    /// this path too, and its content is exactly as wide as it is: without a
    /// width test every horizontal drag in a list would be the list's. And a
    /// carousel parked against one of its ends is that same case, in one
    /// direction only.
    ///
    /// - Parameter velocity: the drag's, in any space that is not rotated
    ///   against `view`'s. Only the sign on `axis` is read; zero there means
    ///   "direction unknown" and asks whether there is anywhere to go at all.
    @MainActor
    public static func hold(
        under view: UIView, within container: UIView, velocity: CGPoint, axis: Axis = .horizontal
    ) -> Hold? {
        var node: UIView? = view
        while let current = node, current !== container {
            if let hold = Self.hold(of: current, velocity: velocity, axis: axis) { return hold }
            node = current.superview
        }
        return nil
    }

    /// One view's own hold, without its ancestors.
    @MainActor
    private static func hold(of view: UIView, velocity: CGPoint, axis: Axis) -> Hold? {
        switch axis {
        case .horizontal:
            if view is HorizontalDragOwning { return .owns }
            if claims(view, velocity: velocity) { return .owns }
            if let scrollView = view as? UIScrollView, hasTravel(scrollView, towardsVelocityX: velocity.x) {
                return .scrolls
            }
            return nil
        case .vertical:
            if let scrollView = view as? UIScrollView, hasTravel(scrollView, towardsVelocityY: velocity.y) {
                return .scrolls
            }
            return nil
        }
    }

    /// Whether `view`, or the controller whose view it is, claims the drag.
    @MainActor
    private static func claims(_ view: UIView, velocity: CGPoint) -> Bool {
        if let claimer = view as? HorizontalDragClaiming, claimer.claimsHorizontalDrag(velocity: velocity) {
            return true
        }
        if let owner = view.next as? UIViewController, owner.viewIfLoaded === view,
           let claimer = owner as? HorizontalDragClaiming, claimer.claimsHorizontalDrag(velocity: velocity) {
            return true
        }
        return false
    }

    /// The slack every travel test allows, so a sub-point offset left behind by
    /// a snap does not read as somewhere to go.
    private static let travelSlack: CGFloat = 0.5

    /// Whether `scrollView` can still move horizontally under a finger pushing
    /// it at `velocityX`.
    ///
    /// ⚠️ The signs run opposite, which is the easy thing to get backwards: a
    /// RIGHTWARD finger (`velocityX > 0`) drags the content back towards its
    /// start, so it needs offset BEHIND the current one; a leftward finger needs
    /// room before the maximum.
    ///
    /// Zero is "direction unknown" and answers the older, weaker question — is
    /// there anywhere to go at all.
    @MainActor
    static func hasTravel(_ scrollView: UIScrollView, towardsVelocityX velocityX: CGFloat) -> Bool {
        let maximum = scrollView.contentSize.width - scrollView.bounds.width
        guard maximum > travelSlack else { return false }
        let offset = scrollView.contentOffset.x
        if velocityX > 0 { return offset > travelSlack }
        if velocityX < 0 { return offset < maximum - travelSlack }
        return true
    }

    /// The vertical twin: whether `scrollView` can still move vertically under
    /// a finger pushing it at `velocityY`. A DOWNWARD finger (`velocityY > 0`)
    /// needs offset above the top; an upward one needs room before the bottom.
    ///
    /// ⚠️ MEASURED WITH THE ADJUSTED INSETS, unlike the horizontal test: a list
    /// rests at `-adjustedContentInset.top` under a bar, not at zero, and a
    /// list at its top must read as having nowhere to go downward — that is
    /// where a pull to refresh lives.
    @MainActor
    static func hasTravel(_ scrollView: UIScrollView, towardsVelocityY velocityY: CGFloat) -> Bool {
        let insets = scrollView.adjustedContentInset
        let top = -insets.top
        let bottom = scrollView.contentSize.height + insets.bottom - scrollView.bounds.height
        guard bottom - top > travelSlack else { return false }
        let offset = scrollView.contentOffset.y
        if velocityY > 0 { return offset > top + travelSlack }
        if velocityY < 0 { return offset < bottom - travelSlack }
        return true
    }
}
