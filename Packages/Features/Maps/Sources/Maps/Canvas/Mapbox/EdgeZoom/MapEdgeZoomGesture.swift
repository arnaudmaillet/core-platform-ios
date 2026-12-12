import DesignSystem
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Which edge a grab is on.
enum MapEdgeZoomSide: Equatable, Sendable {
    case left
    case right
}

/// The two strips the edge zoom listens in (#2668), between the top bar's
/// items and the bottom chrome. On a pushed map the left strip is off: a
/// horizontal start there is the back swipe, and a vertical one must not
/// take it. Pure, for tests.
///
/// ⚠️ THE APP'S ONE EDGE WIDTH, 28 pt (`PagedScreenDismissalPolicy.edgeZone`;
/// the owner, 2026-12-11, design doc 0018 Q2 and Q3): the right strip is
/// also the tab exit's (`MapboxCanvas+TabExit`), and the swipe contract
/// reads the edge slot at that width (`SwipeSlot.classify`). One number, so
/// a leftward start in the strip is always the edge's, a vertical one
/// always the zoom's. It was 22 pt before #2842.
struct MapEdgeZoomStrips: Equatable {
    static let width: CGFloat = PagedScreenDismissalPolicy.edgeZone

    let bounds: CGRect
    /// The band between the bars, in the same space as `bounds`.
    let band: ClosedRange<CGFloat>
    let leftEdgeZooms: Bool

    /// Whether the left strip zooms: only on a map at its stack's root.
    static func leftEdgeZooms(isStackRoot: Bool) -> Bool { isStackRoot }

    /// The strip under `point`, if any.
    func side(at point: CGPoint) -> MapEdgeZoomSide? {
        guard band.contains(point.y), point.x >= bounds.minX, point.x <= bounds.maxX else { return nil }
        if point.x >= bounds.maxX - Self.width { return .right }
        if leftEdgeZooms, point.x <= bounds.minX + Self.width { return .left }
        return nil
    }

    /// The strip's frame on `side` (empty when that side is off).
    func frame(_ side: MapEdgeZoomSide) -> CGRect {
        let height = max(band.upperBound - band.lowerBound, 0)
        switch side {
        case .right:
            return CGRect(x: bounds.maxX - Self.width, y: band.lowerBound, width: Self.width, height: height)
        case .left:
            guard leftEdgeZooms else { return .zero }
            return CGRect(x: bounds.minX, y: band.lowerBound, width: Self.width, height: height)
        }
    }
}

/// The grab's first points decide it (#2668): once the thumb has moved
/// `decisionDistance` from where it landed, a mostly vertical start is the
/// edge zoom and anything else is the map's (its pan, or the back swipe).
/// Under that, a lift is a tap: it reaches the marker, the featured view or
/// the bar item under it. Pure, for tests.
struct MapEdgeZoomStart: Equatable {
    enum Verdict: Equatable {
        case undecided
        case begin
        case fail
    }

    /// The first stretch of movement that decides, in points.
    static let decisionDistance: CGFloat = 8

    let origin: CGPoint

    /// "Mostly vertical": more up or down than sideways (within 45° of
    /// the edge).
    func verdict(at point: CGPoint) -> Verdict {
        let dx = point.x - origin.x
        let dy = point.y - origin.y
        guard hypot(dx, dy) >= Self.decisionDistance else { return .undecided }
        return abs(dy) > abs(dx) ? .begin : .fail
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

/// The edge zoom's recogniser (#2668): one finger landing in a strip
/// (`strips`), decided by its first points (`MapEdgeZoomStart`). It fails at
/// once anywhere else, so the map's own gestures — which wait for it to
/// fail (`MapboxCanvas.installEdgeZoom`) — are not delayed outside the
/// strips. Once it has begun, a second finger is ignored: the pinch waits
/// for this to fail, and it never does before the lift.
final class MapEdgeZoomRecognizer: UIGestureRecognizer {
    /// The strip at a touch-down point (in the recogniser's view).
    var sideAt: (CGPoint) -> MapEdgeZoomSide? = { _ in nil }
    /// Whether one of the map's gestures is under way.
    var mapGestureUnderWay: () -> Bool = { false }
    private(set) var side: MapEdgeZoomSide?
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
              let side = sideAt(touch.location(in: view))
        else {
            state = .failed
            return
        }
        tracked = touch
        self.side = side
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
        side = nil
    }
}
