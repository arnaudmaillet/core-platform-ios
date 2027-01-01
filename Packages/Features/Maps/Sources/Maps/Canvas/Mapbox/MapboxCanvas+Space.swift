import DesignSystem
@preconcurrency import MapboxMaps
import UIKit

// What is written at the foot of the screen, over space once the globe has
// left it (#3137, the owner's version A, 2026-12-23): the row's names
// (`MapFilterBarView`) and Mapbox's (i) turn white there, and so do the zoom
// ruler's ticks (#3264). The tab bar and the buttons don't.

/// What the canvas keeps for them.
struct MapSpaceInks {
    /// The world as the last frame drew it.
    var world = MapSpace.World.flat
    /// The row follows it.
    var onWorld: ((MapSpace.World) -> Void)?
    /// What the (i) stands on; nil: not told yet.
    var infoSide: MapSpace.Side?
}

extension MapboxCanvas {
    /// The (i)'s ink over the map: a secondary grey, the brand's pink read as
    /// an alert. Over space: white in light mode; dark mode's grey is light
    /// already.
    nonisolated static func infoInk(on side: MapSpace.Side) -> UIColor {
        guard side == .space else { return .secondaryLabel }
        return UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.secondaryLabel.resolvedColor(with: traits)
                : UIColor.white.withAlphaComponent(0.75)
        }
    }

    /// A frame was drawn. Nothing to do while the world stands where it did.
    func worldDrawn(_ world: MapSpace.World) {
        guard world != space.world else { return }
        space.world = world
        applyInfoInk(animated: true)
        edgeZoom?.ruler.world = world
        space.onWorld?(world)
    }

    /// The (i) takes the ink of what is behind it.
    func applyInfoInk(animated: Bool) {
        let button = mapView.ornaments.attributionButton
        let side = MapSpace.side(
            at: button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: mapView), of: space.world,
            last: space.infoSide
        )
        let last = space.infoSide
        guard side != last || !animated else { return }
        space.infoSide = side
        let ink = Self.infoInk(on: side)
        guard animated, last != nil, button.window != nil else {
            return button.tintColor = ink
        }
        // It is one small glyph: it fades as a whole, past the edge, and
        // never rests between its two inks.
        UIView.transition(
            with: button, duration: MapRowNameView.followDuration,
            options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState]
        ) {
            button.tintColor = ink
        }
    }
}

extension MapsViewController {
    /// The row's names follow the globe's edge, once (`configureMapView`).
    func installSpaceInks() {
        guard let mapbox = canvas as? MapboxCanvas else { return }
        filterBar.follow(mapbox.space.world, in: view)
        mapbox.space.onWorld = { [weak self] world in
            guard let self else { return }
            filterBar.follow(world, in: view)
            placeTitleFollows(world)
        }
    }
}
