#if DEBUG
import CoreGraphics
import DebugDashboard
import DesignSystem
import Foundation
import Testing
import UIKit
@testable import Maps

// The focus spot's trial (#2942, debug builds only): 42 % (today), 50 % or
// 55 % of the free map's height, switched live from the dashboard and
// remembered, `-map-focus-spot` for captures.

@MainActor
struct MapFocusSpotTrialTests {
    /// A defaults suite of the test's own: nothing shared between suites.
    private func defaults() -> (UserDefaults, String) {
        let suite = "MapFocusSpotTrialTests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: suite) ?? .standard, suite)
    }

    @Test func theThreeHeightsAndTodaysIsTheNavigatorsDefault() {
        #expect(MapFocusSpotTrial.allCases.map(\.height) == [0.42, 0.5, 0.55])
        #expect(MapFocusSpotTrial.today.height == MapSnappedNavTuning.standard.focusSpotHeight)
    }

    /// Remembered across launches; the launch argument wins for captures.
    @Test func theChoiceIsRememberedAndTheLaunchArgumentWins() {
        let (defaults, suite) = defaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(MapFocusSpotTrial.launch(arguments: [], defaults: defaults) == .today)
        MapFocusSpotTrial.save(.low, in: defaults)
        #expect(MapFocusSpotTrial.launch(arguments: [], defaults: defaults) == .low, "the next launch")
        #expect(MapFocusSpotTrial.launch(arguments: ["-map-focus-spot", "50"], defaults: defaults) == .middle)
        #expect(MapFocusSpotTrial.launch(arguments: ["-map-focus-spot", "61"], defaults: defaults) == .low)
        MapFocusSpotTrial.save(.today, in: defaults)
        #expect(defaults.object(forKey: MapFocusSpotTrial.savedKey) == nil, "today's is no choice")
        #expect(MapFocusSpotTrial.launch(arguments: [], defaults: defaults) == .today)
    }

    /// Live: a new choice is applied once; a change of another default is
    /// none. The launch's own height is not applied again.
    @Test func aNewChoiceIsAppliedLiveOnce() {
        let (defaults, suite) = defaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        var applied: [MapFocusSpotTrial] = []
        let follower = MapFocusSpotFollower(arguments: ["-map-focus-spot", "55"], defaults: defaults) {
            applied.append($0)
        }
        #expect(follower.launch == .low)
        follower.defaultsChanged()
        #expect(applied.isEmpty, "nothing chosen yet")
        MapFocusSpotTrial.save(.middle, in: defaults)
        follower.defaultsChanged()
        defaults.set(true, forKey: "anotherSwitch")
        follower.defaultsChanged()
        #expect(applied == [.middle])
        MapFocusSpotTrial.save(.today, in: defaults)
        follower.defaultsChanged()
        #expect(applied == [.middle, .today])
    }

    /// The dashboard: three switches, the chosen one on; turning one on
    /// keeps it.
    @Test func theDashboardShowsTheChoiceAndKeepsANewOne() throws {
        let (defaults, suite) = defaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let rows = try #require(MapFocusSpotPanel.sections(defaults: defaults, arguments: []).first?.rows)
        let toggles = rows.compactMap { row -> DebugToggle? in
            if case .toggle(let toggle) = row { return toggle }
            return nil
        }
        #expect(toggles.map(\.title) == ["42 % (today)", "50 %", "55 %"])
        #expect(toggles.map { $0.isOn() } == [true, false, false])
        toggles[2].set(true)
        #expect(MapFocusSpotTrial.saved(in: defaults) == .low)
        let again = MapFocusSpotPanel.sections(defaults: defaults, arguments: ["-map-focus-spot", "50"])
        #expect(again.first?.rows.count == 4, "the launch argument is named")
    }
}

/// At 55 %, on the smallest iPhone the app supports (the iPhone SE, 2nd
/// generation, 375 × 667), the heard post's pill (#2925) and the menu that
/// morphs out of it (#2928) stay clear of the row and the tab bar (#2942).
/// The layout is the map's own constants; three figures are UIKit's,
/// measured on that simulator (iOS 27.2, default text size, 2026-12-15, the
/// `-map-heard-menu` captures): the top bar's safe area, the tab bar's top,
/// and the system menu's height. The menu morphs up out of the pill, its
/// bottom on the pill's bottom — measured at 50 % and 55 %.
struct MapFocusSpotClearanceTests {
    static let screen = CGRect(x: 0, y: 0, width: 375, height: 667)
    static let safeTop: CGFloat = 74
    static let tabBarTop: CGFloat = 584
    static let menuHeight: CGFloat = 291
    /// The pill's width for "Priya · 28w · Friend", as measured; a longer
    /// line changes nothing vertically.
    static let pillWidth: CGFloat = 171

    /// The row's top: the filter row and the locate row above it, resting
    /// `Spacing.sm` over the tab bar (`MapsViewController.syncBarsPosition`).
    static var rowTop: CGFloat {
        tabBarTop - Spacing.sm - MapFilterBarView.barHeight - Spacing.xs - MapLocationControlsView.buttonSize
    }

    /// `MapsViewController.chromeInsets` on that screen.
    static var chrome: UIEdgeInsets {
        UIEdgeInsets(top: safeTop + Spacing.sm, left: Spacing.lg, bottom: screen.height - rowTop + Spacing.sm,
                     right: Spacing.lg)
    }

    @Test func atFiftyFivePercentThePillAndItsMenuClearTheRowOnTheSmallestIPhone() throws {
        let free = Self.screen.inset(by: Self.chrome)
        #expect(Self.rowTop == 456, "as measured on the simulator")
        let spot = CGPoint(x: free.midX, y: free.minY + free.height * MapFocusSpotTrial.low.height)
        // The heard media: a third of the screen wide, 4:5 (#2811).
        let side = try #require(PlacementTopThree.mediaDiameters(screenWidth: Double(Self.screen.width)).first)
        let halves = PlacementShape.halves(radius: side / 2, aspect: 4.0 / 5)
        let face = CGRect(
            x: spot.x - CGFloat(halves.width), y: spot.y - CGFloat(halves.height),
            width: CGFloat(halves.width * 2), height: CGFloat(halves.height * 2)
        )
        let pill = MapsViewController.pillFrame(
            face: face, size: CGSize(width: Self.pillWidth, height: MapHeardPillView.height), bounds: Self.screen,
            insets: Self.chrome
        )
        // Over the face since #2982 r23 (the owner: the pill took the S and
        // SW satellites' seats under it), under the top bar's items.
        #expect(pill.maxY < face.minY, "over the face")
        #expect(pill.minY > Self.safeTop, "under the top bar's items")
        #expect(pill.maxY <= Self.rowTop - 40, "\(pill.maxY) against the row at \(Self.rowTop)")
        let menu = CGRect(x: pill.minX, y: pill.maxY - Self.menuHeight, width: 250, height: Self.menuHeight)
        #expect(menu.maxY < Self.rowTop && menu.maxY < Self.tabBarTop)
        // The menu opens upward out of a pill over its face: on this screen
        // the map cannot lower enough for it (`MapHeardMenuLift.lower`), and
        // UIKit slides it over the face — for the owner to decide (r23).
        withKnownIssue("the menu opening upward out of a pill over its face, on the smallest iPhone") {
            #expect(menu.minY > Self.safeTop, "and under the top bar's items")
        }
    }
}
#endif
