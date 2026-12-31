import UIKit

/// The bottom bar's zone in a full-screen page's bottom safe area, held by the
/// page itself (#2667): its bar is the screen's own (`SnapReaderBar`, #3160),
/// and UIKit gives a bar of its own no zone. Nor may the page's geometry follow
/// a stack's toolbar that another screen shows or hides as it leaves.
///
/// ⚠️ SELF-CORRECTING, NOT PREDICTED: the page asks what UIKit gives it and adds
/// only what is missing. `extraInset` is the whole rule.
public enum SnapToolbarZone {
    /// What the bar takes over the home indicator: from the screen's bottom to
    /// its glass (`ComposerPlace`), and the drop the page's foot is drawn for
    /// (`SnapActionColumn.toolbarGlassDrop`).
    @MainActor public static func height(indicator: CGFloat) -> CGFloat {
        ComposerPlace.restingBottom(hasIndicator: indicator > 0) + ComposerPlace.height
            + SnapActionColumn.toolbarGlassDrop - indicator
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
}
