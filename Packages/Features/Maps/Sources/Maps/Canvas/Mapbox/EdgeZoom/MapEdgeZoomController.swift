import DesignSystem
import UIKit

/// What the thumb zooms need from the map (#2668, #2941): the camera's zoom
/// and bounds, the band between the bars, whether one of its own gestures
/// runs — and a way to zoom about what the viewer looks at, or about a
/// point. `MapboxCanvas` is the one host (`MapboxCanvas+EdgeZoom`).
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
    /// Whether a pinch, a pan or a rotation of the map's runs.
    var edgeZoomMapGestureUnderWay: Bool { get }
    /// The heard face's true point on the map now, in the map's view
    /// (#3066): the edge zoom zooms about it. Nil with no face heard.
    var edgeZoomHeardAnchor: CGPoint? { get }
    /// Sets the camera's zoom about `anchor` (the quick zoom's double tap,
    /// or the heard face's point, in the map's view); nil, about the centre
    /// of the visible map.
    func edgeZoomApply(_ zoom: Double, about anchor: CGPoint?)
    /// The map starts moving (calm motion, the faces: as for a pinch), about
    /// `anchor` — the quick zoom's, which frees the map as a pinch does, or
    /// the heard face's, which stays heard (`MapEdgeZoomAnchor.freesTheMap`).
    func edgeZoomWillMove(about anchor: MapEdgeZoomAnchor?)
    /// The map is at rest again.
    func edgeZoomDidRest()
}

/// What a thumb zoom zooms about, in the map's view; none: the centre of
/// the visible map.
enum MapEdgeZoomAnchor: Equatable {
    /// The quick zoom's double tap (#2941): the map freed, as after a pinch.
    case tap(CGPoint)
    /// The heard face's true point, read once at the edge zoom's grab
    /// (#3066): it stays where it is on the screen, and stays heard.
    case heard(CGPoint)

    var point: CGPoint {
        switch self {
        case .tap(let point), .heard(let point): point
        }
    }

    /// Whether the zoom frees the map, as a pinch does: the quick zoom's;
    /// never the zoom about the heard face (#3066: it is what the viewer
    /// zooms on — its halo, tether and sound go on).
    var freesTheMap: Bool {
        if case .heard = self { return false }
        return true
    }
}

/// The thumb zooms (#2668, part 1; the map's own since #2944; #2941): the
/// edge zoom along the Mapbox map's right edge, and the quick zoom — a
/// double tap held, then slid — anywhere on its ground. One scale, one
/// ruler, one direction: up zooms in.
///
/// - **The edge zoom** (`MapEdgeZoomRecognizer`): a start within 16 pt of
///   the right edge, its first 12 pt within 20° of vertical
///   (`MapEdgeZoomStrips`, `MapEdgeZoomStart`); the left edge never zooms
///   (#2941). It zooms about the heard face's true point, read once at the
///   grab, the face staying heard (#3066, the owner's device check
///   2026-12-21: « s'il y a une annotation regardée, zoomer sur sa zone »);
///   with none heard, about the centre of the visible map.
/// - **The quick zoom** (`MapQuickZoomRecognizer`, #2941): about the double
///   tap's point, the map free as after a pinch; Mapbox's own is off (it
///   zooms the other way).
/// - **The travel**: one level per 40 pt the thumb travels from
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
/// - **VoiceOver**: one adjustable "Zoom" element, a level per swipe: the
///   map's zoom without a gesture (the owner's decision 7, design doc 0018
///   Q6).
/// - **The hint**: one glow along the right edge, once ever, after the
///   viewer's third pinch (#2940): that is when a one-thumb zoom is worth
///   knowing — not at the first run.
@MainActor
final class MapEdgeZoomController: NSObject {
    weak var host: (any MapEdgeZoomHost)?
    /// An edge-zoom grab let go, after how long (the usage measure, #2935):
    /// let go within 300 ms, it was an accidental start (#2941). Not the
    /// quick zoom's.
    var onGrabEnded: ((TimeInterval) -> Void)?
    private var grabStart: TimeInterval?
    let recognizer = MapEdgeZoomRecognizer(target: nil, action: nil)
    let quickRecognizer = MapQuickZoomRecognizer(target: nil, action: nil)
    /// What the zoom zooms about, from its grab to its rest: the quick
    /// zoom's tap, or the heard face the edge zoom grabbed on; nil, the
    /// visible centre (VoiceOver's, or no face heard).
    private(set) var anchor: MapEdgeZoomAnchor?
    let ruler: MapEdgeZoomRulerView
    let accessibilityElement = MapEdgeZoomAccessibilityView()
    private let reducesMotion: () -> Bool
    private let clock: () -> TimeInterval
    /// Where the hint and the pinches before it are recorded.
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

    /// The hint waits this long after the pinch ends, so it is seen.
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
        recognizer.startsAt = { [weak self] point in self?.strips().startsZoom(at: point) ?? false }
        recognizer.mapGestureUnderWay = { [weak self] in self?.host?.edgeZoomMapGestureUnderWay ?? false }
        recognizer.quickZoomClaims = { [weak self] point, time in
            self?.quickRecognizer.claims(point, time: time) ?? false
        }
        quickRecognizer.addTarget(self, action: #selector(handleQuick(_:)))
        accessibilityElement.value = { [weak self] in
            guard let self, let host else { return "" }
            return MapEdgeZoomScale.levelName(at: accessibilityTarget ?? host.edgeZoomCurrent)
        }
        accessibilityElement.step = { [weak self] levels in self?.step(levels: levels) }
    }

    /// Puts the zoom over the map, once: the ruler over `container` and, on
    /// it, VoiceOver's "Zoom" (#2842, 0018 Q6: the equivalent of the map's
    /// zoom gestures); the edge zoom's gesture on `gestureView`, `gestures`
    /// (the map's own) waiting for it to fail, and the quick zoom's, which
    /// nothing waits for.
    func install(over container: UIView, gestureOn gestureView: UIView, holding gestures: [UIGestureRecognizer]) {
        ruler.frame = container.bounds
        ruler.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        ruler.addSubview(accessibilityElement)
        ruler.onLayout = { [weak self] in self?.layout() }
        container.addSubview(ruler)
        gestureView.addGestureRecognizer(recognizer)
        gestureView.addGestureRecognizer(quickRecognizer)
        for gesture in gestures { gesture.require(toFail: recognizer) }
    }

    /// The strip as the host's map has it now.
    func strips() -> MapEdgeZoomStrips {
        MapEdgeZoomStrips(bounds: ruler.bounds, band: host?.edgeZoomBand ?? 0...0)
    }

    /// The VoiceOver element sits on the right strip.
    func layout() {
        accessibilityElement.frame = strips().frame
    }

    /// A pinch of the viewer's ended, having zoomed by `zoomChange` levels:
    /// at the third, once ever, one glow along the right edge
    /// (`MapEdgeZoomHint.pinched`, #2940).
    func pinchEnded(zoomChange: Double) {
        guard MapEdgeZoomHint.pinched(zoomChange: zoomChange, defaults: hintDefaults) else { return }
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
            begin(atY: point.y, time: time)
        case .changed:
            guard let point = recognizer.trackedLocation(in: ruler) else { return }
            move(toY: point.y, time: time)
        case .ended, .cancelled:
            release(time: time)
        default:
            break
        }
    }

    @objc private func handleQuick(_ recognizer: MapQuickZoomRecognizer) {
        let time = clock()
        switch recognizer.state {
        case .began:
            guard let point = recognizer.trackedLocation(in: ruler) else { return }
            begin(atY: point.y, time: time, about: recognizer.anchor)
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

    /// A grab with the thumb at height `y`: the ruler comes up on the right,
    /// the zoom stays. `tap` (the map's view): the quick zoom's double tap,
    /// the point it zooms about; nil, the edge zoom's, about the heard face
    /// read now, once (#3066), else the visible centre.
    func begin(atY y: CGFloat, time: TimeInterval, about tap: CGPoint? = nil) {
        guard let host else { return }
        stopGlide()
        let anchor = tap.map(MapEdgeZoomAnchor.tap) ?? host.edgeZoomHeardAnchor.map(MapEdgeZoomAnchor.heard)
        // A glide of the other zoom still holds the map: it rests first.
        if self.anchor != anchor { releaseMoving() }
        self.anchor = anchor
        hideGeneration += 1
        let zoom = host.edgeZoomCurrent
        let grab = MapEdgeZoomTravel(startZoom: zoom, startY: y, bounds: host.edgeZoomBounds)
        travel = grab
        detents = MapEdgeZoomDetents(zoom: zoom, limits: grab.limits)
        shownZoom = zoom
        thumbY = y
        velocity = 0
        lastSample = (time, zoom)
        grabStart = tap == nil ? time : nil
        holdMoving()
        Haptics.prepare(.tick)
        ruler.show(tape: MapEdgeZoomTape(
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
        host?.edgeZoomApply(min(max(zoom, limits.lowerBound), limits.upperBound), about: anchor?.point)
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
        host?.edgeZoomWillMove(about: anchor)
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
        if anchor != nil { releaseMoving() }
        anchor = nil
        accessibilityTarget = target
        shownZoom = current
        detents = nil
        holdMoving()
        settle(to: target, limits: limits, showsRuler: false)
        if glide == nil { accessibilityTarget = nil }
    }
}

extension MapEdgeZoomController {
    /// `-maps-edge-zoom-demo`: a grab mid-way down the right strip, a slide of
    /// 135 pt (about 3.4 levels) over 1.5 s, a 6 s hold, the release — what a
    /// thumb does, for the simulator's captures.
    func playDemo(outward: Bool, points: CGFloat = 135) async {
        guard let host else { return }
        let band = host.edgeZoomBand
        let startY = (band.lowerBound + band.upperBound) / 2
        let from = host.edgeZoomCurrent
        begin(atY: startY, time: CACurrentMediaTime())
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

/// The edge zoom's hint (#2668): once per install, after the viewer's third
/// pinch to zoom (#2940) — taught by playing, never at the first run. Its
/// record and the pinches' count are plain preferences.
enum MapEdgeZoomHint {
    static let key = "maps.edgeZoom.hintShown"
    /// The pinches counted so far, up to `pinchesBefore`.
    static let pinchesKey = "maps.edgeZoom.pinches"
    /// The pinch that brings the hint.
    static let pinchesBefore = 3
    /// A pinch that zoomed less than this, in levels, is not counted: two
    /// fingers that only panned.
    static let pinchZoom = 0.25

    /// A pinch that zoomed by `zoomChange` levels ended: true when it is the
    /// one that brings the hint (marked given then), at most once ever.
    static func pinched(zoomChange: Double, defaults: UserDefaults) -> Bool {
        guard abs(zoomChange) >= pinchZoom, !defaults.bool(forKey: key) else { return false }
        let count = min(defaults.integer(forKey: pinchesKey) + 1, pinchesBefore)
        defaults.set(count, forKey: pinchesKey)
        return count >= pinchesBefore && takeTurn(defaults: defaults)
    }

    /// Whether the hint is still owed, and marks it given if so.
    static func takeTurn(defaults: UserDefaults) -> Bool {
        guard !defaults.bool(forKey: key) else { return false }
        defaults.set(true, forKey: key)
        return true
    }

    /// The hint owed again, the pinches counted from none (the debug
    /// dashboard, to try it again).
    static func reset(defaults: UserDefaults) {
        for key in [key, pinchesKey] { defaults.removeObject(forKey: key) }
    }
}
