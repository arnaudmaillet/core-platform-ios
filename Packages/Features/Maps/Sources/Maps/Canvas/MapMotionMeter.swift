import CoreLocation
import QuartzCore
import UIKit

/// How the map moves over one frame (#2621): what the canvas reports through
/// `MapCanvasDelegate.canvas(_:didMove:)` every frame between "starts moving"
/// and "at rest", for the featured post's live pick (`MapLivePick`).
struct MapMotionSample: Equatable, Sendable {
    /// How fast the map moves under the view's centre, in points per second,
    /// smoothed over a few frames (`MapMotionMeter.smoothing`).
    var speed: CGFloat
    /// How fast the zoom changes, in zoom levels (doublings of the scale) per
    /// second, signed: positive zooms in.
    var zoomRate: Double
    /// Two fingers or more on the map: a pinch, or a rotation.
    var isPinching: Bool
    /// A finger on the map: it drives the camera, or holds it.
    var isFingerDown: Bool

    /// Below this, in zoom levels per second, the zoom is not changing.
    static let zoomRateFloor = 0.1

    /// A pinch, or the zoom changing (a pinch's glide, a double tap's zoom, a
    /// fly): no new featured post then.
    var isZooming: Bool { isPinching || abs(zoomRate) > Self.zoomRateFloor }

    static let still = MapMotionSample(speed: 0, zoomRate: 0, isPinching: false, isFingerDown: false)
}

/// Measures the camera's motion every frame while the map moves, for any
/// engine (#2621): it reads only the canvas's own projection — where the
/// coordinate that stood at the view's centre a frame ago is drawn now, and
/// the scale — so MapKit and Mapbox report alike. The engine says when it
/// starts moving (`start()`) and when it rests (`stop()`); in between, a
/// display link samples, and the canvas's delegate hears each sample.
///
/// - **Cheap.** No allocation per frame: a few projections and one struct.
///   The display link exists only while the map moves — nothing at rest.
/// - **Fingers** (`MapFingerWatch`): one, the finger drives or holds the map;
///   two, a pinch or a rotation.
@MainActor
final class MapMotionMeter {
    /// The time constant the speed and the zoom rate are smoothed over: one
    /// frame's jitter (a frame with no camera step, the next with two) does
    /// not read as a stop.
    static let smoothing: TimeInterval = 0.05

    private weak var canvas: (any MapCanvas)?
    /// The fingers on the map's view.
    let fingers = MapFingerWatch()
    private var link: CADisplayLink?
    /// The last frame: when, the coordinate at the view's centre, the scale.
    private var last: (time: CFTimeInterval, centre: CLLocationCoordinate2D, scale: Double)?
    /// The latest sample; nil until the second frame after `start()`.
    private(set) var sample: MapMotionSample?

    init(canvas: any MapCanvas) {
        self.canvas = canvas
    }

    /// Whether the meter samples (between `start()` and `stop()`).
    var isRunning: Bool { link != nil }

    /// Counts the fingers on `view`, the engine's map view.
    func install(on view: UIView) {
        view.addGestureRecognizer(fingers)
    }

    /// The map starts moving: sample every frame.
    func start() {
        last = nil
        sample = nil
        guard link == nil else { return }
        let link = CADisplayLink(target: MapMotionTicker(self), selector: #selector(MapMotionTicker.tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// The map rests: no more samples, and no display link.
    func stop() {
        link?.invalidate()
        link = nil
        last = nil
        sample = nil
    }

    /// One frame at `time` (seconds, media time): measures the motion since
    /// the frame before and tells the canvas's delegate. The first frame
    /// after `start()` only takes its bearings.
    func step(at time: CFTimeInterval) {
        guard let canvas else { return }
        let bounds = canvas.view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        let scale = canvas.zoomScale
        let before = last
        last = (time, canvas.coordinate(for: centre), scale)
        guard let before, time > before.time, scale > 0, before.scale > 0 else { return }
        let elapsed = time - before.time
        let moved = canvas.point(for: before.centre)
        let speed = hypot(moved.x - centre.x, moved.y - centre.y) / CGFloat(elapsed)
        let zoomRate = log2(scale / before.scale) / elapsed
        // The first measure is taken as it is; the next ones blend in.
        let previous = sample
            ?? MapMotionSample(speed: speed, zoomRate: zoomRate, isPinching: false, isFingerDown: false)
        let blend = min(1, elapsed / Self.smoothing)
        let measured = MapMotionSample(
            speed: previous.speed + (speed - previous.speed) * CGFloat(blend),
            zoomRate: previous.zoomRate + (zoomRate - previous.zoomRate) * blend,
            isPinching: fingers.count >= 2,
            isFingerDown: fingers.count > 0
        )
        sample = measured
        canvas.delegate?.canvas(canvas, didMove: measured)
    }
}

/// The display link's target, which does not keep the meter.
private final class MapMotionTicker: NSObject {
    weak var meter: MapMotionMeter?
    init(_ meter: MapMotionMeter) { self.meter = meter }

    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let meter else { return link.invalidate() }
        meter.step(at: link.targetTimestamp)
    }
}

/// Counts the fingers on the map's view, and takes nothing: it never
/// recognizes, never delays a touch and is never stopped by the map's own
/// gestures, so the pan, the pinch and the taps run as if it were not there.
final class MapFingerWatch: UIGestureRecognizer {
    /// The fingers down now.
    var count = 0

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        count += touches.count
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches)
    }

    private func lift(_ touches: Set<UITouch>) {
        count = max(0, count - touches.count)
        // Every finger is up: done with this sequence (it resets for the next).
        if count == 0 { state = .failed }
    }

    override func reset() {
        super.reset()
        count = 0
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
