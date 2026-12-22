import UIKit

/// The toolbar's zone in a full-screen page's bottom safe area, held by the
/// page itself whenever UIKit does not give it (#2667). A conversation, which
/// has no toolbar (#2677), centres its composer in the same zone: ThreadKit's,
/// so both read one measure.
///
/// The full-screen feed's bar is up on every page (#3090), but its zone comes
/// a layout pass after the bar, and another screen may hide the shared bar as
/// it leaves: the page's geometry must not follow either.
///
/// ⚠️ SELF-CORRECTING, NOT PREDICTED. Whoever shows or hides the shared bar
/// (this page, the profile leaving, a screen pushed over it), the page asks
/// for what UIKit gives it and adds only what is missing: the bar up, nothing;
/// the bar down, the zone. `extraInset` is the whole rule.
public enum SnapToolbarZone {
    /// What a toolbar with items adds over the home indicator. Measured with
    /// `-dock-trace` on the iOS 27.2 simulator (iPhone 18 Pro), 2026-12-02:
    /// 34 → 86 pt, the same with #2651's 1 pt item as with a text page's
    /// 36 pt items — the bar's height, not its items'. (#2651's "~49 pt" was
    /// read off a screenshot.) `learn` replaces it with this device's value
    /// the first time a bar with items stands over the feed at rest.
    @MainActor public static var height: CGFloat = 52

    /// A composer standing as the bottom bar, in the toolbar's place: its
    /// input row's bottom over the home indicator's inset, centred in the
    /// zone, where the feed's toolbar draws its items — the conversation's
    /// (#2677) and a text post's page (#2704).
    @MainActor public static var composerRestingLift: CGFloat {
        (height - CommentsInputBar.ownBubbleSide) / 2
    }

    /// The extra bottom inset a page needs for its safe area to hold the
    /// bar's zone: `provided` is UIKit's inset without the page's own
    /// (`safeAreaInsets − additionalSafeAreaInsets`), `indicator` the window's
    /// (the home indicator). Zero when the page does not reserve the zone or
    /// UIKit already gives it (the bar is up).
    public static func extraInset(reserving: Bool, provided: CGFloat, indicator: CGFloat, zone: CGFloat) -> CGFloat {
        guard reserving else { return 0 }
        return max(0, (indicator + zone - provided).rounded(.toNearestOrAwayFromZero))
    }

    /// What a bar with items adds over the home indicator, read when one
    /// stands over the page at rest (a text page): the zone on this device.
    @MainActor public static func learn(provided: CGFloat, indicator: CGFloat) {
        let added = provided - indicator
        guard added > 20, added < 120 else { return }
        height = added
    }
}
