// ⚠️ THE WHOLE FILE: DEBUG only — the focus spot's trial (#2942) is a tool
// for the owner to pick a height on the device, never part of the shipped
// app. A follow-up sets the value picked as the default and removes it.
#if DEBUG
import CoreModels
import DebugDashboard
import Foundation
import LaunchArguments
import UIKit

/// Where the heard post sits on the map, to try one-handed (#2942, the UX
/// review's C9): its share of the free map's height (the map less the
/// chrome), from its top. Today's 42 % is above the middle, where a large
/// iPhone is hardest to reach with one hand; 50 % and 55 % bring the map's
/// main tap down into the thumb's reach, leaving more map above it.
enum MapFocusSpotTrial: String, CaseIterable, Sendable {
    case today = "42"
    case middle = "50"
    case low = "55"

    /// The share of the free map's height (`MapSnappedNavTuning.focusSpotHeight`).
    var height: CGFloat {
        switch self {
        case .today: 0.42
        case .middle: 0.5
        case .low: 0.55
        }
    }

    var title: String { self == .today ? "42 % (today)" : "\(rawValue) %" }

    /// Where the choice is kept across launches.
    static let savedKey = "debugMapFocusSpot"

    /// The dashboard's choice, if one was made.
    static func saved(in defaults: UserDefaults) -> MapFocusSpotTrial? {
        defaults.string(forKey: savedKey).flatMap(Self.init(rawValue:))
    }

    /// Keeps `trial` as the choice: today's is no choice at all.
    static func save(_ trial: MapFocusSpotTrial, in defaults: UserDefaults) {
        if trial == .today {
            defaults.removeObject(forKey: savedKey)
        } else {
            defaults.set(trial.rawValue, forKey: savedKey)
        }
    }

    /// The spot this launch starts on: `-map-focus-spot 42|50|55` for
    /// captures, else the dashboard's choice, else today's.
    static func launch(arguments: [String], defaults: UserDefaults) -> MapFocusSpotTrial {
        LaunchArgument.mapFocusSpot.value(in: arguments).flatMap(Self.init(rawValue:))
            ?? saved(in: defaults) ?? .today
    }
}

/// Follows the dashboard's choice live (#2942): the dashboard's switches are
/// user defaults, so any change of them may be this one. A new choice is
/// handed to `apply` once; the launch's own (`launch`) is not.
@MainActor
final class MapFocusSpotFollower {
    let launch: MapFocusSpotTrial
    private let defaults: UserDefaults
    private let apply: (MapFocusSpotTrial) -> Void
    /// The saved choice last read: a change of another default is not one.
    private var lastSaved: MapFocusSpotTrial?
    private var tokens = NotificationTokens()

    init(
        arguments: [String] = ProcessInfo.processInfo.arguments, defaults: UserDefaults = .standard,
        apply: @escaping (MapFocusSpotTrial) -> Void
    ) {
        self.defaults = defaults
        self.apply = apply
        launch = MapFocusSpotTrial.launch(arguments: arguments, defaults: defaults)
        lastSaved = MapFocusSpotTrial.saved(in: defaults)
    }

    /// ⚠️ NEVER ON `queue: .main` (`MapStylePicker.observeSwitch`'s trap): the
    /// defaults post on the writer's thread, and a queued observer makes the
    /// writer wait for the main thread.
    func observe(in center: NotificationCenter = .default) {
        tokens = NotificationTokens(center: center)
        tokens.add(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) {
            [weak self] _ in
            Task { @MainActor in self?.defaultsChanged() }
        })
    }

    /// The defaults changed: a new choice is applied, once.
    func defaultsChanged() {
        let saved = MapFocusSpotTrial.saved(in: defaults)
        guard saved != lastSaved else { return }
        lastSaved = saved
        apply(saved ?? .today)
    }
}

/// The debug dashboard's "Map: focus spot" (#2942): the three heights, one
/// on at a time, applied live and remembered.
@MainActor
public enum MapFocusSpotPanel {
    public static func entry(defaults: UserDefaults = .standard) -> DebugDashboard.Entry {
        DebugDashboard.Entry(title: "Map: focus spot", symbol: "scope") {
            DebugListViewController(title: "Map: focus spot") { sections(defaults: defaults) }
        }
    }

    static func sections(
        defaults: UserDefaults, arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> [DebugSection] {
        let chosen = MapFocusSpotTrial.saved(in: defaults) ?? .today
        var rows: [DebugRow] = MapFocusSpotTrial.allCases.map { trial in
            .toggle(DebugToggle(
                title: trial.title, detail: nil, isOn: { chosen == trial },
                set: { on in if on { MapFocusSpotTrial.save(trial, in: defaults) } }
            ))
        }
        if let asked = LaunchArgument.mapFocusSpot.value(in: arguments) {
            rows.append(.info("Launched with -map-focus-spot", "\(asked) %, until a choice here"))
        }
        return [DebugSection(
            title: "Where the heard post sits",
            footer: "A share of the map's height less the chrome, from its top. The next step and the next rest "
                + "use it; the heard post glides there at once. Remembered across launches (#2942).",
            rows: rows
        )]
    }
}
#endif
