import CoreGraphics

/// Where the map's bottom bars (the filter pills and the row) rest: over the
/// tab bar the map always has (#2852), and never under it (#2875).
///
/// The map is a tab root, and at rest it always shows the tab bar (#769). The
/// bars are pinned to the view's raw bottom at the safe area's bottom, which
/// sits above the floating bar only while the bar shows. A post's visit hides
/// the bar by hand, and on a text post's close the map puts it back only in
/// its `viewDidAppear`, after the close: the whole close ran on the bar-less
/// safe area, then the bottom grew by the bar's height at once and the row
/// jumped up over it.
///
/// So the bars rest at the bottom the map has WITH the bar showing, whatever
/// the bar does now. The value is UIKit's, never typed by hand: the safe
/// area's bottom measured while the bar shows, kept for the width and the
/// bar's height it was measured at.
///
/// ⚠️ THE REST IS A FLOOR (#2875). A reading taken while the bar shows can
/// only RAISE it. A text post's "Release to go back" close showed the bar
/// while the map's safe area still had the bar-less bottom (34 pt): that
/// first "bar shows" reading overwrote the rest, the row dropped 49 pt, then
/// rode back up with the bar. A reading lower than the rest is a bar on its
/// way in, never a new rest.
///
/// The rest is measured again from scratch only when it can really change,
/// and the bar shows:
/// - a new width (a rotation, an iPad resize);
/// - the tab bar's own height changed (a trait that resizes it: Dynamic Type,
///   a size class). The bar's frame stays its resting frame however it is
///   shown or hidden (iOS 27 fades it): traced in the test host (iOS 27.2,
///   402 × 874), 83 pt high and flush with the bottom, shown, hidden, and
///   sampled every 16 ms after an animated hide and reveal.
///
/// Where the bars follow the current safe area:
/// - the map docks no tab bar (`hasTabBar` false: not a tab's root, or no tab
///   bar controller above it — a test host, a map presented on its own);
/// - nothing has been measured at this width yet (the map first shown with
///   its bar hidden, or a new width while the bar is away);
/// - a bottom taller than the rest (an inset of the window's own).
///
/// On the iPad, iOS's floating bar is at the top: showing or hiding it
/// leaves the bottom as it is, so the rest is the safe area either way.
struct MapBarsRest: Equatable {
    /// The safe area's bottom with the bar showing, and what it was measured
    /// at.
    private(set) var measured: Measurement?

    struct Measurement: Equatable {
        let width: CGFloat
        /// The tab bar's own height when measured.
        let barHeight: CGFloat
        let bottom: CGFloat
    }

    /// The safe area's bottom the bars rest on now, measuring it while the
    /// bar shows.
    ///
    /// - Parameters:
    ///   - safeAreaBottom: the view's safe area's bottom now.
    ///   - width: the view's width now.
    ///   - barShows: the tab bar is on screen (`isTabBarHidden` false).
    ///   - barHeight: the tab bar's own height (its bounds), UIKit's.
    ///   - hasTabBar: the map is a tab's root under a tab bar controller.
    mutating func bottom(
        safeAreaBottom: CGFloat, width: CGFloat, barShows: Bool, barHeight: CGFloat, hasTabBar: Bool
    ) -> CGFloat {
        guard hasTabBar else { return safeAreaBottom }
        let atWidth = measured.flatMap { abs($0.width - width) < 0.5 ? $0 : nil }
        if barShows {
            let floor = atWidth.flatMap { abs($0.barHeight - barHeight) < 0.5 ? $0.bottom : nil }
            let rest = max(floor ?? safeAreaBottom, safeAreaBottom)
            measured = Measurement(width: width, barHeight: barHeight, bottom: rest)
            return rest
        }
        guard let atWidth else { return safeAreaBottom }
        return max(atWidth.bottom, safeAreaBottom)
    }
}
