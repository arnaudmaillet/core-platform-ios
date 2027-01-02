import DesignSystem
import UIKit

// A pushed screen with tabs, on the swipe contract (#2843, design doc 0018):
// a profile, its relations, the lists behind a hero header's counters. What
// each of them used to write for itself: when → pages back rather than leaves,
// how the pager's pan waits for the stack's back swipes, and how a finger on
// the tab strip keeps both off.

public extension SwipeAnswer {
    /// → on a pushed screen with tabs (`PagedScreenDismissalPolicy`): the
    /// previous tab while one stands to the left. On the first tab, it passes
    /// through and the stack's back answers, from anywhere on the surface.
    ///
    /// ⚠️ FOR A PUSHED SCREEN ONLY. A tab root's pager hands its end to the
    /// shell mid-drag, while its active tab may still be a later one: a page
    /// declared there would refuse the tab beside.
    ///
    /// - Parameter titles: the strip's, in order. The previous tab's button is
    ///   the way there without the gesture.
    static func previousTab(before index: Int, titles: [String]) -> SwipeAnswer {
        guard !PagedScreenDismissalPolicy.allowsFullWidthDismissal(activeIndex: index, isPushed: true) else {
            return .passThrough
        }
        let title = titles.indices.contains(index - 1) ? titles[index - 1] : "Previous tab"
        return .action(SwipeAction(.page(.previous), equivalent: .control(title)))
    }
}

/// ⚠️ A SCREEN'S PAGER WAITS FOR ITS STACK'S BACK SWIPES (#1300, #1324).
/// Left simultaneous, a rightward drag on the first tab began the pager's pan,
/// which can only bounce there, and the screen stayed. The edge pop fails at
/// once off its edge; the full-surface one declines past the first tab
/// (`NativePopGate`), and the pager pages there.
///
/// Held by the screen, asked on each appearance: the stack is not known at
/// `viewDidLoad`, and a failure requirement is set once.
@MainActor
public final class PagerBackSwipeOrder {
    private var isSet = false

    public init() {}

    /// Makes `pan` wait for the back swipes of `stack`, once.
    public func apply(to pan: UIPanGestureRecognizer, in stack: UINavigationController?) {
        guard !isSet, let stack else { return }
        isSet = true
        for pop in NativePopSubordination.nativePops(of: stack) { pan.require(toFail: pop) }
    }
}

/// ⚠️ A FINGER ON THE TAB STRIP IS THE STRIP'S (`SelectorTouchProbe`): every
/// pan on the stack's container is off for the length of the touch, each
/// restored to what it was, and only while the screen is on top.
///
/// THE STACK HAS TWO BACK-SWIPE RECOGNISERS, and gating
/// `interactivePopGestureRecognizer` alone left the screen anyway (audited on
/// the search results screen). So all of them, rather than one by name.
@MainActor
public final class StackSwipePause {
    private var paused: [(UIGestureRecognizer, Bool)] = []

    public init() {}

    #if DEBUG
    /// Internal for tests: how many pans are off now.
    public var debugPausedCount: Int { paused.count }
    #endif

    /// The pans off, while `screen` is its stack's top. A second call before
    /// `end()` changes nothing.
    public func begin(for screen: UIViewController) {
        guard paused.isEmpty, let stack = screen.navigationController, stack.topViewController === screen,
              let host = stack.view else { return }
        let pans = (host.gestureRecognizers ?? []).filter { $0 is UIPanGestureRecognizer }
        paused = pans.map { ($0, $0.isEnabled) }
        for pan in pans { pan.isEnabled = false }
    }

    /// Each as it was. The touch ended, or the screen is leaving.
    public func end() {
        for (pan, wasEnabled) in paused { pan.isEnabled = wasEnabled }
        paused = []
    }

    /// `begin(for:)` or `end()`: a strip's touch, as its probe reports it.
    public func set(isTouching: Bool, on screen: UIViewController) {
        if isTouching { begin(for: screen) } else { end() }
    }
}
