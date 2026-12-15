import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The one-handed quick zoom's rule (#2941, as in Apple Maps): a tap, then a
/// second touch near it soon after that stays down — held a moment or slid —
/// zooms the map, up in and down out, as the edge zoom does. A second touch
/// that lifts at once is the double tap's (one level in, #2924). Pure, for
/// tests.
///
/// ⚠️ MAPBOX'S OWN QUICK ZOOM GOES THE OTHER WAY: its handler zooms by the
/// finger's travel DOWN (`QuickZoomGestureHandler`: `location.y −
/// initialLocation.y`, one level per 75 pt — Google Maps' direction). It is
/// off (`quickZoomEnabled`), and this one, on the edge zoom's scale, takes
/// its place, so both thumb zooms agree.
enum MapQuickZoomRule {
    /// A first tap is down this long at most…
    static let tapMaxDuration: TimeInterval = 0.3
    /// …and moves this far at most.
    static let tapSlop: CGFloat = 10
    /// The second touch lands this soon after the tap lifted…
    static let secondTouchWindow: TimeInterval = 0.35
    /// …and this close to it.
    static let secondTouchReach: CGFloat = 40
    /// The second touch is the quick zoom's once held this long…
    static let holdToBegin: TimeInterval = 0.2
    /// …or slid this far.
    static let slideToBegin: CGFloat = 10

    /// A first tap: where, and when it lifted.
    struct Tap: Equatable {
        let point: CGPoint
        let liftedAt: TimeInterval
    }

    /// The tap a touch down at `down` (`downAt`) and up at `up` (`upAt`)
    /// was, if it was one.
    static func tap(down: CGPoint, downAt: TimeInterval, up: CGPoint, upAt: TimeInterval) -> Tap? {
        guard upAt - downAt <= tapMaxDuration, hypot(up.x - down.x, up.y - down.y) <= tapSlop else { return nil }
        return Tap(point: up, liftedAt: upAt)
    }

    /// Whether a touch landing at `point` at `time` is the second touch of a
    /// double tap after `tap`.
    static func isSecondTouch(at point: CGPoint, time: TimeInterval, after tap: Tap?) -> Bool {
        guard let tap else { return false }
        let gap = time - tap.liftedAt
        return gap >= 0 && gap <= secondTouchWindow
            && hypot(point.x - tap.point.x, point.y - tap.point.y) <= secondTouchReach
    }

    enum Verdict: Equatable {
        case undecided
        case begin
    }

    /// The second touch, `held` seconds down and `slid` points from where
    /// it landed: the quick zoom's yet?
    static func verdict(held: TimeInterval, slid: CGFloat) -> Verdict {
        held >= holdToBegin || slid >= slideToBegin ? .begin : .undecided
    }
}

/// The quick zoom's recogniser (#2941): it watches every first touch for a
/// tap (`MapQuickZoomRule.tap`) and fails at its lift, keeping the tap; a
/// second touch near it soon after begins once held or slid, and follows
/// that finger until it lifts. A second touch that lifts first fails it:
/// the double tap zooms one level instead.
///
/// ⚠️ IT DELAYS NOTHING: no gesture waits for it to fail, and it never holds
/// a touch back from the view. Its claim on a second touch is read by the
/// others (`claims`): the snapped swipe and long press refuse that touch —
/// a step or a scrub always starts from a first touch — and so does the
/// edge zoom.
final class MapQuickZoomRecognizer: UIGestureRecognizer {
    /// Whether a tap there (in the recogniser's view) may lead to a quick
    /// zoom: the map's ground, not a face (the face opens at the tap).
    var isGround: (CGPoint) -> Bool = { _ in true }
    /// The last tap, kept across touches (not reset).
    private(set) var lastTap: MapQuickZoomRule.Tap?
    private weak var tracked: UITouch?
    private var downPoint: CGPoint = .zero
    private var downAt: TimeInterval = 0
    /// Whether the touch followed is a double tap's second.
    private(set) var isSecondTouch = false
    /// Whether the quick zoom began on the touch sequence that ended last
    /// (or runs now): the double tap's lift then zooms nothing.
    private(set) var tookLastSecondTouch = false
    /// Where the second touch landed: the point the zoom is about.
    private(set) var anchor: CGPoint = .zero
    private var holdTimer: Timer?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = true
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    /// Whether a touch landing at `point` at `time` (in the recogniser's
    /// view) is a double tap's second touch: this recogniser's, whichever
    /// recogniser asks first.
    func claims(_ point: CGPoint, time: TimeInterval) -> Bool {
        if tracked != nil { return isSecondTouch }
        return MapQuickZoomRule.isSecondTouch(at: point, time: time, after: lastTap)
    }

    /// Whether the touch followed now is a double tap's second (the quick
    /// zoom's from its landing, begun or not).
    var claimsCurrentTouch: Bool { tracked != nil && isSecondTouch }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard tracked == nil else {
            // A second finger: before the zoom it is a pinch's, after it the
            // zoom keeps going alone.
            if state == .possible {
                fail()
            } else {
                touches.forEach { ignore($0, for: event) }
            }
            return
        }
        guard let touch = touches.first, touches.count == 1 else { return fail() }
        let point = touch.location(in: view)
        tracked = touch
        downPoint = point
        downAt = touch.timestamp
        tookLastSecondTouch = false
        isSecondTouch = MapQuickZoomRule.isSecondTouch(at: point, time: touch.timestamp, after: lastTap)
        lastTap = nil
        guard isSecondTouch else { return }
        anchor = point
        // In the common modes: a touch may be tracked in another run loop
        // mode than the default one.
        let timer = Timer(timeInterval: MapQuickZoomRule.holdToBegin, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.held() }
        }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        let point = tracked.location(in: view)
        let slid = hypot(point.x - downPoint.x, point.y - downPoint.y)
        guard state == .possible else {
            state = .changed
            return
        }
        guard isSecondTouch else {
            // A first touch that slides is a step's or a pan's.
            if slid > MapQuickZoomRule.tapSlop { fail() }
            return
        }
        if MapQuickZoomRule.verdict(held: tracked.timestamp - downAt, slid: slid) == .begin { begin() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        guard state == .possible else {
            state = .ended
            return
        }
        // A first tap on the ground is kept past the reset: the next touch
        // reads it. A second touch that lifts is the double tap's.
        let tap = isSecondTouch || !isGround(downPoint) ? nil : MapQuickZoomRule.tap(
            down: downPoint, downAt: downAt, up: tracked.location(in: view), upAt: tracked.timestamp
        )
        state = .failed
        lastTap = tap
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        if state == .possible { fail() } else { state = .cancelled }
    }

    /// Where the followed finger is now, in `view`.
    func trackedLocation(in view: UIView?) -> CGPoint? {
        tracked?.location(in: view)
    }

    override func reset() {
        super.reset()
        holdTimer?.invalidate()
        holdTimer = nil
        tracked = nil
        isSecondTouch = false
    }

    private func held() {
        guard state == .possible, tracked != nil, isSecondTouch else { return }
        begin()
    }

    private func begin() {
        holdTimer?.invalidate()
        holdTimer = nil
        tookLastSecondTouch = true
        state = .began
    }

    private func fail() {
        lastTap = nil
        state = .failed
    }
}
