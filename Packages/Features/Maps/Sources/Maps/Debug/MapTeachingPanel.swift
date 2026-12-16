// ⚠️ THE WHOLE FILE: DEBUG only — the reset of the map's "shown once"
// marks (#2940) is a tool to try the teaching again, never part of the
// shipped app.
#if DEBUG
import DebugDashboard
import Foundation

/// The debug dashboard's "Map: teaching" (#2940): what the map has taught —
/// the ghost thumb, the pinches toward the edge zoom's hint, the hint — and
/// one row that forgets it all, so the ghost comes again after four idle
/// seconds and the hint after three more pinches, without reinstalling.
@MainActor
public enum MapTeachingPanel {
    public static func entry(defaults: UserDefaults = .standard) -> DebugDashboard.Entry {
        DebugDashboard.Entry(title: "Map: teaching", symbol: "hand.point.up.left") {
            DebugListViewController(title: "Map: teaching") { sections(defaults: defaults) }
        }
    }

    static func sections(defaults: UserDefaults) -> [DebugSection] {
        let marks = MapTeachingMarks(defaults: defaults)
        let ghost = marks.ghostOwed ? "owed"
            : defaults.bool(forKey: MapTeachingMarks.ghostShownKey) ? "shown" : "never: stepped first"
        let pinches = min(defaults.integer(forKey: MapEdgeZoomHint.pinchesKey), MapEdgeZoomHint.pinchesBefore)
        let hint = defaults.bool(forKey: MapEdgeZoomHint.key) ? "shown" : "owed"
        return [
            DebugSection(
                title: "Shown once",
                footer: "The ghost thumb comes once ever, after 4 s without a touch, unless you step first; the edge "
                    + "zoom's glow after your third pinch (#2940).",
                rows: [
                    .info("Ghost thumb", ghost),
                    .info("Pinches", "\(pinches) of \(MapEdgeZoomHint.pinchesBefore)"),
                    .info("Edge zoom hint", hint)
                ]
            ),
            DebugSection(title: nil, rows: [
                .action("Teach again", detail: "Forget the marks: the ghost and the hint are owed again") {
                    marks.reset()
                }
            ])
        ]
    }
}
#endif
