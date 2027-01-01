import CoreGraphics
import DesignSystem
import Foundation
import Testing
import UIKit
@testable import Maps

// The edge zoom (#2668, part 1): the stops and ticks, the
// thumb's travel relative to the grab (the owner's model, 2026-12-02: "comme
// Snapchat"), the tape under the thumb, the release, the haptics, the
// gesture's arbitration and VoiceOver's Zoom. None of it needs a Mapbox map:
// the controller drives a stand-in host.

/// A 560 pt band, as on an iPhone 17 Pro between the bar's items and the
/// filter pills.
private let band: ClosedRange<CGFloat> = 120...680
/// Mapbox's own zoom range: the camera's bounds with no depth ceiling.
private let bounds: ClosedRange<Double> = 0...22

struct MapEdgeZoomScaleTests {
    /// The label's glyph (#2693, the owner's family): World, Country, City
    /// and Street have theirs; Region and Neighbourhood show the name alone.
    @Test func theNamedDepthsWearTheOwnersGlyphs() {
        #expect(MapEdgeZoomScale.symbol(ofLevel: "World") == .world)
        #expect(MapEdgeZoomScale.symbol(ofLevel: "Country") == .country)
        #expect(MapEdgeZoomScale.symbol(ofLevel: "City") == .city)
        #expect(MapEdgeZoomScale.symbol(ofLevel: "Street") == .street)
        #expect(MapEdgeZoomScale.symbol(ofLevel: "Region") == nil)
        #expect(MapEdgeZoomScale.symbol(ofLevel: "Neighbourhood") == nil)
    }

    @Test func theNamedStopsSitAtTheirMapboxZoomsInOrder() {
        #expect(MapEdgeZoomScale.stops.map(\.name) == ["World", "Country", "Region", "City", "Neighbourhood", "Street"])
        #expect(MapEdgeZoomScale.stops.map(\.zoom) == [1.5, 4.5, 7, 10.5, 13.5, 16.5])
    }

    @Test func theLevelsNameIsTheNearestStop() {
        #expect(MapEdgeZoomScale.levelName(at: 0) == "World")
        #expect(MapEdgeZoomScale.levelName(at: 3.2) == "Country")
        #expect(MapEdgeZoomScale.levelName(at: 6.2) == "Region")
        #expect(MapEdgeZoomScale.levelName(at: 10.5) == "City")
        #expect(MapEdgeZoomScale.levelName(at: 13) == "Neighbourhood")
        #expect(MapEdgeZoomScale.levelName(at: 15.2) == "Street")
        #expect(MapEdgeZoomScale.levelName(at: 22) == "Street")
    }

    @Test func theRulerHasATickEveryHalfLevel() {
        #expect(MapEdgeZoomScale.tickPitch == 20)
    }
}

struct MapEdgeZoomTravelTests {
    /// ⚠️ THE ZOOM NEVER JUMPS AT THE GRAB, wherever the thumb lands.
    @Test func theZoomAtTouchDownIsUnchangedWhateverTheGrabHeight() {
        for zoom in [0.0, 3.3, 10.5, 17.9, 22] {
            for y: CGFloat in [121, 200, 400, 640, 679] {
                var travel = MapEdgeZoomTravel(startZoom: zoom, startY: y, bounds: bounds)
                #expect(travel.move(toY: y) == zoom, "zoom \(zoom) grabbed at \(y)")
            }
        }
    }

    /// One level per 40 pt of travel, the same from any grab height and any
    /// zoom; up zooms in.
    @Test func fortyPointsAreOneLevelFromAnyGrabHeight() {
        #expect(MapEdgeZoomTravel.pointsPerLevel == 40)
        for zoom in [4.0, 10.5, 15] {
            for y: CGFloat in [160, 300, 400, 520, 640] {
                var travel = MapEdgeZoomTravel(startZoom: zoom, startY: y, bounds: bounds)
                #expect(abs(travel.move(toY: y - 40) - (zoom + 1)) < 1e-9, "up from \(zoom) at \(y)")
                #expect(abs(travel.move(toY: y + 40) - (zoom - 1)) < 1e-9, "down from \(zoom) at \(y)")
                #expect(abs(travel.move(toY: y - 100) - (zoom + 2.5)) < 1e-9)
            }
        }
    }

    /// ⚠️ FROZEN AT THE BOUNDS ("rendre le rail infini"): no rubber band, no
    /// overshoot — the zoom holds at the bound however far the thumb goes.
    @Test func theZoomHoldsAtItsBoundWithNoOvershoot() {
        var travel = MapEdgeZoomTravel(startZoom: 21, startY: 400, bounds: bounds)
        #expect(travel.move(toY: 360) == 22)
        for y: CGFloat in [340, 300, 200, -4000] {
            #expect(travel.move(toY: y) == 22, "at \(y)")
        }
        var low = MapEdgeZoomTravel(startZoom: 1, startY: 400, bounds: bounds)
        #expect(low.move(toY: 440) == 0)
        #expect(low.move(toY: 4000) == 0)
    }

    /// The thumb's first move back zooms again: no dead zone for the
    /// distance it went past the bound.
    @Test func reversingAtABoundReAnchorsWithNoDeadZone() {
        var travel = MapEdgeZoomTravel(startZoom: 21, startY: 400, bounds: bounds)
        _ = travel.move(toY: 360)
        _ = travel.move(toY: 200)
        #expect(travel.move(toY: 210) == 21.75)
        #expect(travel.move(toY: 250) == 20.75)
        var low = MapEdgeZoomTravel(startZoom: 1, startY: 400, bounds: bounds)
        _ = low.move(toY: 700)
        #expect(low.move(toY: 680) == 0.5)
    }

    /// The depth ceiling (#1907) is the top.
    @Test func theDepthCeilingIsTheTopOfTheTravel() {
        var travel = MapEdgeZoomTravel(startZoom: 4, startY: 400, bounds: 0...5.2)
        #expect(travel.limits == 0...5.2)
        #expect(travel.move(toY: 300) == 5.2)
    }

    /// A zoom past the bounds widens the limits instead of jumping.
    @Test func aZoomPastTheBoundsWidensTheLimitsInsteadOfJumping() {
        var travel = MapEdgeZoomTravel(startZoom: 6, startY: 300, bounds: 0...5.2)
        #expect(travel.limits == 0...6)
        #expect(travel.move(toY: 300) == 6)
        #expect(travel.move(toY: 340) == 5)
    }

    @Test func theReleaseCarriesAtMostALevelAndAHalf() {
        let travel = MapEdgeZoomTravel(startZoom: 10, startY: 400, bounds: bounds)
        #expect(travel.settleZoom(from: 10, velocity: 100, reducesMotion: false) == 11.5)
        #expect(travel.settleZoom(from: 10, velocity: -100, reducesMotion: false) == 8.5)
        #expect(abs(travel.settleZoom(from: 10, velocity: 5, reducesMotion: false) - 10.6) < 1e-9)
        // A lift without speed leaves the zoom where it is.
        #expect(travel.settleZoom(from: 12.3, velocity: 0, reducesMotion: false) == 12.3)
        #expect(travel.settleZoom(from: 10, velocity: 100, reducesMotion: true) == 10)
        #expect(travel.settleZoom(from: 21.5, velocity: 40, reducesMotion: false) == 22)
        #expect(travel.settleZoom(from: 0.2, velocity: -40, reducesMotion: false) == 0)
    }
}

/// The tape: laid at touch-down with a tick under the thumb, which carries it
/// along the whole band.
struct MapEdgeZoomTapeTests {
    private func tape(thumbY: CGFloat = 400, zoom: Double = 10.5) -> MapEdgeZoomTape {
        MapEdgeZoomTape(originY: 400, originZoom: 10.5, thumbY: thumbY, zoom: zoom, band: band)
    }

    /// The owner on the device, 2027-01-01: the ruler moves with the finger.
    @Test func theThumbCarriesTheTape() {
        // A zoom between two half levels: a tick is under the thumb all the same.
        var travel = MapEdgeZoomTravel(startZoom: 10.3, startY: 400, bounds: 0...22)
        let laid = MapEdgeZoomTape(originY: 400, originZoom: 10.3, thumbY: 400, zoom: 10.3, band: band)
        #expect(laid.marks().first { $0.index == 0 }?.y == 400)
        for thumb: CGFloat in [393, 377, 340, 410, 455] {
            let moved = laid.moved(thumbY: thumb, zoom: travel.move(toY: thumb))
            guard let held = moved.marks().first(where: { $0.index == 0 }) else {
                Issue.record("the thumb's tick is gone at \(thumb)")
                return
            }
            #expect(abs(held.y - thumb) < 1e-6, "the tick slid off the thumb at \(thumb)")
        }
    }

    /// At a bound the zoom stops, and the tape with it; the first move back
    /// carries it again.
    @Test func theTapeStopsAtABoundWithTheZoom() throws {
        var travel = MapEdgeZoomTravel(startZoom: 21, startY: 400, bounds: 0...22)
        let laid = MapEdgeZoomTape(originY: 400, originZoom: 21, thumbY: 400, zoom: 21, band: band)
        func heldY(_ thumb: CGFloat) throws -> CGFloat {
            let moved = laid.moved(thumbY: thumb, zoom: travel.move(toY: thumb))
            return try #require(moved.marks().first { $0.index == 0 }).y
        }
        let atTheBound = try heldY(360), past = try heldY(300), back = try heldY(310)
        #expect(abs(atTheBound - 360) < 1e-6)
        #expect(abs(past - 360) < 1e-6)
        #expect(abs(back - 370) < 1e-6)
    }

    /// The whole band, wherever the thumb is: the same even row, fading at its
    /// two ends only.
    @Test func theTapeFillsTheBandWhereverTheThumbIs() {
        let inside = (band.lowerBound + 24)...(band.upperBound - 24)
        for zoom in [-3, 0, 4.2, 10.5, 11.13, 22] {
            let marks = tape(zoom: zoom).marks()
            #expect((28...29).contains(marks.count), "\(marks.count) at \(zoom)")
            #expect(marks.allSatisfy { band.contains($0.y) })
            #expect(marks.filter { inside.contains($0.y) }.allSatisfy { $0.fade == 1 })
            #expect(zip(marks, marks.dropFirst()).allSatisfy { abs($0.y - $1.y - MapEdgeZoomScale.tickPitch) < 1e-6 })
            #expect((marks.first?.y ?? 0) > band.upperBound - 20 && (marks.last?.y ?? 999) < band.lowerBound + 20)
        }
    }
}

struct MapEdgeZoomDetentsTests {
    @Test func crossingANamedStopTicksOnceEitherWay() {
        var detents = MapEdgeZoomDetents(zoom: 10, limits: 1...18)
        #expect(detents.moments(to: 10.4) == [])
        #expect(detents.moments(to: 10.6) == [.stop("City")])
        #expect(detents.moments(to: 10.9) == [])
        #expect(detents.moments(to: 10.2) == [.stop("City")])
    }

    @Test func twoStopsCrossedInOneFrameAreOneTick() {
        var detents = MapEdgeZoomDetents(zoom: 6, limits: 1...18)
        #expect(detents.moments(to: 14) == [.stop("Neighbourhood")])
        #expect(detents.moments(to: 4) == [.stop("Country")])
    }

    @Test func eitherEndPlaysOnceUntilTheZoomComesBack() {
        var detents = MapEdgeZoomDetents(zoom: 17, limits: 1...18)
        #expect(detents.moments(to: 18) == [.end])
        #expect(detents.moments(to: 18.2) == [])
        #expect(detents.moments(to: 17.99) == [])
        #expect(detents.moments(to: 17.5) == [])
        #expect(detents.moments(to: 18.1) == [.end])
        var low = MapEdgeZoomDetents(zoom: 2, limits: 1...18)
        #expect(low.moments(to: 1.6) == [])
        #expect(low.moments(to: 0.9) == [.stop("World"), .end])
    }
}

struct MapEdgeZoomGestureTests {
    /// #2941: the first 12 pt stay within 20° of vertical all the way, or
    /// the touch is the map's (a pan).
    @Test func aStartStraightUpOrDownBeginsAndADiagonalOneFails() {
        let start = MapEdgeZoomStart(origin: CGPoint(x: 395, y: 400))
        #expect(start.verdict(at: CGPoint(x: 395, y: 388)) == .begin, "straight up")
        #expect(start.verdict(at: CGPoint(x: 391, y: 412)) == .begin, "down, 18° off")
        // Diagonal: past the cone, decided before 12 pt.
        #expect(start.verdict(at: CGPoint(x: 389, y: 394)) == .fail, "45°")
        #expect(start.verdict(at: CGPoint(x: 390, y: 413)) == .fail, "21°")
        #expect(start.verdict(at: CGPoint(x: 386, y: 400)) == .fail, "sideways")
        // Under 12 pt and inside the cone: still a tap, for the face.
        #expect(start.verdict(at: CGPoint(x: 394, y: 391)) == .undecided)
        #expect(MapEdgeZoomStart.decisionDistance == 12 && MapEdgeZoomStart.maxAngle == 20)
    }

    /// #2941: one strip, the right one, 28 pt (the app's one edge width,
    /// 0018 Q2) for the tab exit and VoiceOver; the zoom starts only in its
    /// 16 pt bezel half. The left edge never zooms.
    @Test func theZoomStartsOnlyFromTheRightBezelBetweenTheBars() {
        let strips = MapEdgeZoomStrips(bounds: CGRect(x: 0, y: 0, width: 402, height: 874), band: band)
        #expect(strips.startsZoom(at: CGPoint(x: 401, y: 400)))
        #expect(strips.startsZoom(at: CGPoint(x: 386, y: 400)), "16 pt from the edge")
        #expect(!strips.startsZoom(at: CGPoint(x: 385, y: 400)), "a little inside: a step's start")
        #expect(!strips.startsZoom(at: CGPoint(x: 375, y: 400)))
        #expect(strips.contains(CGPoint(x: 375, y: 400)), "still the strip: the tab exit's")
        #expect(!strips.contains(CGPoint(x: 373, y: 400)))
        // The left edge: nothing, root or pushed.
        for x: CGFloat in [0, 6, 16, 27] {
            #expect(!strips.startsZoom(at: CGPoint(x: x, y: 400)))
            #expect(!strips.contains(CGPoint(x: x, y: 400)))
        }
        // Above the band: the bar's items; below: the pills and the tab bar.
        #expect(!strips.startsZoom(at: CGPoint(x: 395, y: 100)))
        #expect(!strips.startsZoom(at: CGPoint(x: 395, y: 700)))
        #expect(strips.frame == CGRect(x: 374, y: 120, width: 28, height: 560))
    }

    /// ⚠️ ONE ZOOM AT A TIME: a pinch under way keeps the map; a second
    /// finger is the pinch's.
    @Test func aPinchUnderWayOrASecondFingerKeepsTheEdgeZoomOff() {
        #expect(MapEdgeZoomArbitration.mayStart(touchCount: 1, mapGestureUnderWay: false))
        #expect(!MapEdgeZoomArbitration.mayStart(touchCount: 2, mapGestureUnderWay: false))
        #expect(!MapEdgeZoomArbitration.mayStart(touchCount: 1, mapGestureUnderWay: true))
        #expect(MapEdgeZoomArbitration.isUnderWay(.began))
        #expect(MapEdgeZoomArbitration.isUnderWay(.changed))
        #expect(!MapEdgeZoomArbitration.isUnderWay(.possible))
        #expect(!MapEdgeZoomArbitration.isUnderWay(.ended))
        #expect(!MapEdgeZoomArbitration.isUnderWay(.failed))
    }

    @Test func theFirstRunsHintIsOwedOnce() {
        let suite = "MapEdgeZoomHintTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(MapEdgeZoomHint.takeTurn(defaults: defaults))
        #expect(!MapEdgeZoomHint.takeTurn(defaults: defaults))
    }
}

@MainActor
struct MapEdgeZoomControllerTests {
    /// ⚠️ The controller holds its host weakly: keep both to the end.
    private func controller(
        zoom: Double, reducesMotion: Bool = true
    ) -> (MapEdgeZoomController, EdgeZoomHostStandIn) {
        let host = EdgeZoomHostStandIn(zoom: zoom)
        let suite = "MapEdgeZoomControllerTests-\(UUID().uuidString)"
        let controller = MapEdgeZoomController(
            reducesMotion: { reducesMotion }, hintDefaults: UserDefaults(suiteName: suite) ?? .standard
        )
        controller.host = host
        controller.ruler.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        controller.ruler.layoutIfNeeded()
        return (controller, host)
    }

    @Test func theGrabMovesNothingAndTheDragZoomsAboutTheGrab() {
        let (controller, host) = controller(zoom: 10.5)
        withExtendedLifetime((controller, host)) {
            controller.begin(atY: 600, time: 0)
            #expect(host.applied.isEmpty)
            #expect(host.willMove == 1)
            #expect(controller.ruler.isShown)
            controller.move(toY: 600, time: 0.01)
            #expect(host.applied == [10.5])
            controller.move(toY: 560, time: 0.02)
            #expect(host.zoom == 11.5)
            controller.move(toY: 640, time: 0.03)
            #expect(host.zoom == 9.5)
            controller.release(time: 0.5)
            #expect(host.didRest == 1)
            #expect(!controller.isMoving)
        }
    }

    /// #3237: the ruler leaves at the lift, its name the thumb's last, while
    /// the glide runs on through another level; the map rests at its end.
    @Test func theRulerLeavesAtTheLiftWhileTheZoomGlidesOn() throws {
        var now: TimeInterval = 0
        let host = EdgeZoomHostStandIn(zoom: 10.5)
        let controller = MapEdgeZoomController(reducesMotion: { false }, clock: { now })
        controller.host = host
        controller.ruler.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        controller.ruler.layoutIfNeeded()
        try withExtendedLifetime(host) {
            controller.begin(atY: 400, time: 0)
            for step in 1...6 {
                now = Double(step) / 60
                controller.move(toY: 400 + CGFloat(step) * 11, time: now)
            }
            #expect(controller.ruler.isShown, "the finger down")
            let name = controller.ruler.bubbleText
            controller.release(time: now)
            let glide = try #require(controller.glide)
            #expect(!controller.ruler.isShown && host.didRest == 0)
            #expect(MapEdgeZoomScale.levelName(at: glide.to) != name, "the flick crosses a level")
            now += glide.duration / 2
            glide.tick()
            #expect(host.didRest == 0 && !controller.ruler.isShown)
            // A grab on the way brings the ruler back, and the map never rested.
            controller.begin(atY: 500, time: now)
            #expect(controller.ruler.isShown && controller.glide == nil && host.didRest == 0)
            let back = controller.ruler.bubbleText
            controller.move(toY: 511, time: now + 0.016)
            controller.release(time: now + 0.016)
            now += 1
            try #require(controller.glide).tick()
            #expect(host.didRest == 1 && !controller.isMoving && controller.glide == nil)
            #expect(controller.ruler.bubbleText == back && !controller.ruler.isShown)
        }
    }

    /// The camera stays inside its bounds; the ruler shows the band.
    @Test func pastTheEndTheCameraHoldsAtItsBound() {
        let (controller, host) = controller(zoom: 17)
        withExtendedLifetime((controller, host)) {
            controller.begin(atY: 400, time: 0)
            controller.move(toY: -600, time: 0.1)
            #expect(host.applied.last == 22)
            // No overshoot: the tape is frozen at the bound.
            #expect(controller.shownZoom == 22)
            controller.release(time: 0.5)
            #expect(host.zoom == 22)
            #expect(controller.shownZoom == 22)
        }
    }

    @Test func theHapticsTickOnEachNamedStopAndFirmerAtTheEnd() {
        let (controller, host) = controller(zoom: 10)
        let recorder = HapticRecorder()
        var now: TimeInterval = 0
        recorder.clock = { now }
        withExtendedLifetime((controller, host)) {
            Haptics.$recorder.withValue(recorder) {
                controller.begin(atY: 600, time: 0)
                // 10 → 10.5 (City), 14 (Neighbourhood), 17.5 (Street), 22.5 (the end).
                for y: CGFloat in [590, 580, 560, 520, 440, 360, 300, 200, 100, 0, -100] {
                    now += 1
                    controller.move(toY: y, time: now)
                }
                controller.release(time: now + 1)
            }
        }
        #expect(recorder.prepared.contains(.tick))
        #expect(recorder.played == [.tick, .tick, .tick, .boundary], "\(recorder.played)")
    }

    @Test func thePinchFirstAndTheRightBezelOnlyReachTheRecogniser() {
        let (controller, host) = controller(zoom: 10)
        withExtendedLifetime((controller, host)) {
            #expect(!controller.recognizer.mapGestureUnderWay())
            host.mapGestureUnderWay = true
            #expect(controller.recognizer.mapGestureUnderWay())
            #expect(!controller.recognizer.startsAt(CGPoint(x: 6, y: 400)), "the left edge never zooms")
            #expect(!controller.recognizer.startsAt(CGPoint(x: 380, y: 400)))
            #expect(controller.recognizer.startsAt(CGPoint(x: 396, y: 400)))
            controller.layout()
            #expect(controller.accessibilityElement.frame.minX == 374, "VoiceOver's Zoom on the right strip")
        }
    }

    @Test func theTapeAndTheBubbleFollowTheThumb() {
        let (controller, host) = controller(zoom: 10.5)
        withExtendedLifetime((controller, host)) {
            controller.begin(atY: 500, time: 0)
            let ruler = controller.ruler
            ruler.settle()
            #expect(ruler.bubbleText == "City")
            #expect(ruler.bubbleIsShown)
            #expect(abs(ruler.bubbleFrame.maxX - (402 - MapEdgeZoomRulerView.bubbleInset)) < 1e-6)
            #expect(abs(ruler.bubbleFrame.midY - 500) < 1e-6)
            #expect(ruler.bubbleFrame.height >= MapEdgeZoomRulerView.bubbleHeight)
            // An even row (#3264): under the thumb as away from it.
            let under = ruler.tickInk(0)
            let away = ruler.tickInk(3)
            #expect(under?.frame.size == CGSize(width: MapEdgeZoomScale.tickLength, height: MapEdgeZoomScale.tickWidth))
            #expect(under?.frame.size == away?.frame.size && under?.opacity == away?.opacity)
            #expect(under?.frame.maxX == 402 - MapEdgeZoomRulerView.edgeInset)
            #expect(abs((under?.frame.midY ?? 0) - 500) < 1e-6)
            // The thumb moves up a level: it takes the tape along, the bubble follows.
            controller.move(toY: 460, time: 0.1)
            ruler.settle()
            #expect(abs((ruler.tickInk(0)?.frame.midY ?? 0) - 460) < 1e-6)
            #expect(abs((ruler.tickInk(-2)?.frame.midY ?? 0) - 500) < 1e-6)
            #expect(abs(ruler.bubbleFrame.midY - 460) < 1e-6)
            #expect(ruler.tape?.zoom == 11.5)
        }
    }

    /// At the bound the tape stops and the thumb slides on, the end plays
    /// once, and the first move back zooms again.
    @Test func atTheBoundTheTapeIsFrozenAndTheThumbsFirstMoveBackZooms() {
        let (controller, host) = controller(zoom: 21)
        let recorder = HapticRecorder()
        var now: TimeInterval = 0
        recorder.clock = { now }
        withExtendedLifetime((controller, host)) {
            Haptics.$recorder.withValue(recorder) {
                controller.begin(atY: 400, time: 0)
                for y: CGFloat in [380, 360, 340, 320, 300] {
                    now += 1
                    controller.move(toY: y, time: now)
                }
                #expect(host.zoom == 22)
                // The end plays once, however far the thumb slides past it.
                #expect(recorder.played.filter { $0 == .boundary }.count == 1, "\(recorder.played)")
                let ruler = controller.ruler
                ruler.settle()
                // The tick held stays where the thumb reached the bound.
                #expect(abs((ruler.tickInk(0)?.frame.midY ?? 0) - 360) < 1e-6)
                #expect(ruler.bubbleText == "Street")
                now += 1
                controller.move(toY: 310, time: now)
                #expect(host.zoom == 21.75)
                ruler.settle()
                #expect(abs((ruler.tickInk(0)?.frame.midY ?? 0) - 370) < 1e-6)
                now += 1
                controller.move(toY: 300, time: now)
                ruler.settle()
                #expect(host.zoom == 22)
                #expect(abs((ruler.tickInk(0)?.frame.midY ?? 0) - 360) < 1e-6)
            }
        }
        // A quarter of a level back re-arms it: reaching the bound again plays it again.
        #expect(recorder.played.filter { $0 == .boundary }.count == 2, "\(recorder.played)")
    }

    /// VoiceOver's Zoom: one adjustable element, a level per swipe, the
    /// level's name as its value.
    @Test func voiceOversZoomStepsOneLevelPerSwipe() {
        let (controller, host) = controller(zoom: 10.5)
        withExtendedLifetime((controller, host)) {
            let element = controller.accessibilityElement
            #expect(element.isAccessibilityElement)
            #expect(element.accessibilityLabel == "Zoom")
            #expect(element.accessibilityTraits.contains(.adjustable))
            #expect(element.accessibilityValue == "City")
            element.accessibilityIncrement()
            #expect(host.zoom == 11.5)
            element.accessibilityDecrement()
            element.accessibilityDecrement()
            element.accessibilityDecrement()
            #expect(host.zoom == 8.5)
            #expect(element.accessibilityValue == "Region")
            #expect(host.willMove == host.didRest)
            host.zoom = 21.6
            element.accessibilityIncrement()
            #expect(host.zoom == 22)
            controller.layout()
            #expect(element.frame == CGRect(x: 374, y: 120, width: 28, height: 560))
        }
    }

    /// The edge zoom is the map's own (#2944): the thumb's gesture on the
    /// map, and VoiceOver's "Zoom" (#2842, 0018 Q6) — the map's zoom's
    /// equivalent — on the right strip.
    @Test func theThumbsGestureAndVoiceOversZoomAreBothInstalled() {
        let (controller, host) = controller(zoom: 10.5)
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let map = UIView(frame: container.bounds)
        container.addSubview(map)
        withExtendedLifetime((controller, host)) {
            controller.install(over: container, gestureOn: map, holding: [])
            #expect(controller.recognizer.view === map)
            #expect(controller.quickRecognizer.view === map, "the quick zoom's, on the map too (#2941)")
            let element = controller.accessibilityElement
            #expect(element.isDescendant(of: container))
            #expect(element.isAccessibilityElement && element.accessibilityLabel == "Zoom")
            controller.ruler.setNeedsLayout()
            container.layoutIfNeeded()
            #expect(element.frame == CGRect(x: 374, y: 120, width: 28, height: 560), "on the right strip")
            element.accessibilityIncrement()
            #expect(host.zoom == 11.5)
            #expect(!controller.ruler.isShown, "VoiceOver's step shows no ruler")
        }
    }

    /// With motion, the step glides: its value already reads where it goes.
    @Test func aGlidingStepReadsItsDestination() {
        let (controller, host) = controller(zoom: 12.6, reducesMotion: false)
        withExtendedLifetime((controller, host)) {
            controller.accessibilityElement.accessibilityIncrement()
            #expect(controller.accessibilityElement.accessibilityValue == "Neighbourhood")
            #expect(host.willMove == 1)
            controller.interrupt()
            #expect(host.didRest == 1)
            #expect(!controller.isMoving)
        }
    }

    @Test func theGlideEasesOutToItsTarget() {
        let glide = MapEdgeZoomGlide(from: 10, to: 11.5, start: 0, duration: 0.25) { _, _ in }
        #expect(glide.zoom(at: 0).zoom == 10)
        #expect(glide.zoom(at: 0.125).zoom > 10.75)
        #expect(glide.zoom(at: 0.25) == (11.5, true))
        #expect(!glide.zoom(at: 0.2).done)
    }
}

/// How the tape and the label move (#2668; the owner: fast moves felt "brut,
/// pas très organique"): springs that carry on from where they are, a name
/// change that chains, ticks that ease, a re-grab that turns the exit round.
struct MapEdgeZoomMotionTests {
    @Test func theSpringGetsThereWithoutOvershoot() {
        var spring = MapEdgeZoomSpring(value: 0, target: 1, response: MapEdgeZoomMotion.appearResponse)
        var last = 0.0
        for _ in 0..<60 {
            spring.step(1.0 / 120)
            #expect(spring.value >= last - 1e-12 && spring.value <= 1 + 1e-9)
            last = spring.value
        }
        #expect(spring.value > 0.9)
        for _ in 0..<120 { spring.step(1.0 / 120) }
        #expect(spring.isSettled && spring.value == 1)
    }

    /// A new target mid-way turns the spring round from where it is: no jump.
    @Test func theSpringTurnsRoundFromWhereItIs() {
        var spring = MapEdgeZoomSpring(value: 1, target: 0, response: MapEdgeZoomMotion.disappearResponse)
        for _ in 0..<10 { spring.step(1.0 / 120) }
        let midway = spring.value
        #expect(midway > 0.05 && midway < 0.95)
        spring.target = 1
        #expect(spring.value == midway)
        spring.step(1.0 / 120)
        #expect(abs(spring.value - midway) < 0.05)
        for _ in 0..<240 { spring.step(1.0 / 120) }
        #expect(spring.value == 1)
    }

    @Test func theBubblesScaleFloorEases() {
        let constant = MapEdgeZoomMotion.scaleSmoothing
        let one = MapEdgeZoomMotion.smoothed(0, toward: 1, dt: constant, constant: constant)
        #expect(abs(one - (1 - exp(-1))) < 1e-9)
        var drawn: CGFloat = 0
        for _ in 0..<20 { drawn = MapEdgeZoomMotion.smoothed(drawn, toward: 1, dt: 1.0 / 60, constant: constant) }
        #expect(drawn > 0.99 && drawn < 1)
        // A long frame never overshoots.
        #expect(MapEdgeZoomMotion.smoothed(0, toward: 1, dt: 10, constant: constant) <= 1)
    }

    /// One name after the other (#3266): the old one has gone before the new
    /// one shows, never two at once.
    @Test func theOldNameLeavesBeforeTheNewOneShows() {
        var swap = MapEdgeZoomNameSwap(text: "City")
        swap.change(to: "Neighbourhood")
        #expect(swap.outgoing == .init(text: "City", alpha: 1))
        for _ in 0..<60 {
            swap.advance(1.0 / 120)
            #expect(swap.outgoing == nil || swap.incoming.alpha == 0)
        }
        #expect(swap.isSettled && swap.incoming == .init(text: "Neighbourhood", alpha: 1))
    }

    /// Names crossed while one leaves do not queue: the last one comes in.
    /// Turned round, the leaving one comes back from where it is.
    @Test func severalChangesEndOnTheLast() {
        var swap = MapEdgeZoomNameSwap(text: "City")
        swap.change(to: "Neighbourhood")
        swap.advance(MapEdgeZoomMotion.nameOutDuration / 2)
        let leaving = swap.outgoing?.alpha ?? 0
        #expect(leaving > 0 && leaving < 1)
        swap.change(to: "Street")
        #expect(swap.outgoing?.text == "City" && swap.outgoing?.alpha == leaving)
        #expect(swap.incoming == .init(text: "Street", alpha: 0))
        swap.change(to: "City")
        #expect(swap.outgoing == nil && swap.incoming == .init(text: "City", alpha: leaving))
        swap.change(to: "Street")
        swap.advance(MapEdgeZoomMotion.nameOutDuration + MapEdgeZoomMotion.nameInDuration)
        #expect(swap.isSettled && swap.incoming == .init(text: "Street", alpha: 1))
    }
}

@MainActor
struct MapEdgeZoomRulerMotionTests {
    private func ruler(reducesMotion: Bool = false) -> MapEdgeZoomRulerView {
        let ruler = MapEdgeZoomRulerView(reducesMotion: { reducesMotion })
        ruler.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        ruler.layoutIfNeeded()
        return ruler
    }

    private func tape(thumbY: CGFloat = 400, zoom: Double = 10.5) -> MapEdgeZoomTape {
        MapEdgeZoomTape(originY: 400, originZoom: 10.5, thumbY: thumbY, zoom: zoom, band: band)
    }

    /// ⚠️ A RE-GRAB WHILE THE TAPE LEAVES turns it round from where it is:
    /// its ticks, its opacity and the bubble's scale carry on, never from 0.
    @Test func aRegrabDuringTheExitTurnsItRoundFromWhereItIs() {
        let ruler = ruler()
        ruler.show(tape: tape())
        #expect(ruler.presence.value == 0)
        ruler.settle()
        #expect(ruler.presence.value == 1 && ruler.bubbleScale == 1)
        let full = ruler.marks.count
        ruler.hide()
        for _ in 0..<6 { ruler.advance(by: 1.0 / 120) }
        let leaving = ruler.presence.value
        let scale = ruler.bubbleScale
        #expect(leaving > 0.1 && leaving < 0.95)
        #expect(scale < 1 && scale > MapEdgeZoomMotion.disappearScale)
        #expect(ruler.reveal.value < 1)
        ruler.show(tape: tape())
        #expect(ruler.presence.value == leaving)
        #expect(abs(ruler.bubbleScale - scale) < 0.01)
        ruler.advance(by: 1.0 / 120)
        #expect(abs(ruler.presence.value - leaving) < 0.1)
        ruler.settle()
        #expect(ruler.presence.value == 1 && ruler.bubbleIsShown)
        #expect(ruler.marks.count == full)
    }

    /// The bubble follows the thumb on its spring, not one-to-one; Reduce
    /// Motion keeps it on the thumb.
    @Test func theBubbleFollowsTheThumbOnASpring() {
        let ruler = ruler()
        ruler.show(tape: tape())
        ruler.settle()
        #expect(abs(ruler.bubbleFrame.midY - 400) < 1e-6)
        ruler.update(zoom: 13, thumbY: 300)
        ruler.advance(by: 1.0 / 120)
        #expect(ruler.bubbleFrame.midY < 400 && ruler.bubbleFrame.midY > 300)
        #expect(ruler.bubbleText == "Neighbourhood")
        ruler.settle()
        #expect(abs(ruler.bubbleFrame.midY - 300) < 1e-6)
        let still = self.ruler(reducesMotion: true)
        still.show(tape: tape())
        still.settle()
        still.update(zoom: 13, thumbY: 300)
        still.advance(by: 1.0 / 120)
        #expect(abs(still.bubbleFrame.midY - 300) < 1e-6)
        #expect(still.bubbleScale == 1)
    }

    /// The ticks fade in and out all at once, at their own length and width
    /// (the owner on the device, 2027-01-01): nothing grows, slides or bounces.
    @Test(arguments: [false, true])
    func theTicksFadeTogetherAtTheirOwnLength(reducesMotion: Bool) {
        let ruler = ruler(reducesMotion: reducesMotion)
        let inside = (band.lowerBound + 24)...(band.upperBound - 24)
        func opacity() -> Float? {
            let drawn = ruler.marks.indices.filter { inside.contains(ruler.marks[$0].y) }.compactMap(ruler.drawnTick)
            #expect(drawn.allSatisfy { $0.length == MapEdgeZoomScale.tickLength && $0.opacity == drawn[0].opacity })
            return drawn.first?.opacity
        }
        ruler.show(tape: tape())
        var last: Float = 0
        for _ in 0..<30 {
            ruler.advance(by: 1.0 / 120)
            ruler.update(zoom: 10.5, thumbY: 400)
            guard let now = opacity() else { continue }
            #expect(now >= last && ruler.marks.count == 29)
            last = now
        }
        #expect(ruler.reveal.value == 1 && abs(last - Float(MapEdgeZoomScale.tickOpacity)) < 1e-6)
        ruler.hide()
        for _ in 0..<30 {
            ruler.advance(by: 1.0 / 120)
            guard let now = opacity() else { continue }
            #expect(now <= last)
            last = now
        }
        #expect(ruler.marks.isEmpty)
    }

    /// The fade is eased at both ends, and turns round from where it is.
    @Test func theFadeIsEasedAndTurnsRoundInPlace() {
        var fade = MapEdgeZoomFade()
        fade.head(to: 1)
        fade.step(MapEdgeZoomMotion.tickFade / 10)
        #expect(fade.value > 0 && fade.value < 0.1)
        fade.step(MapEdgeZoomMotion.tickFade * 0.6)
        let before = fade.value
        fade.head(to: 0)
        #expect(fade.value == before && !fade.isSettled)
        fade.step(MapEdgeZoomMotion.tickFade)
        #expect(fade.value == 0 && fade.isSettled)
    }

    /// Each tick takes the ink of what it stands on (#3264): the globe's edge
    /// crossing the row leaves the ticks over space white with no halo, the
    /// ones over the map as they were.
    @Test func eachTickIsInkedForItsOwnSideOfTheGlobesEdge() {
        let ruler = ruler()
        ruler.show(tape: tape())
        ruler.settle()
        let flat = ruler.tickSides
        #expect(!flat.isEmpty && flat.allSatisfy { $0 == .map })
        // The globe's foot at 400: the map above it, space below.
        ruler.world = .globe(.init(centre: CGPoint(x: 201, y: -3_600), radius: 4_000))
        let sides = ruler.tickSides
        #expect(sides.first == .space && sides.last == .map, "low zooms stand lowest: \(sides)")
        ruler.world = .flat
        #expect(ruler.tickSides.allSatisfy { $0 == .map })
    }

    /// The bubble's width springs to the new name's instead of jumping.
    @Test func theBubblesWidthSpringsToTheNewName() {
        let ruler = ruler()
        ruler.show(tape: tape())
        ruler.settle()
        let city = ruler.bubbleFrame.width
        ruler.update(zoom: 13.5, thumbY: 280)
        ruler.advance(by: 1.0 / 120)
        let between = ruler.bubbleFrame.width
        ruler.settle()
        let neighbourhood = ruler.bubbleFrame.width
        #expect(neighbourhood > city)
        #expect(between > city && between < neighbourhood)
    }
}
