import CoreGraphics

// The faces of people the viewer knows show their author (#2925,
// `-map-mvp`): the canvas hands each marker's mark to its face
// (`MapFacesScene+Authors`).

extension MapboxCanvas {
    /// `marker`'s face wears `mark` (nil: none), its avatar `picture` the
    /// first time its key is given.
    func setAuthorMark(_ mark: MapFaceAuthorMark?, picture: CGImage?, for marker: any MapMarker) {
        guard let id = store.id(of: marker) else { return }
        faces.setAuthorMark(mark, picture: picture, for: id)
    }

    /// The face in the light, as its marker: the one heard now (#2769),
    /// else the one the halo stands on — the largest of the three, a post
    /// with no sound too (a text post's). What the heard pill reads (#2925).
    var heardMarker: (any MapMarker)? {
        (faces.heardID ?? faces.haloID).flatMap { store.entry($0)?.marker }
    }

    /// The face's tap lets go (#2928): a long press on the face opened its
    /// menu, and the lift that ends it opens nothing.
    func cancelFaceTap() {
        for tap in mapView.gestureRecognizers ?? [] where tap is MapFacesTapRecognizer {
            tap.isEnabled = false
            tap.isEnabled = true
        }
        faces.setHighlighted(nil)
    }
}
