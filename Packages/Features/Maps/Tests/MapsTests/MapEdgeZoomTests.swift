import CoreGraphics
import DesignSystem
import Foundation
import LaunchArguments
import Testing
import UIKit
@testable import Maps

// The edge zoom (#2668, part 1, `-map-edge-zoom`): the stops and ticks, the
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
    /// and Street have theirs, the tilt's degrees included; Region and
    /// Neighbourhood show the name alone.
    @Test func theNamedDepthsWearTheOwnersGlyphs() {
        #expect(MapEdgeZoomScale.symbol(forText: "World") == .world)
        #expect(MapEdgeZoomScale.symbol(forText: "Country") == .country)
        #expect(MapEdgeZoomScale.symbol(forText: "City") == .city)
        #expect(MapEdgeZoomScale.symbol(forText: "Street 45°") == .street)
        #expect(MapEdgeZoomScale.symbol(forText: "Region") == nil)
        #expect(MapEdgeZoomScale.symbol(forText: "Neighbourhood 12°") == nil)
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

    @Test func theRulerHasATickEveryHalfLevelLongerAtTheNamedStops() {
        let ticks = MapEdgeZoomScale.ticks(in: 1...18)
        #expect(ticks.count == 35)
        #expect(zip(ticks, ticks.dropFirst()).allSatisfy { abs($1.zoom - $0.zoom - 0.5) < 1e-9 })
        #expect(ticks.filter { $0.kind == .named }.map(\.zoom) == MapEdgeZoomScale.stops.map(\.zoom))
        #expect(ticks.first { $0.zoom == 12 }?.kind == .whole)
        #expect(ticks.first { $0.zoom == 12.5 }?.kind == .half)
        // Uniform ticks: every kind shares one base length and ink.
        let named = MapEdgeZoomScale.look(.named, magnification: 0)
        let whole = MapEdgeZoomScale.look(.whole, magnification: 0)
        let half = MapEdgeZoomScale.look(.half, magnification: 0)
        #expect(!MapEdgeZoomScale.markNamedStops)
        #expect(named == whole && whole == half && half == MapEdgeZoomScale.restingTick)
    }

    /// The optional stop marker: the same length, a darker ink.
    @Test func theStopMarkerDarkensTheNamedStopsWhenOn() {
        let marked = MapEdgeZoomScale.look(.named, magnification: 0, marksStops: true)
        let plain = MapEdgeZoomScale.look(.half, magnification: 0, marksStops: true)
        #expect(marked.length == plain.length && marked.width == plain.width)
        #expect(marked.opacity > plain.opacity)
        #expect(MapEdgeZoomScale.look(.whole, magnification: 0, marksStops: true) == plain)
    }

    @Test func theMagnifierGrowsTheTicksAroundTheThumbOverAbout50Points() {
        #expect(MapEdgeZoomScale.magnification(distance: 0) == 1)
        #expect(MapEdgeZoomScale.magnification(distance: 50) < 0.2)
        #expect(MapEdgeZoomScale.magnification(distance: -50) == MapEdgeZoomScale.magnification(distance: 50))
        #expect(MapEdgeZoomScale.magnification(distance: 80) < 0.01)
        let rest = MapEdgeZoomScale.look(.half, magnification: 0)
        let magnified = MapEdgeZoomScale.look(.half, magnification: 1)
        #expect(magnified.length > rest.length && magnified.width > rest.width && magnified.opacity > rest.opacity)
        // On the uniform base, the magnifier is the only variation: it varies
        // the same for every kind, smoothly with the distance.
        for kind in [MapEdgeZoomScale.TickKind.named, .whole] {
            #expect(MapEdgeZoomScale.look(kind, magnification: 0.6) == MapEdgeZoomScale.look(.half, magnification: 0.6))
        }
        let near = MapEdgeZoomScale.look(.half, magnification: MapEdgeZoomScale.magnification(distance: 10))
        let far = MapEdgeZoomScale.look(.half, magnification: MapEdgeZoomScale.magnification(distance: 40))
        #expect(near.length > far.length && far.length > rest.length)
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

/// The tape: laid at touch-down with the zoom's tick under the thumb, still
/// on screen, infinite past the bounds, a window that follows the finger.
struct MapEdgeZoomTapeTests {
    private func tape(thumbY: CGFloat = 400, zoom: Double = 10.5, limits: ClosedRange<Double> = bounds)
        -> MapEdgeZoomTape {
        MapEdgeZoomTape(originY: 400, originZoom: 10.5, thumbY: thumbY, zoom: zoom, limits: limits, band: band)
    }

    @Test func theTapeIsLaidUnderTheThumbAndStaysStillAsItSlides() {
        let laid = tape()
        #expect(laid.y(of: 10.5) == 400)
        #expect(laid.y(of: 11.5) == 360)
        #expect(laid.y(of: 9.5) == 440)
        let city = laid.marks().first { $0.tick.zoom == 10.5 }
        #expect(city?.tick.kind == .named && city?.y == 400 && city?.magnification == 1)
        // A level up: the thumb on 11.5's tick, the tape where it was.
        let slid = laid.moved(thumbY: 360, zoom: 11.5)
        #expect(slid.y(of: 10.5) == 400)
        #expect(slid.valueUnderThumb == 11.5)
        #expect(slid.marks().first { $0.magnification == 1 }?.tick.zoom == 11.5)
    }

    /// Only a window around the thumb shows, wherever the thumb is.
    @Test func theWindowFollowsTheFinger() {
        for thumb: CGFloat in [260, 400, 540] {
            let marks = tape(thumbY: thumb).marks()
            #expect(marks.count == 13, "at \(thumb): \(marks.count)")
            #expect(marks.allSatisfy { abs($0.y - thumb) <= MapEdgeZoomTape.windowHalfHeight })
            let under = tape(thumbY: thumb).valueUnderThumb
            #expect(marks.first { abs($0.y - thumb) < 1e-9 }?.tick.zoom == under)
            // Faded at the window's ends, whole near the thumb.
            #expect(marks.first { abs($0.tick.zoom - (under - 3)) < 1e-9 }?.fade == 0)
            #expect(marks.first { abs($0.tick.zoom - (under + 0.5)) < 1e-9 }?.fade == 1)
        }
    }

    /// ⚠️ INFINITE: past the camera's bounds the tape runs on with the same
    /// ticks, so it never shows an end; a named stop there is a plain tick.
    @Test func theTapeRunsOnPastTheBoundsWithNoEnd() {
        let past = MapEdgeZoomTape(originY: 400, originZoom: 22, thumbY: 300, zoom: 22, limits: bounds, band: band)
        let marks = past.marks()
        #expect(marks.count == 13)
        #expect(marks.map(\.tick.zoom).max() == 27.5)
        #expect(marks.first { $0.tick.zoom == 25 }?.tick.kind == .whole)
        #expect(marks.first { $0.tick.zoom == 24.5 }?.tick.kind == .half)
        let below = MapEdgeZoomTape(originY: 400, originZoom: 0, thumbY: 500, zoom: 0, limits: bounds, band: band)
        #expect(below.marks().map(\.tick.zoom).min() == -5.5)
        // Under a depth ceiling, the stops above it are plain ticks.
        let ceiling = MapEdgeZoomTape(
            originY: 400, originZoom: 5.2, thumbY: 400, zoom: 5.2, limits: 0...5.2, band: band
        )
        #expect(ceiling.marks().first { $0.tick.zoom == 7 }?.tick.kind == .whole)
        #expect(ceiling.marks().first { $0.tick.zoom == 4.5 }?.tick.kind == .named)
    }

    @Test func theTapeStaysInsideTheBand() {
        let marks = tape(thumbY: 150).marks()
        #expect(marks.allSatisfy { band.contains($0.y) })
        #expect(!marks.isEmpty)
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
    @Test func aMostlyVerticalStartBeginsAndAHorizontalOneFails() {
        let start = MapEdgeZoomStart(origin: CGPoint(x: 395, y: 400))
        #expect(start.verdict(at: CGPoint(x: 395, y: 391)) == .begin)
        #expect(start.verdict(at: CGPoint(x: 390, y: 408)) == .begin)
        #expect(start.verdict(at: CGPoint(x: 386, y: 400)) == .fail)
        #expect(start.verdict(at: CGPoint(x: 387, y: 396)) == .fail)
        // Under 8 pt: still a tap, for the marker.
        #expect(start.verdict(at: CGPoint(x: 392, y: 396)) == .undecided)
    }

    /// 28 pt, the app's one edge width (0018 Q2): 22 pt before #2842.
    @Test func theStripsAre28PointsOnEachEdgeBetweenTheBars() {
        let strips = MapEdgeZoomStrips(
            bounds: CGRect(x: 0, y: 0, width: 402, height: 874), band: band, leftEdgeZooms: true
        )
        #expect(strips.side(at: CGPoint(x: 395, y: 400)) == .right)
        #expect(strips.side(at: CGPoint(x: 375, y: 400)) == .right)
        #expect(strips.side(at: CGPoint(x: 6, y: 400)) == .left)
        #expect(strips.side(at: CGPoint(x: 27, y: 400)) == .left)
        #expect(strips.side(at: CGPoint(x: 200, y: 400)) == nil)
        #expect(strips.side(at: CGPoint(x: 373, y: 400)) == nil)
        #expect(strips.side(at: CGPoint(x: 29, y: 400)) == nil)
        // Above the band: the bar's items; below: the pills and the tab bar.
        #expect(strips.side(at: CGPoint(x: 395, y: 100)) == nil)
        #expect(strips.side(at: CGPoint(x: 395, y: 700)) == nil)
        #expect(strips.frame(.right) == CGRect(x: 374, y: 120, width: 28, height: 560))
    }

    /// On a pushed map the left edge is the back swipe's.
    @Test func theLeftStripIsOffOnAPushedMap() {
        #expect(MapEdgeZoomStrips.leftEdgeZooms(isStackRoot: true))
        #expect(!MapEdgeZoomStrips.leftEdgeZooms(isStackRoot: false))
        let pushed = MapEdgeZoomStrips(
            bounds: CGRect(x: 0, y: 0, width: 402, height: 874), band: band,
            leftEdgeZooms: MapEdgeZoomStrips.leftEdgeZooms(isStackRoot: false)
        )
        #expect(pushed.side(at: CGPoint(x: 6, y: 400)) == nil)
        #expect(pushed.side(at: CGPoint(x: 395, y: 400)) == .right)
        #expect(pushed.frame(.left) == .zero)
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

    @Test func theFlagIsSwitchableFromTheDashboardOffByDefaultAndMapboxOnly() {
        #expect(DebugFlags.all.contains { $0.argument == "-map-edge-zoom" && $0.appliesAtLaunch })
        let suite = "MapEdgeZoomFlagTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(!DebugFlags.isOn("-map-edge-zoom", arguments: [], defaults: defaults))
        #expect(MapFlags.edgeZoom(flagOn: true, isDebugBuild: true))
        #expect(!MapFlags.edgeZoom(flagOn: false, isDebugBuild: true))
        #expect(!MapFlags.edgeZoom(flagOn: true, isDebugBuild: false))
    }

    @Test func theFirstRunsHintIsOwedOnce() {
        let suite = "MapEdgeZoomHintTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(MapEdgeZoomHint.takeTurn(defaults: defaults))
        #expect(!MapEdgeZoomHint.takeTurn(defaults: defaults))
    }
}

/// The map, as the edge zoom sees it.
@MainActor
private final class EdgeZoomHostStandIn: MapEdgeZoomHost {
    var zoom: Double
    var bounds: ClosedRange<Double> = 0...22
    var leftEdgeZooms = true
    var mapGestureUnderWay = false
    private(set) var applied: [Double] = []
    private(set) var willMove = 0
    private(set) var didRest = 0

    init(zoom: Double) { self.zoom = zoom }

    var edgeZoomCurrent: Double { zoom }
    var edgeZoomBounds: ClosedRange<Double> { bounds }
    var edgeZoomBand: ClosedRange<CGFloat> { band }
    var edgeZoomLeftEdgeZooms: Bool { leftEdgeZooms }
    var edgeZoomMapGestureUnderWay: Bool { mapGestureUnderWay }

    func edgeZoomApply(_ zoom: Double) {
        applied.append(zoom)
        self.zoom = min(max(zoom, bounds.lowerBound), bounds.upperBound)
    }

    func edgeZoomWillMove() { willMove += 1 }
    func edgeZoomDidRest() { didRest += 1 }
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
            controller.begin(side: .right, atY: 600, time: 0)
            #expect(host.applied.isEmpty)
            #expect(host.willMove == 1)
            #expect(controller.ruler.isShown && controller.ruler.side == .right)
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

    /// The camera stays inside its bounds; the ruler shows the band.
    @Test func pastTheEndTheCameraHoldsAtItsBound() {
        let (controller, host) = controller(zoom: 17)
        withExtendedLifetime((controller, host)) {
            controller.begin(side: .left, atY: 400, time: 0)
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
                controller.begin(side: .right, atY: 600, time: 0)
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

    @Test func thePinchFirstAndThePushedLeftEdgeReachTheRecogniser() {
        let (controller, host) = controller(zoom: 10)
        withExtendedLifetime((controller, host)) {
            #expect(!controller.recognizer.mapGestureUnderWay())
            host.mapGestureUnderWay = true
            #expect(controller.recognizer.mapGestureUnderWay())
            #expect(controller.recognizer.sideAt(CGPoint(x: 6, y: 400)) == .left)
            host.leftEdgeZooms = false
            #expect(controller.recognizer.sideAt(CGPoint(x: 6, y: 400)) == nil)
            #expect(controller.recognizer.sideAt(CGPoint(x: 396, y: 400)) == .right)
        }
    }

    @Test func theTapeAndTheBubbleFollowTheThumb() {
        let (controller, host) = controller(zoom: 10.5)
        withExtendedLifetime((controller, host)) {
            controller.begin(side: .right, atY: 500, time: 0)
            let ruler = controller.ruler
            ruler.settle()
            #expect(ruler.bubbleText == "City")
            #expect(ruler.bubbleIsShown)
            #expect(abs(ruler.bubbleFrame.maxX - (402 - MapEdgeZoomRulerView.bubbleInset)) < 1e-6)
            #expect(abs(ruler.bubbleFrame.midY - 500) < 1e-6)
            #expect(ruler.bubbleFrame.height >= MapEdgeZoomRulerView.bubbleHeight)
            // The magnifier on the thumb: the tick under it longest and darkest.
            let under = ruler.tickInk(at: 10.5)
            let away = ruler.tickInk(at: 12)
            #expect((under?.frame.width ?? 0) > (away?.frame.width ?? 0))
            #expect((under?.opacity ?? 0) > (away?.opacity ?? 0))
            #expect(under?.frame.maxX == 402 - MapEdgeZoomRulerView.edgeInset)
            #expect(abs((under?.frame.midY ?? 0) - 500) < 1e-6)
            // The thumb moves up a level: the tape slides, the bubble follows.
            controller.move(toY: 460, time: 0.1)
            ruler.settle()
            #expect(abs((ruler.tickInk(at: 11.5)?.frame.midY ?? 0) - 460) < 1e-6)
            #expect(abs((ruler.tickInk(at: 10.5)?.frame.midY ?? 0) - 500) < 1e-6)
            #expect(abs(ruler.bubbleFrame.midY - 460) < 1e-6)
            #expect(ruler.tape?.zoom == 11.5)
        }
    }

    /// At the bound the tape stays still under the sliding thumb, the end
    /// plays once, and the first move back zooms again.
    @Test func atTheBoundTheTapeIsFrozenAndTheThumbsFirstMoveBackZooms() {
        let (controller, host) = controller(zoom: 21)
        let recorder = HapticRecorder()
        var now: TimeInterval = 0
        recorder.clock = { now }
        withExtendedLifetime((controller, host)) {
            Haptics.$recorder.withValue(recorder) {
                controller.begin(side: .right, atY: 400, time: 0)
                for y: CGFloat in [380, 360, 340, 320, 300] {
                    now += 1
                    controller.move(toY: y, time: now)
                }
                #expect(host.zoom == 22)
                // The end plays once, however far the thumb slides past it.
                #expect(recorder.played.filter { $0 == .boundary }.count == 1, "\(recorder.played)")
                let ruler = controller.ruler
                ruler.settle()
                // The bound's tick where the thumb reached it; the tape runs on.
                #expect(abs((ruler.tickInk(at: 22)?.frame.midY ?? 0) - 360) < 1e-6)
                #expect(abs((ruler.tickInk(at: 23)?.frame.midY ?? 0) - 320) < 1e-6)
                #expect(ruler.bubbleText == "Street")
                now += 1
                controller.move(toY: 310, time: now)
                #expect(host.zoom == 21.75)
                now += 1
                controller.move(toY: 300, time: now)
                ruler.settle()
                #expect(host.zoom == 22)
                #expect(abs((ruler.tickInk(at: 22)?.frame.midY ?? 0) - 360) < 1e-6)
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

    /// ⚠️ VOICEOVER'S "ZOOM" WITHOUT THE FLAG (#2842, 0018 Q6): the map's
    /// zoom has an equivalent with or without `-map-edge-zoom`; only the
    /// thumb's gesture is the flag's.
    @Test func voiceOversZoomIsThereWithoutTheThumbsGesture() {
        let (controller, host) = controller(zoom: 10.5)
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let map = UIView(frame: container.bounds)
        container.addSubview(map)
        withExtendedLifetime((controller, host)) {
            controller.install(over: container, gestureOn: nil, holding: [])
            #expect(!controller.hasGesture)
            #expect(controller.installedRecognizer == nil)
            #expect(controller.recognizer.view == nil, "no thumb's gesture on the map")
            #expect((map.gestureRecognizers ?? []).isEmpty)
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

    /// With the flag, the thumb's gesture joins it on the map.
    @Test func withTheFlagTheThumbsGestureJoinsIt() {
        let (controller, host) = controller(zoom: 10.5)
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let map = UIView(frame: container.bounds)
        container.addSubview(map)
        withExtendedLifetime((controller, host)) {
            controller.install(over: container, gestureOn: map, holding: [])
            #expect(controller.hasGesture)
            #expect(controller.installedRecognizer === controller.recognizer)
            #expect(controller.recognizer.view === map)
            #expect(controller.accessibilityElement.isDescendant(of: container))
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

    @Test func theTicksEaseTowardTheirLook() {
        let constant = MapEdgeZoomMotion.tickSmoothing
        let one = MapEdgeZoomMotion.smoothed(0, toward: 1, dt: constant, constant: constant)
        #expect(abs(one - (1 - exp(-1))) < 1e-9)
        var drawn: CGFloat = 0
        for _ in 0..<20 { drawn = MapEdgeZoomMotion.smoothed(drawn, toward: 1, dt: 1.0 / 60, constant: constant) }
        #expect(drawn > 0.99 && drawn < 1)
        // A long frame never overshoots.
        #expect(MapEdgeZoomMotion.smoothed(0, toward: 1, dt: 10, constant: constant) <= 1)
    }

    /// The names superimpose in place: a pure crossfade, no slide. A
    /// second change mid-way chains: what was arriving fades out from where
    /// its opacity stood.
    @Test func aNameChangeCrossfadesInPlaceAndChains() {
        var swap = MapEdgeZoomNameSwap(text: "City")
        swap.change(to: "Neighbourhood")
        #expect(swap.incoming == .init(text: "Neighbourhood", alpha: 0))
        #expect(swap.outgoing == [.init(text: "City", alpha: 1)])
        swap.advance(MapEdgeZoomMotion.nameSwapDuration / 3)
        let arriving = swap.incoming
        let leaving = swap.outgoing.first?.alpha ?? 0
        #expect(arriving.alpha > 0 && arriving.alpha < 1)
        #expect(leaving > 0 && leaving < 1)
        swap.change(to: "Street")
        #expect(swap.outgoing.count == 2)
        #expect(swap.outgoing.last == arriving)
        #expect(swap.outgoing.first?.alpha == leaving)
        #expect(swap.incoming == .init(text: "Street", alpha: 0))
        swap.advance(MapEdgeZoomMotion.nameSwapDuration)
        #expect(swap.isSettled)
        #expect(swap.incoming == .init(text: "Street", alpha: 1))
        #expect(swap.outgoing.isEmpty)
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
        MapEdgeZoomTape(originY: 400, originZoom: 10.5, thumbY: thumbY, zoom: zoom, limits: bounds, band: band)
    }

    /// ⚠️ A RE-GRAB WHILE THE TAPE LEAVES turns it round from where it is:
    /// its window, its opacity and the bubble's scale carry on, never from 0.
    @Test func aRegrabDuringTheExitTurnsItRoundFromWhereItIs() {
        let ruler = ruler()
        ruler.show(side: .right, tape: tape())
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
        // The ticks leave from the ends in: the ends already on their way
        // (stretching before they shrink), the thumb's still whole.
        #expect((ruler.reveals[15]?.length ?? 1) != 1)
        #expect(ruler.reveals[21]?.length == 1 && ruler.reveals[21]?.opacity == 1)
        ruler.show(side: .right, tape: tape())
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
        ruler.show(side: .right, tape: tape())
        ruler.settle()
        #expect(abs(ruler.bubbleFrame.midY - 400) < 1e-6)
        ruler.update(zoom: 13, thumbY: 300)
        ruler.advance(by: 1.0 / 120)
        #expect(ruler.bubbleFrame.midY < 400 && ruler.bubbleFrame.midY > 300)
        #expect(ruler.bubbleText == "Neighbourhood")
        ruler.settle()
        #expect(abs(ruler.bubbleFrame.midY - 300) < 1e-6)
        let still = self.ruler(reducesMotion: true)
        still.show(side: .right, tape: tape())
        still.settle()
        still.update(zoom: 13, thumbY: 300)
        still.advance(by: 1.0 / 120)
        #expect(abs(still.bubbleFrame.midY - 300) < 1e-6)
        #expect(still.bubbleScale == 1)
    }

    /// Coming in, each tick fades in and grows on its own, a little later the
    /// farther it is from the thumb: a wave from the centre out. Sampled
    /// frame by frame as the display link steps it, the thumb handed over
    /// every frame — ⚠️ THE WINDOW RECOMPUTED EACH FRAME MUST NOT RESET A
    /// TICK'S TURN (the owner saw every tick move at once).
    @Test func theTicksUnrollFromTheThumbAsAWave() {
        let ruler = ruler()
        ruler.show(side: .right, tape: tape())
        // Zoom 10.5 under the thumb (key 21); the window's ends are ±3
        // levels (keys 15 and 27), six tick steps (120 pt) away.
        var time = 0.0
        var endsStarted: Double?
        while time < 0.6 {
            ruler.advance(by: 1.0 / 120)
            time += 1.0 / 120
            // The controller hands the thumb over every frame: the window is
            // recomputed each time.
            ruler.update(zoom: 10.5, thumbY: 400)
            if endsStarted == nil, (ruler.reveals[15]?.value ?? 0) > 0 || (ruler.reveals[27]?.value ?? 0) > 0 {
                endsStarted = time
            }
            if abs(time - 0.05) < 0.5 / 120 {
                let centre = ruler.reveals[21]?.value ?? 0
                #expect(centre > 0.5, "the thumb's tick, 0.05 s in: \(centre)")
                #expect(ruler.reveals[15]?.value == 0 && ruler.reveals[27]?.value == 0)
                #expect((ruler.reveals[19]?.value ?? 1) == 0, "two steps out waits ~88 ms")
                // As drawn: the thumb's tick is there, nothing past one
                // step out is (each tick fully transparent until its turn).
                if let index = ruler.marks.firstIndex(where: { abs($0.y - 400) < 0.5 }),
                   let drawn = ruler.drawnTick(index) {
                    #expect(drawn.opacity > 0.3 && drawn.length > 0)
                } else {
                    Issue.record("the thumb's tick is not drawn at 0.05 s")
                }
                #expect(ruler.marks.allSatisfy { abs($0.y - 400) <= 20.5 }, "\(ruler.marks.map(\.y))")
            }
        }
        // The ends move only once their turn (~0.2 s, give or take the jitter)
        // has come.
        let span = MapEdgeZoomMotion.tickAppearSpan
        #expect((endsStarted ?? 0) >= span * (1 - MapEdgeZoomMotion.tickJitter) - 1e-9)
        #expect((endsStarted ?? 1) < span * (1 + MapEdgeZoomMotion.tickJitter) + 0.02)
        ruler.settle()
        #expect(ruler.reveals.values.allSatisfy { $0.value == 1 && $0.length == 1 })
    }

    /// The ink leads the stroke: a tick's opacity starts at its turn, its
    /// length a little later; the drawn tick is both.
    @Test func aTicksOpacityLeadsItsLength() {
        var reveal = MapEdgeZoomTickReveal(value: 0)
        reveal.head(to: 1, after: 0)
        reveal.step(0.015)
        #expect(reveal.opacity > 0 && reveal.length == 0)
        reveal.step(0.02)
        #expect(reveal.length > 0)
        let ruler = ruler()
        ruler.show(side: .right, tape: tape())
        for _ in 0..<6 { ruler.advance(by: 1.0 / 120) }
        guard let index = ruler.marks.firstIndex(where: { abs($0.y - 400) < 0.5 }),
              let drawn = ruler.drawnTick(index), let tick = ruler.reveal(ofMark: index) else {
            Issue.record("the thumb's tick is not drawn")
            return
        }
        let mark = ruler.marks[index]
        let look = MapEdgeZoomScale.look(mark.tick.kind, magnification: mark.magnification)
        let expected = MapEdgeZoomRulerView.strokeLength(look.length, stroke: CGFloat(tick.length), wholeTick: false)
        #expect(abs(drawn.length - expected) < 1.5)
        #expect(abs(Double(drawn.opacity) - Double(look.opacity) * tick.opacity) < 0.05)
        ruler.settle()
        #expect(ruler.marks.count == 13)
    }

    /// A tick's length is flicked out past its rest — to ~1.5 × — then springs
    /// back with one soft bounce and settles exactly on its length.
    @Test func aTicksLengthIsFlickedOutThenSettles() {
        #expect(abs(MapEdgeZoomMotion.kick(peak: 0.5, damping: 0.6) - 1.89) < 0.01)
        var reveal = MapEdgeZoomTickReveal(value: 0)
        reveal.head(to: 1, after: 0)
        var peak = 0.0
        var lowAfterPeak = 2.0
        var secondHigh = 0.0
        var steps = 0
        while !reveal.isSettled, steps < 240 {
            reveal.step(1.0 / 120)
            if reveal.length > peak, lowAfterPeak > 1.5 {
                peak = reveal.length
            } else if peak > 1 {
                lowAfterPeak = min(lowAfterPeak, reveal.length)
                if reveal.length > lowAfterPeak + 1e-6 { secondHigh = max(secondHigh, reveal.length) }
            }
            steps += 1
        }
        #expect(abs(peak - MapEdgeZoomMotion.tickAppearOvershoot) < 0.05, "peak \(peak)")
        #expect(lowAfterPeak > 0.93 && lowAfterPeak < 1, "one bounce: \(lowAfterPeak)")
        #expect(secondHigh < 1.01, "no wobble: \(secondHigh)")
        #expect(reveal.isSettled && reveal.length == 1 && reveal.opacity == 1)
        #expect(steps < 120)
    }

    /// The flick lands on the resting part (6 → 9 pt), the magnifier's extra
    /// on top; leaving's anticipation stretches the whole tick; the width
    /// swells a little at the flick's peak.
    @Test func theFlickTakesTheRestingTickAndTheMagnifierRidesOnTop() {
        let base = MapEdgeZoomScale.restingTick.length
        #expect(MapEdgeZoomRulerView.strokeLength(base, stroke: 0.5, wholeTick: false) == base * 0.5)
        #expect(abs(MapEdgeZoomRulerView.strokeLength(base, stroke: 1.5, wholeTick: false) - base * 1.5) < 1e-9)
        let magnified = MapEdgeZoomScale.look(.half, magnification: 1).length
        #expect(abs(MapEdgeZoomRulerView.strokeLength(magnified, stroke: 1.5, wholeTick: false) - (magnified + base / 2)) < 1e-9)
        #expect(abs(MapEdgeZoomRulerView.strokeLength(magnified, stroke: 1.03, wholeTick: true) - magnified * 1.03) < 1e-9)
        let width = MapEdgeZoomScale.restingTick.width
        #expect(MapEdgeZoomRulerView.strokeWidth(width, stroke: 0.7) == width)
        let swollen = MapEdgeZoomRulerView.strokeWidth(width, stroke: CGFloat(MapEdgeZoomMotion.tickAppearOvershoot))
        #expect(abs(swollen - width * CGFloat(1 + MapEdgeZoomMotion.tickRevealWidthBump)) < 1e-9)
    }

    /// The wave accelerates (each step's wait shorter than the last), and
    /// each tick's variation is its own, stable and bounded.
    @Test func theStaggerIsConcaveAndTheJitterStable() {
        let delays = (0...6).map { MapEdgeZoomMotion.tickDelay(step: $0, order: .centreOut) }
        #expect(delays[0] == 0 && abs(delays[6] - MapEdgeZoomMotion.tickAppearSpan) < 1e-9)
        let intervals = zip(delays.dropFirst(), delays).map { $0 - $1 }
        for (later, earlier) in zip(intervals.dropFirst(), intervals) { #expect(later < earlier) }
        let leaving = (0...6).map {
            MapEdgeZoomMotion.tickDelay(step: $0, order: .outsideIn, span: MapEdgeZoomMotion.tickDisappearSpan)
        }
        #expect(leaving[6] == 0 && abs(leaving[0] - MapEdgeZoomMotion.tickDisappearSpan) < 1e-9)
        #expect(MapEdgeZoomMotion.appearOrder == .centreOut && MapEdgeZoomMotion.disappearOrder == .outsideIn)
        let jitters = (10...40).map { MapEdgeZoomMotion.jitter(key: $0, salt: 0) }
        #expect(jitters.allSatisfy { abs($0) <= 1 })
        #expect(Set(jitters.map { ($0 * 1000).rounded() }).count > 20)
        #expect(MapEdgeZoomMotion.jitter(key: 21, salt: 0) == MapEdgeZoomMotion.jitter(key: 21, salt: 0))
        #expect(MapEdgeZoomMotion.jitter(key: 21, salt: 0) != MapEdgeZoomMotion.jitter(key: 21, salt: 1))
    }

    /// Leaving, a tick stretches a hair, then shrinks to 0 and fades, eased
    /// in, with no bounce.
    @Test func aLeavingTickStretchesThenShrinks() {
        var reveal = MapEdgeZoomTickReveal(value: 1)
        reveal.head(to: 0, after: 0)
        var peak = 1.0
        var time = 0.0
        while time + 1.0 / 120 <= MapEdgeZoomMotion.tickAnticipationDuration + 1e-9 {
            reveal.step(1.0 / 120)
            time += 1.0 / 120
            peak = max(peak, reveal.length)
            #expect(reveal.opacity == 1)
        }
        #expect(peak > 1.02 && peak <= MapEdgeZoomMotion.tickAnticipation + 1e-9)
        var last = reveal.length
        while !reveal.isSettled, time < 1 {
            reveal.step(1.0 / 120)
            time += 1.0 / 120
            #expect(reveal.length <= last + 1e-9)
            last = reveal.length
        }
        #expect(reveal.length == 0 && reveal.opacity == 0)
        let total = MapEdgeZoomMotion.tickAnticipationDuration + MapEdgeZoomMotion.tickShrinkDuration
        #expect(abs(time - total) < 2.0 / 120)
    }

    /// Leaving, the inverse: the ends first, the thumb's tick last — the
    /// rail folds back into the finger.
    @Test func theTicksLeaveFromTheEndsIn() {
        let ruler = ruler()
        ruler.show(side: .right, tape: tape())
        ruler.settle()
        ruler.hide()
        for _ in 0..<6 { ruler.advance(by: 1.0 / 120) }
        #expect((ruler.reveals[15]?.length ?? 1) > 1 && (ruler.reveals[27]?.length ?? 1) > 1)
        #expect(ruler.reveals[21]?.length == 1)
        // The thumb's tick waits its turn (~0.16 s, give or take its jitter).
        for _ in 0..<10 { ruler.advance(by: 1.0 / 120) }
        #expect(ruler.reveals[21]?.length == 1)
        #expect((ruler.reveals[15]?.opacity ?? 1) < 1)
        for _ in 0..<12 { ruler.advance(by: 1.0 / 120) }
        #expect((ruler.reveals[21]?.length ?? 1) != 1)
        ruler.settle()
        #expect(ruler.marks.isEmpty)
    }

    /// ⚠️ A RE-GRAB WHILE THE TICKS LEAVE turns every tick round from its
    /// own length, velocity and opacity: none restarts from 0, none waits
    /// again.
    @Test func aRegrabTurnsEachTickRoundFromWhereItIs() {
        var reveal = MapEdgeZoomTickReveal(value: 1)
        reveal.head(to: 0, after: 0)
        for _ in 0..<14 { reveal.step(1.0 / 120) }
        let length = reveal.length
        let speed = reveal.velocity
        let opacity = reveal.opacity
        #expect(length < 1 && length > 0 && speed < 0)
        reveal.head(to: 1, after: 0.05)
        #expect(reveal.length == length && reveal.velocity == speed && reveal.opacity == opacity)
        // It carries the shrink's speed a moment (no jump), then grows back.
        reveal.step(1.0 / 240)
        #expect(abs(reveal.length - (length + speed / 240)) < 0.02)
        #expect(reveal.opacity > opacity)
        for _ in 0..<60 { reveal.step(1.0 / 120) }
        #expect(reveal.length > length)
        let ruler = ruler()
        ruler.show(side: .right, tape: tape())
        ruler.settle()
        ruler.hide()
        for _ in 0..<18 { ruler.advance(by: 1.0 / 120) }
        let before = ruler.reveals
        #expect(before.values.contains { $0.value > 0 && $0.value < 1 })
        ruler.show(side: .right, tape: tape())
        ruler.advance(by: 1.0 / 120)
        for (key, was) in before where was.value > 0 && was.value < 1 {
            #expect((ruler.reveals[key]?.value ?? 0) > was.value, "tick \(key)")
        }
        ruler.settle()
        #expect(ruler.reveals.values.allSatisfy { $0.value == 1 && $0.length == 1 })
    }

    /// Reduce Motion: fades only — every tick at once, at its full length.
    @Test func reduceMotionFadesTheTicksAtTheirLength() {
        let ruler = ruler(reducesMotion: true)
        ruler.show(side: .right, tape: tape())
        ruler.advance(by: 1.0 / 120)
        #expect((ruler.reveals[15]?.value ?? 0) > 0)
        #expect(abs((ruler.reveals[15]?.value ?? 0) - (ruler.reveals[21]?.value ?? 1)) < 1e-9)
        if let index = ruler.marks.firstIndex(where: { abs($0.y - 400) < 0.5 }), let drawn = ruler.drawnTick(index) {
            let look = MapEdgeZoomScale.look(ruler.marks[index].tick.kind, magnification: ruler.marks[index].magnification)
            #expect(abs(drawn.length - look.length) < 1.5)
            #expect(drawn.opacity < 1)
        }
    }

    /// The bubble's width springs to the new name's instead of jumping.
    @Test func theBubblesWidthSpringsToTheNewName() {
        let ruler = ruler()
        ruler.show(side: .right, tape: tape())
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
