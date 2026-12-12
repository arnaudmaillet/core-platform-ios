import CoreGraphics

/// Where the map's bottom bars (the filter pills and the row) rest: over the
/// tab bar the map always has (#2852).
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
/// area's bottom measured while the bar shows, kept for the width it was
/// measured at (a rotation or a resize measures again). While the bar is
/// hidden, that measurement holds; nothing moves when the bar comes back.
///
/// Where the bars fall back to the current safe area:
/// - the map docks no tab bar (`hasTabBar` false: not a tab's root, or no tab
///   bar controller above it — a test host, a map presented on its own);
/// - nothing has been measured at this width yet (the map first shown with
///   its bar hidden, or a new width while the bar is away).
///
/// On the iPad, iOS's floating bar is at the top: showing or hiding it
/// leaves the bottom as it is, so the rest is the safe area either way.
struct MapBarsRest: Equatable {
    /// The safe area's bottom with the bar showing, and the width it was
    /// measured at.
    private(set) var measured: Measurement?

    struct Measurement: Equatable {
        let width: CGFloat
        let bottom: CGFloat
    }

    /// The safe area's bottom the bars rest on now, measuring it while the
    /// bar shows.
    ///
    /// - Parameters:
    ///   - safeAreaBottom: the view's safe area's bottom now.
    ///   - width: the view's width now.
    ///   - barShows: the tab bar is on screen (`isTabBarHidden` false).
    ///   - hasTabBar: the map is a tab's root under a tab bar controller.
    mutating func bottom(safeAreaBottom: CGFloat, width: CGFloat, barShows: Bool, hasTabBar: Bool) -> CGFloat {
        guard hasTabBar else { return safeAreaBottom }
        if barShows {
            measured = Measurement(width: width, bottom: safeAreaBottom)
            return safeAreaBottom
        }
        guard let measured, abs(measured.width - width) < 0.5 else { return safeAreaBottom }
        // A bottom that grew past the bar's (an inset of the window's own)
        // is followed.
        return max(measured.bottom, safeAreaBottom)
    }
}
