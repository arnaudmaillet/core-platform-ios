import CoreNavigation
import DesignSystem
import MapsInterface
import UIKit

/// The second tap on Home (#3241): the map's start is where the person is, as
/// the inbox's is its top. The location button stands in the bar only while
/// it has something to ask.
extension MapsViewController: TabReselectScrolling {
    /// ⚠️ ALLOWED ALREADY, OR NOTHING: `locateTapped` asks iOS or opens
    /// Settings otherwise, which a tap on a tab never does.
    func scrollToTopForTabReselect() {
        guard locatesOnReselect, activeTransition == nil else { return }
        homeTapNotice?.known()
        locateTapped()
    }
}

extension MapsViewController: MapLocateItemProviding {
    var locateBarItem: UIBarButtonItem? {
        guard let permission = locator?.permission, permission != .allowed else { return nil }
        return locateItem.item
    }

    var locatesOnReselect: Bool { locator?.permission == .allowed }

    /// Dresses the button for the permission; the bar takes it in or out.
    func applyLocationPermission() {
        guard let permission = locator?.permission, permission != locateItem.permission else { return }
        locateItem.apply(permission)
        onLocateItemChange?()
        // One bubble more or less beside the name.
        showPlaceTitle()
        sayHomeTapIfDue()
    }

    /// Once, with the map in front of the person.
    func sayHomeTapIfDue() {
        guard locatesOnReselect, viewIfLoaded?.window != nil, presentedViewController == nil,
              navigationController?.topViewController === self, activeTransition == nil,
              homeTapNotice?.takeIfDue() == true else { return }
        Feedback.info(MapHomeTapNotice.message, from: self, id: "map.home-tap")
    }
}
