import CoreLocation
import CoreModels
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Maps

/// The canvas's motion, each frame, for any engine (#2621): the meter reads
/// only the canvas's projection, the canvas's delegate hears each frame, and
/// the live pick follows a slow map — driven here from a fake canvas, no
/// engine at all.
///
/// ⚠️ NO DISPLAY LINK: the frames are stepped by hand (`step(at:)`) at the
/// times the test sets, never `start()`ed — a link would tick whenever another
/// suite lets the main run loop turn.
@MainActor
struct MapLivePickFakeCanvasTests {
    // MARK: - Fixtures

    /// The fake's view is 390 pt wide: 3 900 map points across, a tenth of a
    /// point each.
    private static let scale = 0.1
    private static let paris = MapPoint(CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522))

    private func canvas() -> FakeMapCanvas {
        let canvas = FakeMapCanvas()
        canvas.visibleRect = MapRect(
            x: Self.paris.x - 1_950, y: Self.paris.y - 4_220, width: 3_900, height: 8_440
        )
        return canvas
    }

    /// Moves the map's content `points` to the left on screen.
    private func pan(_ canvas: FakeMapCanvas, by points: Double) {
        canvas.visibleRect = MapRect(
            x: canvas.visibleRect.minX + points / Self.scale, y: canvas.visibleRect.minY,
            width: canvas.visibleRect.width, height: canvas.visibleRect.height
        )
    }

    /// A marker drawn at `point` on the canvas as it stands.
    private func marker(_ id: String, at point: CGPoint, on canvas: FakeMapCanvas) -> MapAnnotation {
        let coordinate = canvas.coordinate(for: point)
        return MapAnnotation(pin: MapPin(
            postID: PostID(id), latitude: coordinate.latitude, longitude: coordinate.longitude,
            thumbnailURL: URL(string: "mock://media/\(id)"), kind: .photo
        ))
    }

    /// The map's screen, as the live pick sees it: the whole view is the open
    /// part; it features what it is told and writes it down.
    @MainActor
    private final class Host: MapLivePickHost {
        let canvas: FakeMapCanvas
        var featured: PostID?
        private(set) var featurings: [String] = []
        private(set) var speedChanges = 0

        init(canvas: FakeMapCanvas) { self.canvas = canvas }

        var livePickMayRun: Bool { true }
        var liveFeaturedID: PostID? { featured }

        private func point(of id: PostID) -> CGPoint? {
            canvas.markers.first { ($0 as? MapAnnotation)?.pin.postID == id }.map { canvas.point(for: $0.coordinate) }
        }

        var liveFeaturedIsVisible: Bool {
            guard let featured, let point = point(of: featured) else { return false }
            return canvas.view.bounds.contains(point)
        }

        func liveCandidates() -> [MapLivePick<PostID>.Candidate] {
            let bounds = canvas.view.bounds
            let centre = CGPoint(x: bounds.midX, y: bounds.midY)
            return canvas.markers(in: canvas.visibleRect).compactMap { marker in
                guard let pin = (marker as? MapAnnotation)?.pin else { return nil }
                let point = canvas.point(for: marker.coordinate)
                guard bounds.contains(point) else { return nil }
                return MapLivePick.Candidate(id: pin.postID, distance: hypot(point.x - centre.x, point.y - centre.y))
            }
        }

        func featureLive(_ id: PostID?) {
            featured = id
            featurings.append(id?.rawValue ?? "fold")
        }

        func liveSpeedChanged() { speedChanges += 1 }
    }

    /// The map screen's part of the canvas's delegate: the moments and each
    /// frame's motion to the live pick, as `MapsViewController` hands them.
    @MainActor
    private final class Forwarder: MapCanvasDelegate {
        let driver: MapLivePickDriver
        init(driver: MapLivePickDriver) { self.driver = driver }
        func canvasWillMove(_ canvas: any MapCanvas) { driver.begin() }
        func canvas(_ canvas: any MapCanvas, didMove motion: MapMotionSample) { driver.canvasMoved(motion) }
        func canvasDidRest(_ canvas: any MapCanvas) { driver.end() }
        func canvas(_ canvas: any MapCanvas, didShow markers: [any MapMarker]) {}
        func canvas(_ canvas: any MapCanvas, didTap marker: any MapMarker, picture: UIImage?) {}
        func canvas(_ canvas: any MapCanvas, touchDownOn marker: any MapMarker) {}
        func canvas(_ canvas: any MapCanvas, touchEndedOn marker: any MapMarker, cancelled: Bool) {}
        func canvas(_ canvas: any MapCanvas, dressFor marker: any MapMarker) -> MapMarkerDress { .neutral }
    }

    private final class Clock { var now: TimeInterval = 0 }

    // MARK: - The meter

    /// The speed is how fast the map moves under the view's centre, in points
    /// per second — the first frame only takes its bearings, the first
    /// measure is taken as it is, the next ones blend in.
    @Test func theMeterMeasuresTheSpeedUnderTheCentre() throws {
        let canvas = canvas()
        let recorder = RecordingCanvasDelegate()
        canvas.delegate = recorder
        let meter = MapMotionMeter(canvas: canvas)
        meter.step(at: 0)
        #expect(recorder.events.isEmpty, "the first frame reported a motion")
        pan(canvas, by: 10)
        meter.step(at: 1.0 / 60)
        let first = try #require(meter.sample)
        #expect(abs(first.speed - 600) < 1, "10 pt in a 60th of a second read \(first.speed) pt/s")
        #expect(abs(first.zoomRate) < 0.001 && !first.isZooming && !first.isFingerDown)
        meter.step(at: 2.0 / 60)
        let second = try #require(meter.sample)
        #expect(abs(second.speed - 400) < 1, "a still frame did not blend in: \(second.speed)")
        #expect(recorder.events == [.didMove(first), .didMove(second)])
    }

    /// The zoom rate is in zoom levels per second, and a pinch is two fingers.
    @Test func theMeterReadsTheZoomAndTheFingers() throws {
        let canvas = canvas()
        let meter = MapMotionMeter(canvas: canvas)
        meter.step(at: 0)
        let rect = canvas.visibleRect
        canvas.visibleRect = MapRect(
            x: rect.midX - rect.width / 4, y: rect.midY - rect.height / 4,
            width: rect.width / 2, height: rect.height / 2
        )
        meter.fingers.count = 2
        meter.step(at: 1)
        let zooming = try #require(meter.sample)
        #expect(abs(zooming.zoomRate - 1) < 0.001 && zooming.isZooming)
        #expect(zooming.isPinching && zooming.isFingerDown)
        meter.fingers.count = 1
        meter.step(at: 2)
        let held = try #require(meter.sample)
        #expect(!held.isPinching && held.isFingerDown)
    }

    /// At rest, nothing: no display link, and a frame after the rest only
    /// takes its bearings again.
    @Test func theMeterIsSilentAtRest() {
        let canvas = canvas()
        let recorder = RecordingCanvasDelegate()
        canvas.delegate = recorder
        let meter = MapMotionMeter(canvas: canvas)
        meter.step(at: 0)
        meter.stop()
        #expect(!meter.isRunning)
        pan(canvas, by: 10)
        meter.step(at: 1.0 / 60)
        #expect(recorder.events.isEmpty, "a motion was reported after the rest")
    }

    /// MapKit's region callbacks start and stop the meter with the moments.
    @Test func mapKitsRegionChangesStartAndStopTheMeter() {
        let canvas = MapKitCanvas(
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), iconCatalog: nil, previewCatalog: nil
        )
        canvas.mapView(canvas.mapView, regionWillChangeAnimated: false)
        #expect(canvas.motionMeter.isRunning)
        canvas.mapView(canvas.mapView, regionDidChangeAnimated: false)
        #expect(!canvas.motionMeter.isRunning, "the meter ran on at rest")
        #expect(canvas.mapView.gestureRecognizers?.contains { $0 === canvas.motionMeter.fingers } == true)
    }

    // MARK: - The canvas's motion reaches the pick

    /// A slow pan, then a fling, through a fake canvas, the meter and the
    /// delegate: the slow pan features the nearest marker at once and hands
    /// over to the next past the give and the dwell; the fling picks nothing,
    /// folds the preview once its marker is off screen, and picks again as
    /// it slows — before any rest.
    @Test func aSlowPanFollowsAndAFlingPicksAgainAsItSlows() {
        let canvas = canvas()
        canvas.addMarkers([
            marker("a", at: CGPoint(x: 195, y: 482), on: canvas),
            marker("b", at: CGPoint(x: 345, y: 422), on: canvas),
            marker("c", at: CGPoint(x: 795, y: 422), on: canvas)
        ])
        let host = Host(canvas: canvas)
        let clock = Clock()
        let driver = MapLivePickDriver(host: host, pick: MapLivePick(constants: .initial, clock: { clock.now }))
        let forwarder = Forwarder(driver: driver)
        canvas.delegate = forwarder
        let meter = MapMotionMeter(canvas: canvas)
        canvas.startMoving()
        var frame = 0
        func step(panning points: Double) {
            frame += 1
            clock.now = Double(frame) / 60
            pan(canvas, by: points)
            meter.step(at: clock.now)
        }
        meter.step(at: 0)
        // A slow pan: 2 pt a frame, 120 pt/s.
        for _ in 0..<70 { step(panning: 2) }
        #expect(host.featurings == ["a", "b"], "the slow pan featured \(host.featurings)")
        #expect(driver.playsWhileMoving && host.speedChanges == 0)
        // A fling: 20 pt a frame, then a glide slowing down.
        for _ in 0..<15 { step(panning: 20) }
        #expect(host.featurings == ["a", "b", "fold"], "the fling featured \(host.featurings)")
        #expect(!driver.playsWhileMoving, "the clip played through a fling")
        for points in [10.0, 6, 3, 2, 1, 0.5, 0.5, 0.5] { step(panning: points) }
        #expect(host.featurings == ["a", "b", "fold", "c"], "the glide featured \(host.featurings)")
        #expect(driver.playsWhileMoving && host.speedChanges == 2)
        canvas.rest()
    }

    /// A finger dragging fast, then held still: nothing while it drags, the
    /// nearest featured once the map has stayed slow under it for the dwell.
    @Test func aHeldFingerPicksAfterTheDwell() throws {
        let canvas = canvas()
        canvas.addMarkers([marker("a", at: CGPoint(x: 100, y: 422), on: canvas)])
        let host = Host(canvas: canvas)
        let clock = Clock()
        let driver = MapLivePickDriver(host: host, pick: MapLivePick(constants: .initial, clock: { clock.now }))
        let forwarder = Forwarder(driver: driver)
        canvas.delegate = forwarder
        let meter = MapMotionMeter(canvas: canvas)
        meter.fingers.count = 1
        canvas.startMoving()
        meter.step(at: 0)
        var slowSince: TimeInterval?
        var pickedAt: TimeInterval?
        for frame in 1...40 {
            clock.now = Double(frame) / 60
            pan(canvas, by: frame <= 6 ? -15 : 0)
            meter.step(at: clock.now)
            let speed = try #require(driver.lastMotion?.speed)
            if speed < 250, slowSince == nil { slowSince = clock.now }
            if pickedAt == nil, !host.featurings.isEmpty { pickedAt = clock.now }
        }
        #expect(host.featurings == ["a"])
        let since = try #require(slowSince), picked = try #require(pickedAt)
        #expect(picked - since >= 0.15 - 0.001, "the held finger picked \(picked - since) s after the map slowed")
        #expect(picked - since < 0.15 + 2.0 / 60, "the held finger waited \(picked - since) s")
    }
}
