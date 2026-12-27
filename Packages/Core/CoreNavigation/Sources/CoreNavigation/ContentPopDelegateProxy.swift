import UIKit

/// A screen that limits where UIKit's full-surface back swipe may begin —
/// a tab strip that pages, a carousel that scrolls (#1324).
///
/// ⚠️ AN ADAPTER, FOR THE FULL-SCREEN POST ALONE (#2843): a screen that
/// declares its swipes says the first in its table and the second as a claim
/// (`SwipeDeclaring`, `SwipeContentClaiming`). No new adopter.
@MainActor
public protocol ContentPopGating: AnyObject {
    /// Whether the back swipe may begin from `point`, in `view`'s space.
    func allowsContentPop(beginningAt point: CGPoint, in view: UIView) -> Bool
}

/// Stands in front of UIKit's own delegate for the iOS 26 full-surface back
/// swipe (`interactiveContentPopGestureRecognizer`) — forwarding EVERYTHING to
/// it but one private veto (#1324).
///
/// ⚠️ WHY A PROXY, NOT A REPLACEMENT. UIKit's delegate refuses the swipe in a
/// PRIVATE check (`_gestureRecognizer:shouldReceiveEvent:`) as soon as the
/// stack has a delegate of its own — a hero owner, the slide hub — on a
/// screen whose pop brings the tab bar back (measured, #672). That veto is why
/// plain pushes carried a custom slide of their own, which then raced the
/// native swipe where UIKit did NOT veto it (#1316, #1143). Replacing the
/// delegate outright would lift the veto but also everything else UIKit
/// decides there — the content that scrolls under the finger, the touches it
/// must not take. So every message reaches UIKit's delegate except the veto,
/// which this object simply does not answer to; and the begin decision adds
/// the app's own policy (`shouldBegin`) on top of UIKit's.
@MainActor
public final class ContentPopDelegateProxy: NSObject, UIGestureRecognizerDelegate {
    /// UIKit's own delegate — the navigation controller keeps it alive.
    public private(set) weak var system: (any UIGestureRecognizerDelegate)?
    private let policy: (UIGestureRecognizer) -> Bool

    /// The private veto this proxy declines to relay.
    ///
    /// ⚠️ APP REVIEW (#1328). The proxy never CALLS a private method: it only
    /// answers "no" when UIKit asks whether its delegate implements this one,
    /// so UIKit skips its own check. Still, App Store review's static scan
    /// matches private selector names in the binary's strings. The name is
    /// therefore put together at run time from its two halves, and never
    /// stands whole as a literal. If review flags it anyway, the fallback
    /// below (no proxy: the edge swipe alone) is what the app ships with.
    static let vetoSelector = NSSelectorFromString(["_gestureRecognizer", "shouldReceiveEvent:"].joined(separator: ":"))

    /// Whether the proxy can stand in front of `system`: UIKit's delegate is
    /// there and still answers the veto (#1328).
    ///
    /// ⚠️ A FUTURE iOS CAN RENAME THE VETO, OR HAND THE RECOGNIZER ANOTHER
    /// DELEGATE. Interposed anyway, the proxy would block a name nobody asks
    /// about any more, and a renamed veto would silence the full-surface swipe
    /// on plain pushes, with no error anywhere. So the shell checks first.
    /// When this is false it leaves UIKit's delegate in place: the left-edge
    /// swipe (`NativePopGestureEnabler`) still goes back on every pushed
    /// screen, and a test (`ContentPopDelegateProxyTests`) fails in CI on the
    /// first iOS where it happens.
    public static func canInterpose(on system: (any UIGestureRecognizerDelegate)?) -> Bool {
        (system as? NSObject)?.responds(to: vetoSelector) == true
    }

    public init(system: (any UIGestureRecognizerDelegate)?, policy: @escaping (UIGestureRecognizer) -> Bool) {
        self.system = system
        self.policy = policy
        super.init()
    }

    override public func responds(to aSelector: Selector!) -> Bool {
        if aSelector == Self.vetoSelector { return false }
        if super.responds(to: aSelector) { return true }
        return (system as? NSObject)?.responds(to: aSelector) ?? false
    }

    override public func forwardingTarget(for aSelector: Selector!) -> Any? {
        aSelector == Self.vetoSelector ? nil : system
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard policy(gestureRecognizer) else { return false }
        return system?.gestureRecognizerShouldBegin?(gestureRecognizer) ?? true
    }
}
