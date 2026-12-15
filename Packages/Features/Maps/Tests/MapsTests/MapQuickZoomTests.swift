import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Maps

// The one-handed quick zoom (#2941): a double tap held, then slid — up zooms
// in, down out, about the double tap's point, on the edge zoom's scale and
// ruler; a double tap that lifts still zooms one level; it never steps or
// scrubs. And the edge zoom's accidental starts, counted (#2935).

/// The map, as the thumb zooms see it.
@MainActor
final class EdgeZoomHostStandIn: MapEdgeZoomHost {
    /// A 560 pt band, as on an iPhone 17 Pro between the bar's items and the
    /// filter pills.
    static let band: ClosedRange<CGFloat> = 120...680

    var zoom: Double
    var bounds: ClosedRange<Double> = 0...22
    var mapGestureUnderWay = false
    private(set) var applied: [Double] = []
    /// The anchor of each zoom applied (nil: the edge zoom's).
    private(set) var anchors: [CGPoint?] = []
    private(set) var willMove = 0
    private(set) var willMoveAnchors: [CGPoint?] = []
    private(set) var didRest = 0

    init(zoom: Double) { self.zoom = zoom }

    var edgeZoomCurrent: Double { zoom }
    var edgeZoomBounds: ClosedRange<Double> { bounds }
    var edgeZoomBand: ClosedRange<CGFloat> { Self.band }
    var edgeZoomMapGestureUnderWay: Bool { mapGestureUnderWay }

    func edgeZoomApply(_ zoom: Double, about anchor: CGPoint?) {
        applied.append(zoom)
        anchors.append(anchor)
        self.zoom = min(max(zoom, bounds.lowerBound), bounds.upperBound)
    }

    func edgeZoomWillMove(about anchor: CGPoint?) {
        willMove += 1
        willMoveAnchors.append(anchor)
    }

    func edgeZoomDidRest() { didRest += 1 }
}

struct MapQuickZoomRuleTests {
    private static let tap = MapQuickZoomRule.Tap(point: CGPoint(x: 200, y: 400), liftedAt: 10)

    /// The first touch: a tap is short and still, anything else is no tap.
    @Test func aFirstTouchIsATapOnlyWhenShortAndStill() {
        let down = CGPoint(x: 200, y: 400)
        #expect(MapQuickZoomRule.tap(down: down, downAt: 0, up: CGPoint(x: 204, y: 403), upAt: 0.12) != nil)
        #expect(MapQuickZoomRule.tap(down: down, downAt: 0, up: down, upAt: 0.45) == nil, "a press")
        #expect(MapQuickZoomRule.tap(down: down, downAt: 0, up: CGPoint(x: 200, y: 420), upAt: 0.1) == nil, "a flick")
    }

    /// The second touch lands soon after, near the tap; else it is a first
    /// touch of its own — a step, a scrub, a pan.
    @Test func theSecondTouchLandsSoonAndNearTheTap() {
        #expect(MapQuickZoomRule.isSecondTouch(at: CGPoint(x: 210, y: 420), time: 10.2, after: Self.tap))
        #expect(!MapQuickZoomRule.isSecondTouch(at: CGPoint(x: 210, y: 420), time: 10.5, after: Self.tap), "too late")
        #expect(!MapQuickZoomRule.isSecondTouch(at: CGPoint(x: 260, y: 400), time: 10.1, after: Self.tap), "too far")
        #expect(!MapQuickZoomRule.isSecondTouch(at: CGPoint(x: 200, y: 400), time: 10.1, after: nil), "no tap")
    }

    /// Held ~0.2 s or slid ~10 pt, the second touch is the quick zoom's;
    /// lifted before, the double tap's (one level in, #2924).
    @Test func theSecondTouchBecomesAQuickZoomOnceHeldOrSlid() {
        #expect(MapQuickZoomRule.verdict(held: 0.1, slid: 4) == .undecided)
        #expect(MapQuickZoomRule.verdict(held: 0.2, slid: 0) == .begin)
        #expect(MapQuickZoomRule.verdict(held: 0.05, slid: 10) == .begin)
        // ⚠️ THE DOUBLE TAP'S QUICK PRESS ENDS WHERE THE HOLD BEGINS: a held
        // second touch that lifts without sliding zooms nothing.
        #expect(MapGroundDoubleTapRecognizer.quickPress == MapQuickZoomRule.holdToBegin)
    }

    /// ⚠️ IT NEVER STEPS OR SCRUBS (#2931): the snapped swipe and long press
    /// refuse a double tap's second touch.
    @MainActor
    @Test func theSnappedSwipeAndPressRefuseTheSecondTouch() {
        let delegate = MapSnappedGestureDelegate()
        let swipe = UIPanGestureRecognizer()
        var claims = false
        delegate.quickZoomClaims = { claims }
        #expect(delegate.gestureRecognizerShouldBegin(swipe), "a first touch steps")
        claims = true
        #expect(!delegate.gestureRecognizerShouldBegin(swipe), "a double tap's second touch never does")
    }

    /// With no tap kept, the recogniser claims no touch: the edge zoom and
    /// the swipe see a first touch.
    @MainActor
    @Test func withNoTapKeptNothingIsClaimed() {
        let quick = MapQuickZoomRecognizer(target: nil, action: nil)
        #expect(quick.lastTap == nil)
        #expect(!quick.claims(CGPoint(x: 200, y: 400), time: 1))
        #expect(!quick.claimsCurrentTouch)
        #expect(!quick.delaysTouchesBegan && !quick.delaysTouchesEnded, "it holds no touch back")
    }
}

@MainActor
struct MapQuickZoomControllerTests {
    /// ⚠️ The controller holds its host weakly: keep both to the end.
    private func controller(zoom: Double) -> (MapEdgeZoomController, EdgeZoomHostStandIn) {
        let host = EdgeZoomHostStandIn(zoom: zoom)
        let suite = "MapQuickZoomControllerTests-\(UUID().uuidString)"
        let controller = MapEdgeZoomController(
            reducesMotion: { true }, hintDefaults: UserDefaults(suiteName: suite) ?? .standard
        )
        controller.host = host
        controller.ruler.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        controller.ruler.layoutIfNeeded()
        return (controller, host)
    }

    /// Up zooms in, down out — Apple's way and the edge zoom's, one level
    /// per 40 pt — about the double tap's point, with the ruler up.
    @Test func upZoomsInAndDownOutAboutTheDoubleTap() {
        let (controller, host) = controller(zoom: 12)
        let tap = CGPoint(x: 150, y: 500)
        withExtendedLifetime((controller, host)) {
            controller.begin(atY: 500, time: 0, about: tap)
            #expect(host.willMoveAnchors == [tap], "free, as after a pinch")
            #expect(controller.ruler.isShown, "the edge zoom's ruler")
            controller.move(toY: 460, time: 0.1)
            #expect(host.zoom == 13, "up 40 pt: one level in")
            controller.move(toY: 580, time: 0.2)
            #expect(host.zoom == 10, "down: out")
            #expect(host.anchors.allSatisfy { $0 == tap }, "about the double tap, every frame")
            controller.release(time: 0.6)
            #expect(host.didRest == 1 && !controller.isMoving)
        }
    }

    /// The edge zoom zooms about the focused post (no anchor), and only its
    /// grabs are measured: one let go within 300 ms is accidental.
    @Test func onlyTheEdgeZoomsGrabsAreMeasured() {
        let (controller, host) = controller(zoom: 12)
        var grabs: [TimeInterval] = []
        controller.onGrabEnded = { grabs.append($0) }
        withExtendedLifetime((controller, host)) {
            controller.begin(atY: 500, time: 0, about: CGPoint(x: 100, y: 300))
            controller.move(toY: 480, time: 0.1)
            controller.release(time: 0.15)
            #expect(grabs.isEmpty, "the quick zoom is not an edge-zoom start")
            controller.begin(atY: 500, time: 1)
            #expect(host.willMoveAnchors.last == .some(nil))
            controller.move(toY: 480, time: 1.1)
            #expect(host.anchors.last == .some(nil), "the edge zoom: about the focused post")
            controller.release(time: 1.2)
            #expect(grabs.count == 1 && abs(grabs[0] - 0.2) < 1e-9)
        }
    }
}

struct MapEdgeZoomAccidentalTests {
    /// #2941 with #2935: an edge-zoom start let go within 300 ms counts as
    /// accidental; above 5 % of starts the owner decides.
    @Test func edgeZoomStartsLetGoWithin300msAreCountedAsAccidental() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        var fold = MapUsageFold(calendar: calendar)
        let start = Date(timeIntervalSince1970: 1_000)
        let adult = MapUsageDimensions(teen: false, dark: false, appVersion: "1.0")
        func record(_ event: MapUsageEvent, _ seconds: TimeInterval) -> MapUsageRecord {
            MapUsageRecord(at: start.addingTimeInterval(seconds), event: event, dimensions: adult)
        }
        var total = fold.fold(record(.sessionStarted, 0))
        total.add(fold.fold(record(.edgeZoomGrabbed(seconds: 0.12), 1)))
        total.add(fold.fold(record(.edgeZoomGrabbed(seconds: 1.4), 2)))
        #expect(total.edgeZoomGrabs == 2 && total.cancelledEdgeZooms == 1)
        let numbers = MapUsageNumbers(tally: total)
        #expect(numbers.accidentalEdgeZooms == 0.5)
        let line = numbers.targets.last
        #expect(line?.title == "Edge zooms let go ≤ 300 ms (accidental)" && line?.met == false)
        var calm = MapUsageTally()
        calm.edgeZoomGrabs = 40
        calm.cancelledEdgeZooms = 2
        #expect(MapUsageNumbers(tally: calm).targets.last?.met == true, "5 %: within the target")
    }
}
