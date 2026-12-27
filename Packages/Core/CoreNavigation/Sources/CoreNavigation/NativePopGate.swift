import DesignSystem
import UIKit

// UIKit's two back swipes on the swipe contract (#2842, design doc 0018):
// deferred to, never rebuilt. The delegates we already hold
// (`NativePopGestureEnabler`, `ContentPopDelegateProxy`) let each begin only
// when the resolver names `back` AND UIKit carries it — a screen that closes
// with its own gesture (`.ownGesture`, a hero) carries its back itself.

public extension NativePopPolicy {
    /// A pushed screen's back, for the contract: available and carried by
    /// UIKit exactly when `shouldBegin` would begin the pop; carried by the
    /// screen's own close for an `.ownGesture` screen or a hero destination
    /// that owns its dismissal; held otherwise, with the reason.
    static func backAnswer(
        isTransitioning: Bool,
        hidesBackButton: Bool,
        ownsInteractiveDismissal: Bool?,
        hasCustomLeadingItem: Bool,
        leadingItemsSupplementBackButton: Bool,
        declaredLeaving: ScreenLeaving?
    ) -> SwipeContext.BackAnswer {
        if shouldBegin(
            isAtRoot: false, isTransitioning: isTransitioning, hidesBackButton: hidesBackButton,
            ownsInteractiveDismissal: ownsInteractiveDismissal, hasCustomLeadingItem: hasCustomLeadingItem,
            leadingItemsSupplementBackButton: leadingItemsSupplementBackButton, declaredLeaving: declaredLeaving
        ) {
            return .available(.native)
        }
        if isTransitioning { return .held(reason: "mid-transition") }
        if hidesBackButton { return .held(reason: "back button hidden") }
        if declaredLeaving == .controlsOnly { return .held(reason: "left by its controls only") }
        if declaredLeaving == .ownGesture || ownsInteractiveDismissal == true { return .available(.own) }
        return .held(reason: "a custom leading item replaces back")
    }
}

/// The begin decisions of UIKit's edge pop and iOS 26 full-surface pop, on
/// the resolver. Pure, for tests: the real gestures need a finger.
public enum NativePopGate {
    /// The context of a stack's top screen: at the root, the place the stack
    /// stands in (a tab root, the drawer), with nothing to go back to;
    /// pushed, its back (`NativePopPolicy.backAnswer`).
    public static func context(
        isAtRoot: Bool, rootPlace: SwipeContext.Place, back: () -> SwipeContext.BackAnswer
    ) -> SwipeContext {
        isAtRoot ? SwipeContext(place: rootPlace) : SwipeContext(place: .pushed, back: back())
    }

    /// UIKit's edge pop: the leading edge's fixed rule F1 names back, and
    /// UIKit carries it. The screen's table is not read there (F1).
    public static func edgePopBegins(screen: SwipeTable, context: SwipeContext) -> Bool {
        begins("edge pop", .fromLeadingEdge, content: .none, screen: screen, context: context)
    }

    /// The table `screen` declares at `origin` (in its view) where it stands,
    /// or an empty one.
    @MainActor
    public static func table(
        of screen: UIViewController, at origin: CGPoint, place: SwipeContext.Place
    ) -> SwipeTable {
        (screen as? any SwipeDeclaring)?.swipeTable(at: origin).checked(at: place) ?? SwipeTable()
    }

    /// UIKit's full-surface pop asked of `screen`, its stack's top, for a
    /// drag that began at `origin` (in its view): the screen's claims on the
    /// drag (`SwipeContentClaiming`), its table, then the stack's back.
    ///
    /// `ContentPopGating` is the adapter of a screen that does not declare
    /// its claims yet: the full-screen post, alone since #2843.
    @MainActor
    public static func contentPopBegins(
        on screen: UIViewController, at origin: CGPoint, context: SwipeContext
    ) -> Bool {
        contentPopBegins(screen: table(of: screen, at: origin, place: context.place), context: context) {
            if let claimer = screen as? any SwipeContentClaiming,
               claimer.claimsSwipe(.rightward, at: origin, in: screen.view) {
                return false
            }
            return (screen as? any ContentPopGating)?.allowsContentPop(beginningAt: origin, in: screen.view) ?? true
        }
    }

    /// UIKit's full-surface pop: a rightward drag from the interior, where
    /// `contentAllows` (asked only when back is UIKit's) stands for the
    /// content under the finger: a carousel that scrolls. Then the screen's
    /// interior slot, then the stack's back.
    ///
    /// ⚠️ ALWAYS THE INTERIOR SLOT, even from the leading strip: the gate is
    /// asked wherever the drag began, as before #2842. Read as F1 there, a
    /// pushed profile's later tabs would gain a back swipe from 20–28 pt
    /// (`GESTURES.md` inconsistency 11), a change left to the owner.
    public static func contentPopBegins(
        screen: SwipeTable, context: SwipeContext, contentAllows: () -> Bool
    ) -> Bool {
        guard context.back == .available(.native) else { return false }
        return begins("full-surface pop", .rightward, content: contentAllows() ? .none : .scrolls, screen: screen, context: context)
    }

    private static func begins(
        _ gate: String, _ slot: SwipeSlot, content: SwipeContent, screen: SwipeTable, context: SwipeContext
    ) -> Bool {
        let resolution = SwipeResolver.resolve(slot, content: content, screen: screen, context: context)
        SwipeTrace.log(gate, slot: slot, resolution: resolution)
        return resolution.winner == .action(.back) && context.back == .available(.native)
    }
}
