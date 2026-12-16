// ⚠️ THE WHOLE FILE: DEBUG only — the owner's switch to compare the swipe
// pointing the way with the drag it replaced (#2982), removed once tried.
#if DEBUG
import DebugDashboard
import Foundation

/// The debug dashboard's "Map: swipe points the way" (#2982, the owner
/// 2026-12-16): on, the shipped rule — a swipe left steps to the face on the
/// left of the heard one (`MapSnappedNavTuning.pointsTheWay`); off, the drag
/// as before — a swipe left steps to the face on the right. Read at every
/// gesture; remembered across launches; Release always points the way.
@MainActor
public enum MapSwipeWayPanel {
    /// Kept only when off: on is the shipped default, no choice at all.
    static let key = "debug.map.swipeDrags"

    /// The switch's answer, nil: the shipped default.
    static func pointsTheWay(in defaults: UserDefaults = .standard) -> Bool? {
        defaults.bool(forKey: key) ? false : nil
    }

    static func set(pointsTheWay: Bool, in defaults: UserDefaults) {
        if pointsTheWay {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(true, forKey: key)
        }
    }

    public static func entry(defaults: UserDefaults = .standard) -> DebugDashboard.Entry {
        DebugDashboard.Entry(title: "Map: swipe points the way", symbol: "hand.point.right") {
            DebugListViewController(title: "Map: swipe points the way") { sections(defaults: defaults) }
        }
    }

    static func sections(defaults: UserDefaults) -> [DebugSection] {
        let shipped = MapSnappedNavTuning.standard.pointsTheWay
        let toggle = DebugToggle(
            title: "Map: swipe points the way",
            detail: "Off: the drag as before — a swipe left steps to the face on the right",
            isOn: { pointsTheWay(in: defaults) ?? shipped },
            set: { set(pointsTheWay: $0, in: defaults) }
        )
        return [DebugSection(
            title: "One-finger step",
            footer: "On: a swipe left aims at and steps to the face on the left of the heard one, right to the "
                + "right, up to the face above, down to the face below; the ghost thumb and the debug overlay "
                + "follow. Read at the next gesture, remembered across launches (#2982).",
            rows: [.toggle(toggle)]
        )]
    }
}
#endif
