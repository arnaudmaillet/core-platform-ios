import CoreGraphics
import Testing
@testable import Maps

/// The map's bottom bars rest over the tab bar the map always has (#2852):
/// the bottom is the safe area's with the bar showing, whatever the bar
/// does now — so nothing moves when the bar comes back at the end of a
/// close. The rest is a floor (#2875): a reading taken while the bar comes
/// back never lowers it.
struct MapBarsRestTests {
    /// iPhone 17 Pro, measured on the simulator: 83 pt with the bar, 34 pt
    /// (the home indicator) without; the bar itself is 83 pt high.
    private static let withBar: CGFloat = 83
    private static let withoutBar: CGFloat = 34
    private static let width: CGFloat = 402
    private static let barHeight: CGFloat = 83

    /// One reading of the docked map at the phone's width and bar.
    private static func read(
        _ rest: inout MapBarsRest, _ safeAreaBottom: CGFloat, barShows: Bool,
        width: CGFloat = MapBarsRestTests.width, barHeight: CGFloat = MapBarsRestTests.barHeight,
        hasTabBar: Bool = true
    ) -> CGFloat {
        rest.bottom(
            safeAreaBottom: safeAreaBottom, width: width, barShows: barShows,
            barHeight: barHeight, hasTabBar: hasTabBar
        )
    }

    /// A text post's close, as traced: the bar hidden for the whole close,
    /// then shown after the landing. The bars' bottom never moves.
    @Test func theRestIsTheBottomWithTheBarWhateverTheBarDoes() {
        var rest = MapBarsRest()
        let atRest = Self.read(&rest, Self.withBar, barShows: true)
        #expect(atRest == Self.withBar, "at rest: over the bar, as today")
        let closing = Self.read(&rest, Self.withoutBar, barShows: false)
        #expect(closing == Self.withBar, "the bar hidden: still over where it shows")
        let landed = Self.read(&rest, Self.withBar, barShows: true)
        #expect(landed == closing, "the bar back: nothing moves")
    }

    /// #2875, the "Release to go back" close: the bar reports shown while
    /// the safe area still has the bar-less bottom, then grows back to the
    /// bar's. The rest is a floor: the bars never drop, so never ride back up.
    @Test func aRevealsFirstReadingWithTheBarlessBottomDoesNotLowerTheRest() {
        var rest = MapBarsRest()
        _ = Self.read(&rest, Self.withBar, barShows: true)
        #expect(Self.read(&rest, Self.withoutBar, barShows: false) == Self.withBar, "closing")
        #expect(Self.read(&rest, Self.withoutBar, barShows: true) == Self.withBar,
                "the bar shown, the safe area not caught up yet: the rest holds")
        #expect(Self.read(&rest, 60, barShows: true) == Self.withBar, "mid-reveal: the rest holds")
        #expect(Self.read(&rest, Self.withBar, barShows: true) == Self.withBar, "landed: nothing moved")
        #expect(rest.measured?.bottom == Self.withBar, "the rest itself was never lowered")
    }

    /// The value is UIKit's, measured while the bar shows: a bar of another
    /// height is followed, never a typed one.
    @Test func theRestFollowsTheBarAsMeasured() {
        var rest = MapBarsRest()
        _ = Self.read(&rest, 95, barShows: true, barHeight: 95)
        #expect(Self.read(&rest, Self.withoutBar, barShows: false, barHeight: 95) == 95)
    }

    /// A new width (a rotation, an iPad resize) measures again from scratch,
    /// lower included; and going back measures again too.
    @Test func aNewWidthMeasuresAgain() {
        var rest = MapBarsRest()
        _ = Self.read(&rest, Self.withBar, barShows: true)
        #expect(Self.read(&rest, 53, barShows: true, width: 874, barHeight: 53) == 53,
                "landscape: its own rest, lower than the portrait one")
        #expect(Self.read(&rest, 21, barShows: false, width: 874, barHeight: 53) == 53, "held in landscape")
        #expect(Self.read(&rest, Self.withBar, barShows: true) == Self.withBar, "portrait again")
    }

    /// The bar's own height changing at rest (Dynamic Type, a size class)
    /// measures again from scratch, lower included.
    @Test func theBarsOwnHeightChangingMeasuresAgain() {
        var rest = MapBarsRest()
        _ = Self.read(&rest, 95, barShows: true, barHeight: 95)
        #expect(Self.read(&rest, Self.withBar, barShows: true) == Self.withBar,
                "a shorter bar: its own, lower rest")
        #expect(Self.read(&rest, Self.withoutBar, barShows: false) == Self.withBar)
    }

    /// Nothing measured yet, or a new width while the bar is away: the
    /// current safe area.
    @Test func withoutAMeasurementTheRestIsTheSafeArea() {
        var fresh = MapBarsRest()
        #expect(Self.read(&fresh, Self.withoutBar, barShows: false) == Self.withoutBar)
        var rotated = MapBarsRest()
        _ = Self.read(&rotated, Self.withBar, barShows: true)
        #expect(Self.read(&rotated, 21, barShows: false, width: 874) == 21)
    }

    /// No tab bar docked: the bars follow the safe area, down as well as up,
    /// and whatever was measured before.
    @Test func withoutATabBarTheBarsFollowTheSafeArea() {
        var rest = MapBarsRest()
        _ = Self.read(&rest, Self.withBar, barShows: true)
        #expect(Self.read(&rest, Self.withoutBar, barShows: false, hasTabBar: false) == Self.withoutBar)
        #expect(Self.read(&rest, Self.withoutBar, barShows: true, hasTabBar: false) == Self.withoutBar)
        #expect(Self.read(&rest, 120, barShows: true, hasTabBar: false) == 120)
    }

    /// A bottom that grew past the bar's is followed, the bar shown or
    /// hidden: the bars never sink under what the window keeps clear.
    @Test func aBottomTallerThanTheBarsIsFollowed() {
        var hidden = MapBarsRest()
        _ = Self.read(&hidden, Self.withBar, barShows: true)
        #expect(Self.read(&hidden, 120, barShows: false) == 120)
        var shown = MapBarsRest()
        _ = Self.read(&shown, Self.withBar, barShows: true)
        #expect(Self.read(&shown, 120, barShows: true) == 120, "a reading can raise the rest")
    }
}
