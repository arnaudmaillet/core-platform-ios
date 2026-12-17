#if DEBUG
import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The map's debug overlay (#2981), its frame: the log keeps the last
/// events and exports them, the switches come from the launch argument or
/// the dashboard, the freeze holds the passes.
@MainActor
struct MapDebugOverlayTests {
    // MARK: - The log

    /// The ring keeps the last `capacity` events, oldest first.
    @Test func theLogKeepsTheLastEventsInOrder() {
        var log = MapDebugEventLog(capacity: 3)
        let start = Date(timeIntervalSince1970: 1_000)
        for index in 1...5 {
            log.append(MapDebugEvent(time: start.addingTimeInterval(Double(index)), kind: .step, text: "e\(index)"))
        }
        #expect(log.events.map(\.text) == ["e3", "e4", "e5"])
        #expect(log.last(2).map(\.text) == ["e4", "e5"])
        log.clear()
        #expect(log.events.isEmpty)
    }

    /// The export: a header, then one event a line — the clock time, the
    /// seconds since the first, the kind, the text — tab-separated.
    @Test func theLogExportsOneEventALine() {
        var log = MapDebugEventLog(capacity: 10)
        let start = Date(timeIntervalSince1970: 1_000)
        log.append(MapDebugEvent(time: start, kind: .camera, text: "begins: step · pan 0.33 s"))
        log.append(MapDebugEvent(time: start.addingTimeInterval(1.25), kind: .pass, text: "#1 churn 2"))
        let utc = TimeZone(identifier: "UTC") ?? .current
        let lines = log.export(at: start.addingTimeInterval(60), timeZone: utc).split(separator: "\n").map(String.init)
        #expect(lines.count == 5)
        #expect(lines[0] == "# Map debug log (#2981), exported 1970-01-01T00:17:40Z")
        #expect(lines[3] == "00:16:40.000\t0.000\tcamera\tbegins: step · pan 0.33 s")
        #expect(lines[4] == "00:16:41.250\t1.250\tpass\t#1 churn 2")
    }

    /// Recorded only while the log layer is on.
    @Test func theHubRecordsOnlyWithTheLogOn() {
        let defaults = Self.defaults()
        let hub = MapDebugOverlayHub(arguments: [], defaults: defaults)
        hub.record(.step, "unseen")
        #expect(hub.log.events.isEmpty)
        hub.set(.log, on: true)
        hub.record(.step, "seen")
        #expect(hub.log.events.map(\.text) == ["seen"])
    }

    // MARK: - The switches and the freeze

    /// The launch argument names layers (or `all`, and `freeze`) for this
    /// launch; without it, the dashboard's choice, kept across launches.
    @Test func theSwitchesComeFromTheArgumentElseTheDashboard() {
        let defaults = Self.defaults()
        #expect(MapDebugOverlaySwitches.parse("reach,trace,bogus") ==
                MapDebugOverlaySwitches(layers: [.reach, .trace], freeze: false))
        #expect(MapDebugOverlaySwitches.parse("all,freeze").layers == Set(MapDebugLayer.allCases))
        #expect(MapDebugOverlaySwitches.parse("all,freeze").freeze)
        let hub = MapDebugOverlayHub(arguments: [], defaults: defaults)
        #expect(!hub.switches.isOn)
        hub.set(.groups, on: true)
        #expect(MapDebugOverlayHub(arguments: [], defaults: defaults).switches.layers == [.groups])
        let launched = MapDebugOverlayHub(arguments: ["app", "-map-debug-overlay", "top,status"], defaults: defaults)
        #expect(launched.switches.layers == [.top, .status])
    }

    /// The freeze holds the passes while on, lets them run once off, is
    /// remembered and logged, and tells the overlay's followers.
    @Test func theFreezeHoldsThePasses() {
        let defaults = Self.defaults()
        let hub = MapDebugOverlayHub(arguments: [], defaults: defaults)
        hub.set(.log, on: true)
        final class Follower {}
        let follower = Follower()
        var told = 0
        hub.follow(follower) { told += 1 }
        let tap = Tap(hub: hub)
        #expect(!tap.holdsPasses)
        hub.setFreeze(true)
        #expect(tap.holdsPasses && told == 1)
        #expect(MapDebugOverlayHub(arguments: [], defaults: defaults).switches.freeze, "the freeze was not kept")
        hub.setFreeze(false)
        #expect(!tap.holdsPasses && told == 2)
        #expect(hub.log.events.filter { $0.kind == .freeze }.count == 2)
    }

    /// The scene's side of the overlay as it reads the freeze.
    private final class Tap: MapFacesDebugTap {
        let hub: MapDebugOverlayHub
        init(hub: MapDebugOverlayHub) { self.hub = hub }
        var holdsPasses: Bool { hub.switches.freeze }
        func layoutWillApply(_ layout: PlacementLayout) {}
        func frameDrawn() {}
    }

    // MARK: - The release's rule

    /// The trace states the rule the release applies (#2982): a face aimed,
    /// the 120 pt reach crossed or projected 0.2 s past it with the speed;
    /// none aimed, a plain step's 40 pt or 250 pt/s.
    @Test func theTraceStatesTheReleasesRealRule() {
        #expect(MapDebugOverlay.stepRule(aimed: true, distance: 100, speed: 100)
            == "a face aimed: a step at ≥120 pt projected 0.2 s, now 120 pt")
        #expect(MapDebugOverlay.stepRule(aimed: false, distance: 10, speed: 0)
            == "no face aimed: a step at ≥40 pt or ≥250 pt/s")
    }

    // MARK: - Helpers

    private static func defaults() -> UserDefaults {
        let name = "map-debug-overlay-tests-\(UUID().uuidString)"
        return UserDefaults(suiteName: name) ?? .standard
    }
}
#endif
