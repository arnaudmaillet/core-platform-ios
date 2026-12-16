import Foundation

// The three, once decided, stay decided (the owner's device 2026-12-15: at
// launch, untouched, the heard face shrank and grew back every half second,
// "as if stuck between two states — this must never be visible; if the app
// hesitates between two, always decide and select one").
//
// The pick runs again after each of its own changes (a change lays the faces
// again, and a pass at rest asks for a pick): any input the pick's own answer
// moves can swing it back and forth for ever. `PlacementRoomLayouts.pickable`
// removed the input that did; the latch makes any other such loop
// impossible: between two real changes — the camera moved, the viewer
// stepped or freed the map, the posts changed — the pick may move on (a
// picture or a sound coming in), never back to a three it already showed.

extension PlacementTopThree {
    /// The threes shown since the last real change, and the posts' data they
    /// were picked over.
    struct Latch: Sendable, Equatable {
        private var shown: Set<[String]> = []
        private var data: Int?

        /// What the pick shows now: `next`, unless the pick goes back to a
        /// three it showed since the last real change (`inputChanged()`, or
        /// `data`, the posts' version, moved) — then `current` stays: a pick
        /// coming back with nothing changed is hesitating, and the three it
        /// shows stands. Never two states in turn on a still map.
        mutating func settle(_ next: [String], current: [String], data: Int) -> [String] {
            if data != self.data {
                shown.removeAll()
                self.data = data
            }
            shown.insert(current)
            guard next != current, !shown.contains(next) else { return current }
            shown.insert(next)
            return next
        }

        /// Something real changed — the camera moved, the viewer stepped or
        /// freed the map: any three may come again.
        mutating func inputChanged() {
            shown.removeAll()
        }
    }
}
