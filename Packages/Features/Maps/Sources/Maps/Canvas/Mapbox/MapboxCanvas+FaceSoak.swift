#if DEBUG
import CoreLocation
@preconcurrency import MapboxMaps
import UIKit

// The camera soak's camera and finger (#2725): what `-maps-soak-camera`
// moves and taps with. The tap is the recognizer's own path — the face's
// centre through `faceHit`, the highlight, the canvas's tap — so a hit test
// that refuses a visible face is caught, which a selection (`selectMarker`)
// never could.

extension MapboxCanvas {
    /// What a soak finger on a face came to.
    enum DebugFaceTap: String {
        /// The hit test found the face and the canvas tapped it.
        case opened
        /// A face was drawn and the hit test refused it (logged, `MAPFACES refused`).
        case refused
        /// No face with a post in the drawn frame.
        case offScreen = "off-screen"
    }

    /// The face a finger at the map's centre would find first — the one
    /// nearest it with a post behind it — while a frame of the current
    /// camera is drawn; nil while none is.
    func debugCentralFace() -> MapFaceSlot? {
        guard let slots = faces.slots(camera: map.cameraState) else { return nil }
        let centre = CGPoint(x: mapView.bounds.midX, y: mapView.bounds.midY)
        let away = { (slot: MapFaceSlot) in hypot(slot.centre.x - centre.x, slot.centre.y - centre.y) }
        return slots.filter { !$0.isDot && store.entry($0.id) != nil }.min { away($0) < away($1) }
    }

    /// A finger on the face nearest the centre, as `MapFacesTapRecognizer`
    /// delivers one: touch-down (the highlight), the tap, the release. The
    /// hero's take-off frame is read for the face it opens.
    func debugTapCentralFace() -> (result: DebugFaceTap, hero: Bool) {
        guard let slot = debugCentralFace() else {
            // No fresh frame at all is the dead map's signature: refused.
            guard faces.slots(camera: map.cameraState) != nil else {
                logRefusedTouchDown(at: .zero)
                return (.refused, false)
            }
            return (.offScreen, false)
        }
        // A neighbour under the finger is still a face found: it opens.
        guard let id = faceHit(at: slot.centre), let entry = store.entry(id) else {
            logRefusedTouchDown(at: slot.centre)
            return (.refused, false)
        }
        let hero = markerFrame(for: entry.marker) != nil
        faces.setHighlighted(id)
        delegate?.canvas(self, touchDownOn: entry.marker)
        delegate?.canvas(self, didTap: entry.marker, picture: entry.view.card.imageView.image)
        faces.setHighlighted(nil)
        delegate?.canvas(self, touchEndedOn: entry.marker, cancelled: false)
        return (.opened, hero)
    }

    /// Moves the camera at once — one step of a soak's gesture.
    func debugSetCamera(center: CLLocationCoordinate2D, zoom: Double, bearing: Double, pitch: Double) {
        map.setCamera(to: CameraOptions(center: center, zoom: zoom, bearing: bearing, pitch: pitch))
    }

    /// A soak's gesture begins and ends as a finger's does (`beginMoving` /
    /// `endMoving`): at its end the map rests, and loads the posts of where
    /// it stopped. A camera set with no gesture around it never rests — the
    /// first soak lost every post after its trip round the world.
    func debugGesture(_ began: Bool) {
        began ? beginMoving() : endMoving()
    }

    /// The camera now, for the soak's log.
    var debugCamera: (center: CLLocationCoordinate2D, zoom: Double, bearing: Double, pitch: Double) {
        let camera = map.cameraState
        return (camera.center, Double(camera.zoom), camera.bearing, Double(camera.pitch))
    }
}
#endif
