import DesignSystem
import UIKit

/// What the edge zoom needs from the map (#2668): the camera's zoom and
/// bounds, the band between the bars, whether the map is pushed, whether
/// one of its own gestures runs — and a way to zoom about the visible map's
/// centre. `MapboxCanvas` is the one host (`MapboxCanvas+EdgeZoom`).
@MainActor
protocol MapEdgeZoomHost: AnyObject {
    /// The camera's zoom now.
    var edgeZoomCurrent: Double { get }
    /// The camera's bounds: its minimum zoom, and its maximum (the depth
    /// ceiling of #1907).
    var edgeZoomBounds: ClosedRange<Double> { get }
    /// The strip's band, in the map's view: under the top bar's items,
    /// above the bottom chrome.
    var edgeZoomBand: ClosedRange<CGFloat> { get }
    /// Whether the left strip zooms (not on a pushed map: the back swipe's).
    var edgeZoomLeftEdgeZooms: Bool { get }
    /// Whether a pinch, a pan or a rotation of the map's runs.
    var edgeZoomMapGestureUnderWay: Bool { get }
    /// Sets the camera's zoom about what the viewer looks at: the focused
    /// post with the halo lit (#2808), else the centre of the visible map.
    func edgeZoomApply(_ zoom: Double)
    /// The map starts moving (calm motion, the faces: as for a pinch).
    func edgeZoomWillMove()
    /// The map is at rest again.
    func edgeZoomDidRest()
}

/// The edge zoom (#2668, part 1, `-map-edge-zoom`): a one-thumb zoom along
/// either edge of the Mapbox map.
///
/// - **The gesture** (`MapEdgeZoomRecognizer`): a mostly vertical start in a
///   28 pt strip (`MapEdgeZoomStrips`); up zooms in, one level per 40 pt the thumb travels from
///   where it landed, from any height — the owner's relative model
///   ("comme Snapchat", 2026-12-02). The zoom never jumps at the grab
///   (`MapEdgeZoomTravel`).
/// - **The tape** (`MapEdgeZoomTape`): still ticks the thumb slides along,
///   infinite past the bounds, where the zoom stops (no rubber band) and
///   the thumb's first move back zooms again; the level's name beside the
///   thumb.
/// - **The release**: a short glide (0.25 s, at most 1.5 levels from a
///   flick); the tape fades 0.6 s later. A lift
///   without speed leaves the zoom where it is. Reduce Motion: no glide.
/// - **Haptics**: a tick on each named stop, a firmer one at either end
///   (`MapEdgeZoomDetents`).
/// - **VoiceOver**: one adjustable "Zoom" element, a level per swipe. It is
///   the map's zoom without a gesture (the owner's decision 7, design doc
///   0018 Q6), so it is there WITH OR WITHOUT the flag, Release included:
///   only the thumb's gesture, the ruler's showing and the hint are the
///   flag's (`install(over:gestureOn:holding:)`).
/// - **The first run**: one glow along the right edge, never again.
@MainActor
final class MapEdgeZoomController: NSObject {
    weak var host: (any MapEdgeZoomHost)?
    /// A grab let go, after how long (the usage measure, #2935).
    var onGrabEnded: ((TimeInterval) -> Void)?
    private var grabStart: TimeInterval?
    let recognizer = MapEdgeZoomRecognizer(target: nil, action: nil)
    let ruler: MapEdgeZoomRulerView
    let accessibilityElement = MapEdgeZoomAccessibilityView()
    private let reducesMotion: () -> Bool
    private let clock: () -> TimeInterval
    /// Where the first run's hint is recorded.
    private let hintDefaults: UserDefaults

    /// The ruler fades this long after the zoom has settled.
    static let hideDelay = MapEdgeZoomMotion.hideDelay
    /// A release this long after the last move carries nothing: the thumb
    /// had stopped.
    static let staleVelocity: TimeInterval = 0.1
    /// The velocity's smoothing, seconds.
    static let velocitySmoothing: TimeInterval = 0.05

    private var travel: MapEdgeZoomTravel?
    /// The thumb's height: the tape stands under it (the last one after the
    /// lift).
    private var thumbY: CGFloat = 0
    private var detents: MapEdgeZoomDetents?
    /// The zoom shown: the camera's.
    private(set) var shownZoom: Double = 0
    private var velocity = 0.0
    private var lastSample: (time: TimeInterval, zoom: Double)?
    private var glide: MapEdgeZoomGlide?
    private var hideGeneration = 0
    /// Whether this controller holds the map moving: a grab, or a glide.
    private(set) var isMoving = false
    /// Where a VoiceOver step is heading while it glides: what its value
    /// already reads.
    private var accessibilityTarget: Double?

    /// The hint waits this long after the map appears, so it is seen.
    static let hintDelay: TimeInterval = 0.8

    init(
        reducesMotion: @escaping () -> Bool = { MotionPreference.reducesMotion },
        clock: @escaping () -> TimeInterval = { CACurrentMediaTime() },
        hintDefaults: UserDefaults = .standard
    ) {
        self.reducesMotion = reducesMotion
        self.clock = clock
        self.hintDefaults = hintDefaults
        ruler = MapEdgeZoomRulerView(reducesMotion: reducesMotion)
        super.init()
        recognizer.addTarget(self, action: #selector(handle(_:)))
        recognizer.sideAt = { [weak self] point in self?.strips().side(at: point) }
        recognizer.mapGestureUnderWay = { [weak self] in self?.host?.edgeZoomMapGestureUnderWay ?? false }
        accessibilityElement.value = { [weak self] in
            guard let self, let host else { return "" }
            return MapEdgeZoomScale.levelName(at: accessibilityTarget ?? host.edgeZoomCurrent)
        }
        accessibilityElement.step = { [weak self] levels in self?.step(levels: levels) }
    }

    /// Whether the thumb's gesture is installed (`-map-edge-zoom`). Without
    /// it, VoiceOver's "Zoom" still is (#2842).
    private(set) var hasGesture = false

    /// The thumb's recogniser once installed, for the map's other gestures
    /// to wait on; nil without the flag (one in no view never fails).
    var installedRecognizer: MapEdgeZoomRecognizer? { hasGesture ? recognizer : nil }

    /// Puts the zoom over the map, once: the ruler over `container` and, on
    /// it, VoiceOver's "Zoom" — always (#2842, 0018 Q6: the equivalent of
    /// the map's zoom gestures). With the flag (`gestureView` given), the
    /// thumb's gesture on `gestureView` too, `gestures` (the map's own)
    /// waiting for it to fail, and the first run's hint.
    func install(over container: UIView, gestureOn gestureView: UIView?, holding gestures: [UIGestureRecognizer]) {
        ruler.frame = container.bounds
        ruler.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        ruler.addSubview(accessibilityElement)
        ruler.onLayout = { [weak self] in self?.layout() }
        container.addSubview(ruler)
        guard let gestureView else { return }
        hasGesture = true
        ruler.onWindow = { [weak self] in self?.didAppear() }
        gestureView.addGestureRecognizer(recognizer)
        for gesture in gestures { gesture.require(toFail: recognizer) }
    }

    /// The strips as the host's map has them now.
    func strips() -> MapEdgeZoomStrips {
        MapEdgeZoomStrips(
            bounds: ruler.bounds, band: host?.edgeZoomBand ?? 0...0, leftEdgeZooms: host?.edgeZoomLeftEdgeZooms ?? false
        )
    }

    /// The VoiceOver element sits on the right strip.
    func layout() {
        accessibilityElement.frame = strips().frame(.right)
    }

    /// The map is on screen: the first time ever, one glow along the right
    /// edge (`MapEdgeZoomHint`).
    func didAppear() {
        guard MapEdgeZoomHint.takeTurn(defaults: hintDefaults) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hintDelay) { [weak self] in
            guard let self, let host, ruler.window != nil else { return }
            ruler.playHint(band: host.edgeZoomBand)
        }
    }

    @objc private func handle(_ recognizer: MapEdgeZoomRecognizer) {
        let time = clock()
        switch recognizer.state {
        case .began:
            guard let point = recognizer.trackedLocation(in: ruler) else { return }
            begin(side: recognizer.side ?? .right, atY: point.y, time: time)
        case .changed:
            guard let point = recognizer.trackedLocation(in: ruler) else { return }
            move(toY: point.y, time: time)
        case .ended, .cancelled:
            release(time: time)
        default:
            break
        }
    }

    // MARK: - The grab

    /// A grab on `side` at height `y`: the ruler comes up, the zoom stays.
    func begin(side: MapEdgeZoomSide, atY y: CGFloat, time: TimeInterval) {
        guard let host else { return }
        stopGlide()
        hideGeneration += 1
        let zoom = host.edgeZoomCurrent
        let grab = MapEdgeZoomTravel(startZoom: zoom, startY: y, bounds: host.edgeZoomBounds)
        travel = grab
        detents = MapEdgeZoomDetents(zoom: zoom, limits: grab.limits)
        shownZoom = zoom
        thumbY = y
        velocity = 0
        lastSample = (time, zoom)
        grabStart = time
        holdMoving()
        Haptics.prepare(.tick)
        ruler.show(side: side, tape: MapEdgeZoomTape(
            originY: y, originZoom: zoom, thumbY: y, zoom: zoom, limits: grab.limits, band: host.edgeZoomBand
        ))
    }

    /// The thumb at height `y`.
    func move(toY y: CGFloat, time: TimeInterval) {
        guard var travel else { return }
        thumbY = y
        let zoom = travel.move(toY: y)
        self.travel = travel
        if let last = lastSample, time > last.time {
            let instant = (zoom - last.zoom) / (time - last.time)
            velocity += (instant - velocity) * min(1, (time - last.time) / Self.velocitySmoothing)
        }
        lastSample = (time, zoom)
        show(zoom, limits: travel.limits)
    }

    /// The thumb lifts: the zoom settles, the ruler fades a little later.
    func release(time: TimeInterval) {
        guard let travel else { return }
        self.travel = nil
        if let grabStart { onGrabEnded?(time - grabStart) }
        grabStart = nil
        let still = lastSample.map { time - $0.time > Self.staleVelocity } ?? true
        let target = travel.settleZoom(from: shownZoom, velocity: still ? 0 : velocity, reducesMotion: reducesMotion())
        settle(to: target, limits: travel.limits, showsRuler: true)
    }

    /// Another of the map's moves takes over (a pinch, a fly): the glide
    /// stops where it is.
    func interrupt() {
        guard glide != nil else { return }
        stopGlide()
        accessibilityTarget = nil
        restAndHide(showsRuler: true)
    }

    /// The zoom shown and applied: the bubble's name, the camera inside the
    /// limits, the haptics.
    private func show(_ zoom: Double, limits: ClosedRange<Double>) {
        shownZoom = zoom
        host?.edgeZoomApply(min(max(zoom, limits.lowerBound), limits.upperBound))
        ruler.update(zoom: zoom, thumbY: thumbY)
        for moment in detents?.moments(to: zoom) ?? [] {
            switch moment {
            case .stop: Haptics.play(.tick)
            case .end: Haptics.play(.boundary)
            }
        }
    }

    // MARK: - Settling

    /// Glides to `target` (Reduce Motion: there at once), then rests.
    private func settle(to target: Double, limits: ClosedRange<Double>, showsRuler: Bool) {
        guard !reducesMotion(), abs(target - shownZoom) > 1e-3 else {
            show(target, limits: limits)
            restAndHide(showsRuler: showsRuler)
            return
        }
        let glide = MapEdgeZoomGlide(
            from: shownZoom, to: target, start: clock(), duration: MapEdgeZoomTravel.glideDuration
        ) { [weak self] zoom, done in
            guard let self else { return }
            show(zoom, limits: limits)
            guard done else { return }
            self.glide = nil
            accessibilityTarget = nil
            restAndHide(showsRuler: showsRuler)
        }
        self.glide = glide
        glide.run(clock: clock)
    }

    private func stopGlide() {
        glide?.stop()
        glide = nil
    }

    private func restAndHide(showsRuler: Bool) {
        releaseMoving()
        detents = nil
        guard showsRuler else { return }
        hideGeneration += 1
        let generation = hideGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hideDelay) { [weak self] in
            guard let self, generation == hideGeneration, travel == nil, glide == nil else { return }
            ruler.hide()
        }
    }

    private func holdMoving() {
        guard !isMoving else { return }
        isMoving = true
        host?.edgeZoomWillMove()
    }

    private func releaseMoving() {
        guard isMoving else { return }
        isMoving = false
        host?.edgeZoomDidRest()
    }

    // MARK: - VoiceOver

    /// One level in or out (VoiceOver's swipe up or down), inside the
    /// camera's bounds.
    func step(levels: Double) {
        guard let host, travel == nil else { return }
        stopGlide()
        let from = accessibilityTarget ?? host.edgeZoomCurrent
        let bounds = host.edgeZoomBounds
        let current = host.edgeZoomCurrent
        let limits = min(bounds.lowerBound, current)...max(bounds.upperBound, current)
        let target = min(max(from + levels, limits.lowerBound), limits.upperBound)
        accessibilityTarget = target
        shownZoom = current
        detents = nil
        holdMoving()
        settle(to: target, limits: limits, showsRuler: false)
        if glide == nil { accessibilityTarget = nil }
    }
}

extension MapEdgeZoomController {
    /// `-map-edge-zoom-demo`: a grab mid-way down the right strip, a slide of
    /// 135 pt (about 3.4 levels) over 1.5 s, a 6 s hold, the release — what a
    /// thumb does, for the simulator's captures.
    func playDemo(outward: Bool, points: CGFloat = 135) async {
        guard let host else { return }
        let band = host.edgeZoomBand
        let startY = (band.lowerBound + band.upperBound) / 2
        let from = host.edgeZoomCurrent
        begin(side: .right, atY: startY, time: CACurrentMediaTime())
        for step in 1...max(1, Int(points / 3)) {
            try? await Task.sleep(for: .milliseconds(33))
            let travel = CGFloat(step) * 3
            move(toY: outward ? startY + travel : startY - travel, time: CACurrentMediaTime())
        }
        print(String(
            format: "[edge-zoom] demo held from=%.2f shown=%.2f camera=%.2f level=%@ bubble=%@",
            from, shownZoom, host.edgeZoomCurrent, MapEdgeZoomScale.levelName(at: shownZoom),
            NSCoder.string(for: ruler.bubbleFrame.integral)
        ))
        try? await Task.sleep(for: .seconds(6))
        release(time: CACurrentMediaTime())
        try? await Task.sleep(for: .seconds(1.5))
        print(String(
            format: "[edge-zoom] demo settled camera=%.2f ruler_shown=%d moving=%d",
            host.edgeZoomCurrent, ruler.isShown ? 1 : 0, isMoving ? 1 : 0
        ))
    }
}

/// The zoom's glide: from `from` to `to` over `duration`, eased out (a
/// cubic), one step per frame on a display link.
@MainActor
final class MapEdgeZoomGlide {
    let from: Double
    let to: Double
    let start: TimeInterval
    let duration: TimeInterval
    private let onStep: (Double, Bool) -> Void
    private var link: CADisplayLink?
    private var clock: () -> TimeInterval = { CACurrentMediaTime() }

    init(from: Double, to: Double, start: TimeInterval, duration: TimeInterval,
         onStep: @escaping (Double, Bool) -> Void) {
        self.from = from
        self.to = to
        self.start = start
        self.duration = duration
        self.onStep = onStep
    }

    /// The zoom at `time`, and whether the glide is over.
    func zoom(at time: TimeInterval) -> (zoom: Double, done: Bool) {
        let progress = min(1, max(0, (time - start) / max(duration, 1e-6)))
        let eased = 1 - pow(1 - progress, 3)
        return (from + (to - from) * eased, progress >= 1)
    }

    func run(clock: @escaping () -> TimeInterval) {
        self.clock = clock
        let link = CADisplayLink(
            target: MapEdgeZoomGlideTicker(self), selector: #selector(MapEdgeZoomGlideTicker.tick(_:))
        )
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func tick() {
        let step = zoom(at: clock())
        if step.done { stop() }
        onStep(step.zoom, step.done)
    }

    func stop() {
        link?.invalidate()
        link = nil
    }
}

/// The display link's target, which does not keep the glide.
private final class MapEdgeZoomGlideTicker: NSObject {
    weak var glide: MapEdgeZoomGlide?

    init(_ glide: MapEdgeZoomGlide) {
        self.glide = glide
    }

    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let glide else { return link.invalidate() }
        glide.tick()
    }
}

/// VoiceOver's "Zoom" (#2668): one adjustable element on the right strip —
/// a swipe up zooms in a level, a swipe down out; the value is the level's
/// name. It only speaks: touches go through it to the map.
final class MapEdgeZoomAccessibilityView: UIView {
    var value: () -> String = { "" }
    var step: (Double) -> Void = { _ in }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityLabel = "Zoom"
        accessibilityTraits = .adjustable
        accessibilityIdentifier = "map.edgeZoom"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var accessibilityValue: String? {
        get { value() }
        set {}
    }

    override func accessibilityIncrement() { step(1) }
    override func accessibilityDecrement() { step(-1) }
}

/// The first run's hint (#2668): once per install, the first time the map
/// opens with the flag on. Its record is a plain preference.
enum MapEdgeZoomHint {
    static let key = "maps.edgeZoom.hintShown"

    /// Whether the hint is still owed, and marks it given if so.
    static func takeTurn(defaults: UserDefaults) -> Bool {
        guard !defaults.bool(forKey: key) else { return false }
        defaults.set(true, forKey: key)
        return true
    }
}
