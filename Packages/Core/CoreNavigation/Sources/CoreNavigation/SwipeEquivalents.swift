import UIKit

// The non-gesture equivalents a swipe table names (#2842, PR C; design doc
// 0018, the owner's decisions 7 and 8): every screen action a swipe performs
// is reachable without it. The tab bar, the back button and VoiceOver's
// escape are UIKit's own; a `.accessibilityAction(name)` becomes a VoiceOver
// custom action here, on the screen's view, beside any it already offers.

public extension SwipeAction {
    /// ↓ at a list's top refreshes it, and VoiceOver's "Refresh" does without
    /// the pull (the owner's decision 8): one name on every refreshable
    /// screen.
    static let refresh = SwipeAction(.refresh, equivalent: .accessibilityAction("Refresh"))
}

public extension SwipeTable {
    /// The actions the table declares, one per kind, in slot order.
    var actions: [SwipeAction] {
        var found: [SwipeAction] = []
        for slot in SwipeSlot.allCases {
            if case .action(let action) = self[slot], !found.contains(where: { $0.kind == action.kind }) {
                found.append(action)
            }
        }
        return found
    }

    /// The VoiceOver custom actions the table names, by name, with their kind.
    var accessibilityActions: [(name: String, kind: SwipeAction.Kind)] {
        actions.compactMap { action in
            guard case .accessibilityAction(let name) = action.equivalent else { return nil }
            return (name, action.kind)
        }
    }
}

public extension SwipeDeclaring where Self: UIViewController {
    /// Offers, on the screen's view, a VoiceOver custom action for each
    /// action of its table whose equivalent is one (decision 8: "Refresh").
    /// `perform` runs the action and says whether it did; the table is read
    /// again at that moment, so an action the screen no longer declares (a
    /// search covering the list) answers false and VoiceOver says so.
    ///
    /// Idempotent: the screen's other custom actions stay, and an action of
    /// the same name is replaced, never doubled. Call it where the table's
    /// resting answer is known (`viewDidLoad`, an appearance).
    func installSwipeEquivalents(perform: @escaping (SwipeAction.Kind) -> Bool) {
        let table = swipeTable(at: CGPoint(x: view.bounds.midX, y: view.bounds.midY))
        let offered = table.accessibilityActions
        let names = Set(offered.map(\.name))
        let kept = (view.accessibilityCustomActions ?? []).filter { !names.contains($0.name) }
        view.accessibilityCustomActions = kept + offered.map { name, kind in
            UIAccessibilityCustomAction(name: name) { [weak self] _ in
                guard let self else { return false }
                let now = swipeTable(at: CGPoint(x: view.bounds.midX, y: view.bounds.midY))
                guard now.accessibilityActions.contains(where: { $0.name == name && $0.kind == kind }) else {
                    return false
                }
                return perform(kind)
            }
        }
    }
}
