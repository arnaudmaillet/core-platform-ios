import CoreNavigation
import DesignSystem
import ObjectiveC
import UIKit

/// Keeps the native edge-swipe-to-pop alive on a stack whose delegate slot is
/// sometimes occupied by a custom transition owner (`InteractiveSlideDismissal`,
/// `ZoomTransitionController` — the map's pin flight and the For You grid's).
///
/// UIKit's built-in gesture delegate quietly refuses to *begin* the native
/// interactive pop while the navigation controller's delegate implements the
/// transition callbacks — even for pops that delegate answers `nil` (native)
/// for. Verified in-sim with synthesized edge drags: a profile pushed above
/// the feed would not budge, while the same profile on a bare stack popped
/// natively. Taking the recognizer's delegate slot bypasses that veto; the
/// begin decision below re-implements the safety UIKit's own delegate
/// provided (never at a root, never mid-transition, honor explicit back
/// suppression) plus this app's one exclusion: snap surfaces own their
/// dismissal gestures and must never race a competing edge pop.
///
/// One enabler per tab stack, installed by `MainTabCoordinator` (the owner's
/// decision 3, #2842: one back policy on every stack), each retained for the
/// stack's lifetime — the policy is
/// evaluated per swipe, so no install/uninstall choreography is needed
/// around pushes. A sheet's stack takes it with
/// `UINavigationController.adoptBackPolicy(rootPlace:)` (#2843): here, not in
/// App, so the feature that builds the sheet can.
///
/// ⚠️ ON THE SWIPE CONTRACT (#2842, design doc 0018): both pops begin only
/// when the resolver names `back` and UIKit carries it (`NativePopGate`), the
/// stack being the top screen's container. `NativePopPolicy` stays the input
/// it was: whether back is available now, and who carries it.
@MainActor
public final class NativePopGestureEnabler: NSObject {
    private weak var navigationController: UINavigationController?
    /// Where the stack's root stands: a tab root, a sheet.
    private let rootPlace: SwipeContext.Place

    public init(taking navigationController: UINavigationController, rootPlace: SwipeContext.Place = .tabRoot) {
        self.navigationController = navigationController
        self.rootPlace = rootPlace
        super.init()
        // The recognizer is created in the nav's viewDidLoad; force the load
        // so installation at shell start() can't silently no-op on a tab
        // whose view hasn't displayed yet.
        navigationController.loadViewIfNeeded()
        navigationController.interactivePopGestureRecognizer?.delegate = self
        // ⚠️ AND THE FULL-SURFACE ONE, THROUGH A PROXY (#1324): UIKit's own
        // delegate vetoes it whenever the stack has a delegate, which left
        // plain pushes (a profile) carrying a custom slide that raced it. The
        // proxy relays everything but that veto and adds the same policy as
        // the edge's, plus the screen's own claims (`NativePopGate`).
        if #available(iOS 26.0, *), let content = navigationController.interactiveContentPopGestureRecognizer {
            // ⚠️ ONLY IN FRONT OF THE DELEGATE IT WAS BUILT FOR (#1328): when
            // UIKit's delegate is missing, or no longer answers the veto, it
            // stays in place and the back swipe is the edge's alone.
            guard ContentPopDelegateProxy.canInterpose(on: content.delegate) else {
                #if DEBUG
                let found = content.delegate.map { String(describing: type(of: $0)) } ?? "nil"
                print("[content-pop] UIKit's delegate (\(found)) does not answer the veto: left in place, back swipe from the edge only")
                #endif
                return
            }
            let proxy = ContentPopDelegateProxy(system: content.delegate) { [weak self] recognizer in
                self?.contentPopShouldBegin(recognizer) ?? false
            }
            content.delegate = proxy
            contentPopProxy = proxy
        }
    }

    /// Held here: a recognizer's delegate is weak.
    private var contentPopProxy: ContentPopDelegateProxy?

    /// The full-surface pop: the stack's back, the screen's table and its
    /// claims at the touch's origin.
    private func contentPopShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard case let (top, context)? = topAndContext() else { return false }
        return NativePopGate.contentPopBegins(on: top, at: recognizer.location(in: top.view), context: context)
    }

    /// The top screen and the stack's context for it.
    private func topAndContext() -> (UIViewController, SwipeContext)? {
        guard let nav = navigationController, let top = nav.topViewController else { return nil }
        let context = NativePopGate.context(isAtRoot: nav.viewControllers.count <= 1, rootPlace: rootPlace) {
            NativePopPolicy.backAnswer(
                isTransitioning: nav.transitionCoordinator != nil,
                hidesBackButton: top.navigationItem.hidesBackButton,
                ownsInteractiveDismissal: (top as? any ZoomTransitionDestination)?.zoomOwnsInteractiveDismissal,
                hasCustomLeadingItem: top.navigationItem.leftBarButtonItem != nil,
                leadingItemsSupplementBackButton: top.navigationItem.leftItemsSupplementBackButton,
                declaredLeaving: (top as? any StackScreen)?.leaving
            )
        }
        return (top, context)
    }
}

extension NativePopGestureEnabler: UIGestureRecognizerDelegate {
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard case let (top, context)? = topAndContext() else { return false }
        let table = NativePopGate.table(of: top, at: gestureRecognizer.location(in: top.view), place: context.place)
        return NativePopGate.edgePopBegins(screen: table, context: context)
    }
}

public extension UINavigationController {
    /// ONE BACK POLICY ON EVERY STACK (the owner's decision 3): this stack's
    /// two pops go through the enabler, which it keeps. Idempotent. For a
    /// stack built inside a sheet; the tab stacks' owner holds theirs itself.
    /// ⚠️ It loads the stack's view: a sheet whose detents measure its root
    /// calls it once it is up.
    func adoptBackPolicy(rootPlace: SwipeContext.Place) {
        guard objc_getAssociatedObject(self, &backPolicyKey) == nil else { return }
        objc_setAssociatedObject(
            self, &backPolicyKey, NativePopGestureEnabler(taking: self, rootPlace: rootPlace),
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
    }
}

@MainActor private var backPolicyKey: UInt8 = 0
