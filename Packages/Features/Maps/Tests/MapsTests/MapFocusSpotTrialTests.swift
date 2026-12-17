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
#endif
