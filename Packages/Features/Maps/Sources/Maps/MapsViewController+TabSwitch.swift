import CoreNavigation
import DesignSystem
import UIKit

// Its swipes (#2842, design doc 0018 § Step 2's tables). The map's interior
// is the canvas's — Mapbox's pan, pinch and rotation, the snapped steps, the
// edge zoom — so every interior slot is blocked, and the tab beside is
// reached from the right edge's strip alone (the owner's decision 1: the
// one declared exception of the grammar, at the app's one width, 28 pt).
// The shell says which tab stands there, and whether the switch is on
// (`-tab-swipe`); this screen names none. It has no leading exit: it is the
// first tab, and its left edge folds into the canvas's block. A pushed map
// keeps the blocks only: its left edge is back (F1), its right edge the
// canvas's.

extension MapsViewController: SwipeDeclaring {
    func swipeTable(at origin: CGPoint) -> SwipeTable {
        Self.swipeTable(isStackRoot: navigationController?.viewControllers.first === self)
    }

    /// The table at its tab's root or pushed. Pure, for tests.
    static func swipeTable(isStackRoot: Bool) -> SwipeTable {
        let canvas = SwipeAnswer.block(reason: "map canvas")
        var table = SwipeTable([.leftward: canvas, .rightward: canvas, .upward: canvas, .downward: canvas])
        if isStackRoot {
            table[.fromTrailingEdge] = .action(SwipeAction(.switchTab(.next), equivalent: .tabBar))
        }
        return table
    }

    /// The right edge's exit, on the Mapbox map with the flag on (`viewDidLoad`).
    func installTabSwitchExit() {
        guard let pull = makeTabSwitchPull(), let mapbox = canvas as? MapboxCanvas else { return }
        mapbox.installTabExit(pull)
    }
}
