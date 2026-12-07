import ObjectiveC
import Transitions
import UIKit

// The flight twin's ring (#2773): the colour its face wears on the map, and on
// a page window's edge rather than round the picture.

extension PinCardView {
    /// Wears exactly `color` at `width` as its ring: the flight's twin takes
    /// the rim its face wears on the map at the tap — the faces' renderer's
    /// colour (`MapboxCanvas.faceRimColor`), the faces' width. Resolved from
    /// the card's own traits — `.systemBackground` — it turned BLACK as the
    /// card flew into the dark page: a black ring at the tap, and a black
    /// sliver round the picture in the flight. A fixed colour resolves to
    /// itself on every trait change.
    func wearRing(color: UIColor, width: CGFloat) {
        ringColor = color
        ringView.layer.borderColor = color.cgColor
        ringView.layer.borderWidth = width
    }

    /// Inside a page window: the window draws the rim, the card's own ring
    /// stays off — whatever re-dresses it meanwhile.
    var ridesPageWindow: Bool {
        get { (objc_getAssociatedObject(self, &PinCardFlightRimKey.ridesPageWindow) as? Bool) ?? false }
        set {
            objc_setAssociatedObject(
                self, &PinCardFlightRimKey.ridesPageWindow, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
        }
    }

    /// The ring, for a page window to draw on its own edge: its colour as worn
    /// now; nil for a face that wears none (an emote).
    var zoomRestingRim: ZoomRestingRim? {
        guard face != .icon else { return nil }
        return ZoomRestingRim(color: ringColor.resolvedColor(with: traitCollection), width: ringView.layer.borderWidth)
    }

    /// In a page window, the window wears the rim: the card's own goes off.
    func zoomCardDidEnterPageWindow() {
        ridesPageWindow = true
        ringView.isHidden = true
    }
}

private enum PinCardFlightRimKey {
    nonisolated(unsafe) static var ridesPageWindow: UInt8 = 0
}
