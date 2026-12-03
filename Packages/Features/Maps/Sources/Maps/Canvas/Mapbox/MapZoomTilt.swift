#if DEBUG
import CoreGraphics
import Foundation

/// The tilt that follows the zoom (#2668, part 2, `-map-zoom-tilt`): one rule
/// from the zoom to the camera's pitch. Pure, for tests.
///
/// - **Flat down to Neighbourhood** (zoom 13.5), **45° from Street** (16.5)
///   on; between them a smoothstep, so the tilt starts and ends with no step
///   and no kink (its slope is 0 at both ends, 22.5° a level at its steepest).
/// - **45° at most:** Mapbox's vertical field of view is 36.87°, so the top
///   edge of the view looks 63.4° from straight down at 45° — on the ground,
///   far from the horizon, on every phone's portrait aspect.
/// - **3D buildings only while tilted** (`showsObjects`): Standard's own
///   buildings rise with the zoom from about 15, inside the tilt's span.
enum MapZoomTilt {
    /// Flat at this zoom and below: Neighbourhood (`MapEdgeZoomScale`).
    static let flatThroughZoom = 13.5
    /// The full tilt from this zoom on: Street.
    static let fullFromZoom = 16.5
    /// The full tilt, in degrees.
    static let maxPitch = 45.0
    /// The pitch from which the 3D objects show.
    static let objectsFromPitch = 1.0
    /// A camera this close to the rule's pitch is left alone: no set for a
    /// rounding error, so the rule settles in one step (Mapbox reads 45° back
    /// as 44.992°: its pitch goes through a float in radians).
    static let tolerance = 0.05

    /// The pitch the camera has at `zoom`, in degrees.
    static func pitch(atZoom zoom: Double) -> Double {
        guard zoom.isFinite else { return 0 }
        let unit = min(1, max(0, (zoom - flatThroughZoom) / (fullFromZoom - flatThroughZoom)))
        return maxPitch * unit * unit * (3 - 2 * unit)
    }

    /// The pitch to set a camera at `zoom` and `pitch` to; nil when it
    /// already follows the rule. Flat is exactly flat: a camera zoomed out
    /// past Neighbourhood with a hundredth of a degree left is laid down.
    static func correction(zoom: Double, pitch: Double) -> Double? {
        let wanted = Self.pitch(atZoom: zoom)
        if wanted == 0 { return pitch == 0 ? nil : 0 }
        return abs(wanted - pitch) > tolerance ? wanted : nil
    }

    /// Whether the 3D objects show at `pitch`.
    static func showsObjects(pitch: Double) -> Bool {
        pitch >= objectsFromPitch
    }
}

/// What the tilt rule moves: a camera's zoom and pitch, and the 3D objects.
/// `MapboxCanvas` is the one host (`MapboxCanvas+ZoomTilt`); the tests use a
/// stand-in.
@MainActor
protocol MapZoomTiltCamera: AnyObject {
    var tiltZoom: Double { get }
    var tiltPitch: Double { get }
    /// Sets the pitch, keeping `anchor` (in the map view) where it is; nil
    /// keeps the camera's centre.
    func setTiltPitch(_ pitch: Double, anchor: CGPoint?)
    /// The 3D objects show, or go.
    func setTiltObjects(_ shown: Bool)
}

/// Applies the rule after every camera change, whatever made it — a pinch,
/// the edge zoom, a fly or an ease, an instant move, a cluster opening:
/// one rule, so a zoom always has the same tilt.
///
/// ⚠️ IT ONLY EVER SETS THE PITCH, never the zoom or the centre, so it cannot
/// feed back: the pitch it sets is a function of the zoom, which it leaves as
/// it is, and the camera change that set causes finds nothing to correct.
/// Mapbox's animations are given no pitch of their own (`move(to:)`), so
/// nothing fights it frame by frame.
@MainActor
final class MapZoomTiltDriver {
    private weak var camera: (any MapZoomTiltCamera)?
    /// Whether the 3D objects are shown now; nil until the first change.
    private(set) var objectsShown: Bool?
    /// A pitch set from inside a camera change: the change it causes is ours.
    private var isSetting = false
    /// How many pitch sets the rule made (for the tests and the QA line).
    private(set) var corrections = 0

    init(camera: any MapZoomTiltCamera) {
        self.camera = camera
    }

    /// The camera changed: its pitch follows its zoom, about `anchor` (the
    /// pinch's fingers, so the ground under them stays put); the 3D objects
    /// follow the pitch.
    func cameraChanged(anchor: CGPoint? = nil) {
        guard let camera, !isSetting else { return }
        var pitch = camera.tiltPitch
        if let wanted = MapZoomTilt.correction(zoom: camera.tiltZoom, pitch: pitch) {
            isSetting = true
            camera.setTiltPitch(wanted, anchor: anchor)
            isSetting = false
            corrections += 1
            pitch = wanted
        }
        let shows = MapZoomTilt.showsObjects(pitch: pitch)
        guard shows != objectsShown else { return }
        objectsShown = shows
        camera.setTiltObjects(shows)
    }

    /// The style was loaded again: its configuration starts from the base's,
    /// so the objects are set again on the next change.
    func styleReloaded() {
        objectsShown = nil
        cameraChanged()
    }
}
#endif
