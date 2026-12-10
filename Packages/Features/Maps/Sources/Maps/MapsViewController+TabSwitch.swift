import CoreNavigation
import DesignSystem
import UIKit

// Swiping between the main tabs (#2821, `-tab-swipe`): the map at its tab's
// root is left by its right edge (`MapboxCanvas+TabExit`), to the tab after.
// It has no leading exit: it is the first tab. The shell says which tab
// stands there; this screen names none. A pushed map takes no part.

extension MapsViewController: TabSwitchParticipant {
    var tabSwitchExits: Set<PagerEnd> {
        navigationController?.viewControllers.first === self ? [.trailing] : []
    }

    /// The right edge's exit, on the Mapbox map with the flag on (`viewDidLoad`).
    func installTabSwitchExit() {
        guard let pull = makeTabSwitchPull(), let mapbox = canvas as? MapboxCanvas else { return }
        mapbox.installTabExit(pull)
    }
}
