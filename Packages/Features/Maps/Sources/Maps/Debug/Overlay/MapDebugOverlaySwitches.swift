// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981) is a tool
// to see why the navigation and the faces do what they do, never part of
// the shipped app.
#if DEBUG
import Foundation
import LaunchArguments

/// One of the overlay's layers (#2981, the owner's list of 2026-12-16), each
/// on or off on its own.
enum MapDebugLayer: String, CaseIterable, Sendable {
    /// Every post a swipe can reach from the focused one, by direction.
    case reach
    /// The finger's path, its speed, the thresholds, the live target.
    case trace
    /// What each placement pass did to each face.
    case changes
    /// The posts a face hides, the flowers and each face's room.
    case groups
    /// The top three's scores, the pick and the latch.
    case top
    /// Zoom, pitch, the last move's cause, the focus spot, the churn.
    case status
    /// The last events, on the map and in the export.
    case log

    var title: String {
        switch self {
        case .reach: "Swipe reach"
        case .trace: "Gesture trace"
        case .changes: "Face changes"
        case .groups: "Groups"
        case .top: "Top three and halo"
        case .status: "Status strip"
        case .log: "Event log"
        }
    }

    var detail: String {
        switch self {
        case .reach: "Each direction's pick (arrow, score), every reachable post and its share of the turn, the way back"
        case .trace: "Path, speed, the 18/40/120 pt rings, the live target and its runner-up, the release's decision"
        case .changes: "Grew green, shrank orange, appeared blue, left a red ghost; tier and reason"
        case .groups: "Hidden posts (+n), the flowers' tethers, each face's reserved room"
        case .top: "Likes × age fade × centre factor, the three, the halo, the latch: held or why it reset"
        case .status: "Zoom, pitch, the last move's cause, the focus spot's line, the last pass's churn"
        case .log: "Records the events and shows the last ones; exported below"
        }
    }

    /// Where the dashboard keeps it across launches.
    var key: String { "debug.map.overlay.\(rawValue)" }
}

/// What is on: the layers, and the freeze that holds the placement's passes.
struct MapDebugOverlaySwitches: Equatable, Sendable {
    var layers: Set<MapDebugLayer> = []
    /// The placement's passes are held: the faces stay as they are laid.
    var freeze = false

    /// Where the freeze is kept across launches.
    static let freezeKey = "debug.map.overlay.freeze"

    /// Whether anything of the overlay runs.
    var isOn: Bool { !layers.isEmpty || freeze }

    /// `-map-debug-overlay <words>`: layers by name, comma-separated, `all`
    /// for every layer, `freeze` for the freeze. Unknown words are ignored.
    static func parse(_ text: String) -> MapDebugOverlaySwitches {
        var switches = MapDebugOverlaySwitches()
        for word in text.lowercased().split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if word == "all" { switches.layers.formUnion(MapDebugLayer.allCases) }
            if word == "freeze" { switches.freeze = true }
            if let layer = MapDebugLayer(rawValue: word) { switches.layers.insert(layer) }
        }
        return switches
    }

    /// The dashboard's choice.
    static func saved(in defaults: UserDefaults) -> MapDebugOverlaySwitches {
        MapDebugOverlaySwitches(
            layers: Set(MapDebugLayer.allCases.filter { defaults.bool(forKey: $0.key) }),
            freeze: defaults.bool(forKey: freezeKey)
        )
    }

    /// This launch's: the launch argument's for captures, else the
    /// dashboard's.
    static func launch(arguments: [String], defaults: UserDefaults) -> MapDebugOverlaySwitches {
        LaunchArgument.mapDebugOverlay.value(in: arguments).map(parse) ?? saved(in: defaults)
    }
}

/// The overlay's switches and its log, one per process (#2981): the
/// dashboard sets the one, exports the other; the map's overlay follows
/// both. A debug log and debug switches: no viewer state.
@MainActor
public final class MapDebugOverlayHub {
    static let shared = MapDebugOverlayHub()

    private(set) var switches: MapDebugOverlaySwitches
    var log = MapDebugEventLog()
    private let defaults: UserDefaults
    /// Launched for a capture: each event is printed too (`MAPDEBUG`).
    private let echoes: Bool
    private var followers: [(owner: Weak, body: @MainActor () -> Void)] = []

    init(arguments: [String] = ProcessInfo.processInfo.arguments, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        switches = MapDebugOverlaySwitches.launch(arguments: arguments, defaults: defaults)
        echoes = LaunchArgument.mapDebugOverlay.isPassed(in: arguments)
    }

    func isOn(_ layer: MapDebugLayer) -> Bool { switches.layers.contains(layer) }

    /// A layer on or off, live, remembered across launches.
    func set(_ layer: MapDebugLayer, on: Bool) {
        if on { switches.layers.insert(layer) } else { switches.layers.remove(layer) }
        defaults.set(on, forKey: layer.key)
        changed()
    }

    /// The freeze on or off, live, remembered across launches; logged.
    func setFreeze(_ on: Bool) {
        guard switches.freeze != on else { return }
        switches.freeze = on
        defaults.set(on, forKey: MapDebugOverlaySwitches.freezeKey)
        record(.freeze, on ? "on: placement passes held" : "off: passes run again")
        changed()
    }

    /// An event, kept while the log layer is on.
    func record(_ kind: MapDebugEvent.Kind, _ text: String) {
        guard isOn(.log) else { return }
        log.append(MapDebugEvent(kind: kind, text: text))
        if echoes { print("MAPDEBUG \(kind.rawValue) \(text)") }
    }

    /// `body` after every change of the switches, while `owner` lives.
    func follow(_ owner: AnyObject, _ body: @escaping @MainActor () -> Void) {
        followers.append((Weak(owner), body))
    }

    private func changed() {
        followers.removeAll { $0.owner.object == nil }
        for follower in followers { follower.body() }
    }

    private struct Weak {
        weak var object: AnyObject?
        init(_ object: AnyObject) { self.object = object }
    }
}

extension LaunchArgument {
    /// `-map-debug-overlay <layers>`: in DEBUG, the map's debug overlay
    /// (#2981) with those layers this launch — `reach,trace,changes,groups,
    /// top,status,log`, `all`, and `freeze` to hold the placement's passes —
    /// for captures; the dashboard's "Map: debug overlay" otherwise.
    static let mapDebugOverlay = LaunchArgument("-map-debug-overlay")
}
#endif
