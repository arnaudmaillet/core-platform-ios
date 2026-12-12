import CoreGraphics
import Testing
@testable import Maps

/// The map's bottom bars rest over the tab bar the map always has (#2852):
/// the bottom is the safe area's with the bar showing, whatever the bar
/// does now — so nothing moves when the bar comes back at the end of a
/// close.
struct MapBarsRestTests {
    /// iPhone 17 Pro, measured on the simulator: 83 pt with the bar, 34 pt
    /// (the home indicator) without.
    private static let withBar: CGFloat = 83
    private static let withoutBar: CGFloat = 34
    private static let width: CGFloat = 402

    /// A text post's close, as traced: the bar hidden for the whole close,
    /// then shown after the landing. The bars' bottom never moves.
    @Test func theRestIsTheBottomWithTheBarWhateverTheBarDoes() {
        var rest = MapBarsRest()
        let atRest = rest.bottom(safeAreaBottom: Self.withBar, width: Self.width, barShows: true, hasTabBar: true)
        #expect(atRest == Self.withBar, "at rest: over the bar, as today")
        let closing = rest.bottom(safeAreaBottom: Self.withoutBar, width: Self.width, barShows: false, hasTabBar: true)
        #expect(closing == Self.withBar, "the bar hidden: still over where it shows")
        let landed = rest.bottom(safeAreaBottom: Self.withBar, width: Self.width, barShows: true, hasTabBar: true)
        #expect(landed == closing, "the bar back: nothing moves")
    }

    /// The value is UIKit's, measured while the bar shows: a bar of another
    /// height is followed, never a typed one.
    @Test func theRestFollowsTheBarAsMeasured() {
        var rest = MapBarsRest()
        _ = rest.bottom(safeAreaBottom: 95, width: Self.width, barShows: true, hasTabBar: true)
        #expect(rest.bottom(safeAreaBottom: Self.withoutBar, width: Self.width, barShows: false, hasTabBar: true) == 95)
    }

    /// Nothing measured yet, a new width (a rotation, an iPad resize) while
    /// the bar is away, or no tab bar at all: the current safe area.
    @Test func withoutAMeasurementOrABarTheRestIsTheSafeArea() {
        var fresh = MapBarsRest()
        #expect(fresh.bottom(safeAreaBottom: Self.withoutBar, width: Self.width, barShows: false, hasTabBar: true)
            == Self.withoutBar)
        var rotated = MapBarsRest()
        _ = rotated.bottom(safeAreaBottom: Self.withBar, width: Self.width, barShows: true, hasTabBar: true)
        #expect(rotated.bottom(safeAreaBottom: 21, width: 874, barShows: false, hasTabBar: true) == 21)
        var docked = MapBarsRest()
        _ = docked.bottom(safeAreaBottom: Self.withBar, width: Self.width, barShows: true, hasTabBar: true)
        #expect(docked.bottom(safeAreaBottom: Self.withoutBar, width: Self.width, barShows: false, hasTabBar: false)
            == Self.withoutBar)
    }

    /// A bottom that grew past the bar's while it is hidden is followed: the
    /// bars never sink under what the window keeps clear.
    @Test func aBottomTallerThanTheBarsIsFollowed() {
        var rest = MapBarsRest()
        _ = rest.bottom(safeAreaBottom: Self.withBar, width: Self.width, barShows: true, hasTabBar: true)
        #expect(rest.bottom(safeAreaBottom: 120, width: Self.width, barShows: false, hasTabBar: true) == 120)
    }
}
