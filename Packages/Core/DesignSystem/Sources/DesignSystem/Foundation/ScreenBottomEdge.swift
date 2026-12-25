import UIKit

/// How far up a screen's bottom edge — the blur at its foot,
/// `BottomEdgeBlurView` — reaches (#2947, the owner 2026-12-15). A screen
/// declares it beside its ground (`GroundedScreen`) and its top edge
/// (`applyTopEdge(for:)`); the stack it joins applies it
/// (`ChevronBackNavigationController`), alongside the push and the pop.
@MainActor
public enum ScreenBottomEdge {
    /// The status band's height, mirrored at the foot (#1002): 62 pt on an
    /// iPhone with a Dynamic Island. Every screen's default.
    case standard
    /// Behind `view`: from the screen's foot to `margin` above the view's
    /// top. The band tracks the view's frame — it moves, folds, fades and
    /// hides with it — rather than a height in points that drifts when the
    /// view moves. What must read on the blur (the map row's first names,
    /// #2947) sits in the view, which stays sharp over it.
    case behind(UIView, margin: CGFloat)
    /// The screen's own bar stands at the foot and wears its edge
    /// (`SoftBottomEdge`), UNDER the bar. The stack's band lies over the
    /// screens, bar included: it blurred the lower third of a conversation's
    /// writing row (the owner's capture, 2026-12-26, #3160). It goes.
    case underOwnBar

    /// Whether this is the default: what `BottomEdgeGuardTests` lists the
    /// exceptions to.
    public var isStandard: Bool {
        if case .standard = self { return true }
        return false
    }
}

/// A screen stating how far up its bottom edge reaches (#2947). A screen
/// that states nothing is `.standard`; `BottomEdgeGuardTests` (RepoGuards)
/// lists every screen that states something else, with its reason.
///
/// ⚠️ A SCREEN NEVER INSTALLS OR MOVES A BAND ITSELF. The stack reads the
/// declaration of its screen on top as it pushes, pops, is re-set and
/// appears (`BottomEdgeBlurView.follow(_:alongside:)`).
@MainActor
public protocol BottomEdgeDeclaring: UIViewController {
    var bottomEdge: ScreenBottomEdge { get }
}

public extension UIViewController {
    /// What this screen declares (`BottomEdgeDeclaring`), or `.standard`.
    var declaredBottomEdge: ScreenBottomEdge {
        (self as? BottomEdgeDeclaring)?.bottomEdge ?? .standard
    }

    /// What this screen declares has changed while it is up (a bar came to its
    /// foot, or left it): its stack reads it again.
    func setNeedsBottomEdgeUpdate() {
        guard let stack = navigationController, stack.topViewController === self else { return }
        BottomEdgeBlurView.installed(in: stack)?.follow(self, alongside: stack.transitionCoordinator)
    }
}

/// An edge band's strength (its effect's opacity, 0…1) taken to `target`:
/// alongside `coordinator`'s transition when it is animated — an
/// interactive pop's finger drives it, and it goes back to `current` if the
/// transition is cancelled — at once otherwise. The one rule both edges
/// follow (`StatusBarBlurView`, #2827; `BottomEdgeBlurView`, #2947).
@MainActor
func followEdgeStrength(
    from current: CGFloat, to target: CGFloat,
    alongside coordinator: UIViewControllerTransitionCoordinator?,
    set: @escaping @MainActor (CGFloat) -> Void
) {
    let target = min(max(target, 0), 1)
    guard target != current else { return }
    guard let coordinator, coordinator.isAnimated else {
        set(target)
        return
    }
    coordinator.animate(
        alongsideTransition: { _ in set(target) },
        completion: { context in
            if context.isCancelled { set(current) }
        }
    )
}
