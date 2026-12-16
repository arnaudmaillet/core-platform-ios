import DesignSystem
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The right strip, the only one (#2941, the review's C10): the edge zoom
/// starts in its bezel half, the tab exit and VoiceOver's "Zoom" use all of
/// it. The left edge never zooms — it is where left-handed flicks start and
/// a pushed map's back swipe. Pure, for tests.
///
/// ⚠️ THE APP'S ONE EDGE WIDTH, 28 pt (`PagedScreenDismissalPolicy.edgeZone`;
/// the owner, 2026-12-11, design doc 0018 Q2 and Q3): the strip is also the
/// tab exit's (`MapboxCanvas+TabExit`), and the swipe contract reads the
/// edge slot at that width (`SwipeSlot.classify`). One number, so a leftward
/// start in the strip is always the edge's.
///
/// ⚠️ THE ZOOM STARTS ONLY FROM THE BEZEL (#2941): within `startWidth` of the
/// screen's edge. A right thumb's flick to step starts a little inside it; a
/// zoom there was the wrong gesture, with a camera move nobody meant.
struct MapEdgeZoomStrips: Equatable {
    static let width: CGFloat = PagedScreenDismissalPolicy.edgeZone
    /// How close to the screen's edge a touch lands to start a zoom: the
    /// bezel side of the strip.
    static let startWidth: CGFloat = 16

    let bounds: CGRect
    /// The band between the bars, in the same space as `bounds`.
    let band: ClosedRange<CGFloat>

    /// Whether `point` lies in the right strip (the tab exit's, and
    /// VoiceOver's element).
    func contains(_ point: CGPoint) -> Bool {
        band.contains(point.y) && point.x <= bounds.maxX && point.x >= bounds.maxX - Self.width
    }

    /// Whether a touch landing at `point` may start the edge zoom: in the
    /// strip, within `startWidth` of the edge.
    func startsZoom(at point: CGPoint) -> Bool {
        contains(point) && point.x >= bounds.maxX - Self.startWidth
    }

    /// The strip's frame.
    var frame: CGRect {
        let height = max(band.upperBound - band.lowerBound, 0)
        return CGRect(x: bounds.maxX - Self.width, y: band.lowerBound, width: Self.width, height: height)
    }
}

/// The grab's first points decide it (#2668, made strict by #2941): the zoom
/// begins once the thumb has travelled `decisionDistance` from where it
/// landed within `maxAngle` of vertical all the way; the moment it has gone
/// further sideways than that cone allows, it is the map's (a step, a scrub,
/// a pan) or the tab exit's. Under that, a lift is a tap: it reaches the
/// face or the bar item under it. Pure, for tests.
struct MapEdgeZoomStart: Equatable {
    enum Verdict: Equatable {
        case undecided
        case begin
        case fail
    }

    /// The first stretch of travel that decides, in points.
    static let decisionDistance: CGFloat = 12
    /// The cone round the vertical the first stretch stays in, in degrees.
    static let maxAngle: Double = 20
    /// The most the thumb may go sideways before the decision: the cone's
    /// half width at `decisionDistance`.
    static var sidewaysLimit: CGFloat { decisionDistance * CGFloat(tan(maxAngle * .pi / 180)) }

    let origin: CGPoint

    func verdict(at point: CGPoint) -> Verdict {
        let dx = abs(point.x - origin.x)
        let dy = abs(point.y - origin.y)
        guard dx <= Self.sidewaysLimit else { return .fail }
        guard hypot(dx, dy) >= Self.decisionDistance else { return .undecided }
        let angle = Double(atan2(dx, dy)) * 180 / .pi
        return angle <= Self.maxAngle ? .begin : .fail
    }
}

/// Whether a grab may start the edge zoom (#2668): ONE ZOOM AT A TIME. A
/// pinch, a pan or a rotation under way keeps the map's; a second finger
/// before the edge zoom has begun gives the touch back to them. Pure, for
/// tests.
enum MapEdgeZoomArbitration {
    static func mayStart(touchCount: Int, mapGestureUnderWay: Bool) -> Bool {
        touchCount == 1 && !mapGestureUnderWay
    }

    /// Whether a map gesture in `state` is under way.
    static func isUnderWay(_ state: UIGestureRecognizer.State) -> Bool {
        state == .began || state == .changed
    }
}

/// The edge zoom's recogniser (#2668): one finger landing in the strip's
/// bezel half (`MapEdgeZoomStrips.startsZoom`), decided by its first points
/// (`MapEdgeZoomStart`). It fails at once anywhere else, so the map's own
/// gestures — which wait for it to fail (`MapboxCanvas.installEdgeZoom`) —
/// are not delayed there. A double tap's second touch is the quick zoom's,
/// never this one's (#2941). Once it has begun, a second finger is ignored:
/// the pinch waits for this to fail, and it never does before the lift.
final class MapEdgeZoomRecognizer: UIGestureRecognizer {
    /// Whether a touch-down point (in the recogniser's view) may start it.
    var startsAt: (CGPoint) -> Bool = { _ in false }
    /// Whether one of the map's gestures is under way.
    var mapGestureUnderWay: () -> Bool = { false }
    /// Whether a touch landing there then is a double tap's second touch:
    /// the quick zoom's (`MapQuickZoomRecognizer.claims`).
    var quickZoomClaims: (CGPoint, TimeInterval) -> Bool = { _, _ in false }
    private var start: MapEdgeZoomStart?
    private weak var tracked: UITouch?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = true
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if tracked != nil {
            // A second finger: before the decision it is a pinch's, after it
            // the edge zoom keeps going alone.
            if state == .possible {
                state = .failed
            } else {
                touches.forEach { ignore($0, for: event) }
            }
            return
        }
        guard let touch = touches.first,
              MapEdgeZoomArbitration.mayStart(touchCount: touches.count, mapGestureUnderWay: mapGestureUnderWay()),
              startsAt(touch.location(in: view)),
              !quickZoomClaims(touch.location(in: view), touch.timestamp)
        else {
            state = .failed
            return
        }
        tracked = touch
        start = MapEdgeZoomStart(origin: touch.location(in: view))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        guard state == .possible else {
            state = .changed
            return
        }
        switch start?.verdict(at: tracked.location(in: view)) ?? .fail {
        case .undecided: break
        case .begin: state = .began
        case .fail: state = .failed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        state = state == .possible ? .failed : .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        state = state == .possible ? .failed : .cancelled
    }

    /// Where the tracked finger is now, in `view`.
    func trackedLocation(in view: UIView?) -> CGPoint? {
        tracked?.location(in: view)
    }

    /// When the tracked finger last moved.
    var trackedTimestamp: TimeInterval? { tracked?.timestamp }

    override func reset() {
        super.reset()
        tracked = nil
        start = nil
    }
}
