import ObjectiveC
import Transitions
import UIKit

// The flight twin's ring (#2773): the colour its face wears on the map, and on
// a page window's edge rather than round the picture; and its outline, the
// face's tile, which the flight tends to (#2949).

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

    /// The face's kind for the rim's rule (#2792, `MapFaceRim`): a media
    /// card's cover, an icon, a text card's author's avatar, or its name.
    var rimKind: MapFaceRim.Kind {
        switch face {
        case .media: .cover
        case .icon: .icon
        case .text: textAvatar != nil ? .avatar : .name
        }
    }

    /// Whether the card wears the rim, as its face on the map does.
    var wearsRim: Bool { MapFaceRim.wearsRim(rimKind) }

    /// The ring, for a page window to draw on its own edge: its colour as worn
    /// now; nil for a face that wears none (an icon).
    var zoomRestingRim: ZoomRestingRim? {
        guard wearsRim else { return nil }
        return ZoomRestingRim(color: ringColor.resolvedColor(with: traitCollection), width: ringView.layer.borderWidth)
    }

    /// In a page window, the window wears the rim: the card's own goes off.
    func zoomCardDidEnterPageWindow() {
        ridesPageWindow = true
        ringView.isHidden = true
    }

    // MARK: - The face's outline (#2949)

    /// The exponent of the map face this card flies from or to (the map's
    /// source sets it: `MapPinZoomSource`), its tile across its whole short
    /// side; nil — a row face, a reveal's card — flies on its corner alone.
    var outlineExponent: CGFloat? {
        get { objc_getAssociatedObject(self, &PinCardFlightRimKey.outlineExponent) as? CGFloat }
        set {
            objc_setAssociatedObject(
                self, &PinCardFlightRimKey.outlineExponent, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
        }
    }

    var zoomRestingOutline: ZoomRestingOutline? { outlineExponent.map(ZoomRestingOutline.init(exponent:)) }

    /// The whole card takes the outline, and its ring follows it: a border
    /// keeps a circular corner, which leaves the tile's diagonal bare on a
    /// large face (its corner sits up to 2 pt inside the circle's there).
    func applyZoomOutline(_ path: CGPath?, size: CGSize) {
        ZoomOutlineLayers.mask(layer, path: path, size: size)
        let rim = ridesPageWindow || !wearsRim ? 0 : ringView.layer.borderWidth
        ZoomOutlineLayers.stroke(ringView.layer, path: path, size: size, width: rim, color: ringView.layer.borderColor)
    }

    // MARK: - What it carries (#2987)

    /// Whether the card is a picture OF WORDS — the heard text tile (#2952),
    /// dressed so by the map's source: a page's words are its own, never an
    /// operand fading over it (`ZoomFlightContent.zoomContentDrawsWords`).
    var flightDrawsWords: Bool {
        get { (objc_getAssociatedObject(self, &PinCardFlightRimKey.flightDrawsWords) as? Bool) ?? false }
        set {
            objc_setAssociatedObject(
                self, &PinCardFlightRimKey.flightDrawsWords, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
        }
    }

    var zoomContentDrawsWords: Bool? { flightDrawsWords ? true : nil }

    /// The heard text tile's words are laid out at the tile's width, not the
    /// page's (#2988): the flight carries the page's words as its other
    /// operand, on the opening and the close, and the tile's fade out
    /// through the ground before them (`ZoomMixedEndsCard`). Placed by the
    /// flight, filling its window, as the tile's media flight always was.
    var zoomContentRelation: ZoomContentRelation { flightDrawsWords ? .differentLayout : .differentKind }
    var zoomContentPlacesItself: Bool? { flightDrawsWords ? false : nil }
}

private enum PinCardFlightRimKey {
    nonisolated(unsafe) static var ridesPageWindow: UInt8 = 0
    nonisolated(unsafe) static var outlineExponent: UInt8 = 0
    nonisolated(unsafe) static var flightDrawsWords: UInt8 = 0
}
