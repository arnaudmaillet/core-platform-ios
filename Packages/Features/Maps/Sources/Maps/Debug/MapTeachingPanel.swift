// ⚠️ THE WHOLE FILE: DEBUG only — the reset of the map's "shown once"
// marks (#2940) is a tool to try the teaching again, never part of the
// shipped app.
#if DEBUG
import DebugDashboard
import Foundation

/// The debug dashboard's "Map: teaching" (#2940): what the map has taught —
/// the pinches toward the edge zoom's hint, the hint — and one row that
/// forgets it all, so the hint comes after three more pinches, without
/// reinstalling.
@MainActor
public enum MapTeachingPanel {
    public static func entry(defaults: UserDefaults = .standard) -> DebugDashboard.Entry {
        DebugDashboard.Entry(title: "Map: teaching", symbol: "hand.point.up.left") {
            DebugListViewController(title: "Map: teaching") { sections(defaults: defaults) }
        }
    }

    static func sections(defaults: UserDefaults) -> [DebugSection] {
        let pinches = min(defaults.integer(forKey: MapEdgeZoomHint.pinchesKey), MapEdgeZoomHint.pinchesBefore)
        let hint = defaults.bool(forKey: MapEdgeZoomHint.key) ? "shown" : "owed"
        return [
            DebugSection(
                title: "Shown once",
                footer: "The edge zoom's glow comes once ever, after your third pinch (#2940).",
                rows: [
                    .info("Pinches", "\(pinches) of \(MapEdgeZoomHint.pinchesBefore)"),
                    .info("Edge zoom hint", hint)
                ]
            ),
            DebugSection(title: nil, rows: [
                .action("Teach again", detail: "Forget the marks: the hint is owed again") {
                    MapEdgeZoomHint.reset(defaults: defaults)
                }
            ])
        ]
    }
}
#endif
