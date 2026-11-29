import CoreLocation
import CoreModels
import MapKit
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Maps

/// The map engine's seam (#2611): the moments an engine reports become the
/// canvas's two — "starts moving" and "at rest", calm motion's signal
/// (#2599) — and what the map feature asks of a canvas holds for any engine.
@MainActor
struct MapCanvasEventTests {
    private func pin(_ id: String, latitude: Double = 48.85, longitude: Double = 2.35) -> MapPin {
        MapPin(
            postID: PostID(id), latitude: latitude, longitude: longitude,
            thumbnailURL: URL(string: "mock://media/\(id)"), kind: .photo
        )
    }

    private func mapKitCanvas() -> MapKitCanvas {
        MapKitCanvas(imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), iconCatalog: nil, previewCatalog: nil)
    }

    /// MapKit's region callbacks are the canvas's moments, one for one and in
    /// order: a region about to change starts the motion, a changed one is at
    /// rest — the gesture over and MapKit's animation with it.
    @Test func mapKitsRegionChangesAreStartsMovingAndAtRest() {
        let canvas = mapKitCanvas()
        let recorder = RecordingCanvasDelegate()
        canvas.delegate = recorder
        canvas.mapView(canvas.mapView, regionWillChangeAnimated: true)
        canvas.mapView(canvas.mapView, regionDidChangeAnimated: true)
        canvas.mapView(canvas.mapView, regionWillChangeAnimated: false)
        canvas.mapView(canvas.mapView, regionDidChangeAnimated: false)
        #expect(recorder.events == [.willMove, .didRest, .willMove, .didRest])
    }

    /// MapKit's selection of a marker is one tap for the feature — and its
    /// echo of a flag disc's own tap is none (#760).
    @Test func mapKitsSelectionIsATapButNeverAFlagDiscs() throws {
        let canvas = mapKitCanvas()
        let recorder = RecordingCanvasDelegate()
        canvas.delegate = recorder
        let annotation = MapAnnotation(pin: pin("a"))
        canvas.mapView(canvas.mapView, didSelect: MKAnnotationView(annotation: annotation, reuseIdentifier: nil))
        #expect(recorder.events == [.didTap(ObjectIdentifier(annotation))])
        let spain = try #require(CountryAtlas.shared.country(code: "ES"))
        let flag = CountryFlagAnnotation(country: spain, isLocked: true, rank: 4)
        canvas.mapView(canvas.mapView, didSelect: MKAnnotationView(annotation: flag, reuseIdentifier: nil))
        #expect(recorder.events == [.didTap(ObjectIdentifier(annotation))])
    }

    /// A fake canvas drives the same two moments: whatever an engine's own
    /// signals are, the feature hears these and nothing else.
    @Test func aFakeCanvasReportsTheSameTwoMoments() {
        let canvas = FakeMapCanvas()
        let recorder = RecordingCanvasDelegate()
        canvas.delegate = recorder
        canvas.startMoving()
        canvas.rest()
        #expect(recorder.events == [.willMove, .didRest])
    }

    /// Presence AS WELL AS position: a marker that left the map is not shown,
    /// even where its coordinate still lies inside the visible rect.
    @Test func aMarkerIsShownOnlyWhileTheCanvasHoldsIt() {
        let canvas = FakeMapCanvas()
        let inside = MapAnnotation(pin: pin("in"))
        let outside = MapAnnotation(pin: pin("out", latitude: -33.87, longitude: 151.21))
        let paris = MapPoint(inside.coordinate)
        canvas.visibleRect = MapRect(x: paris.x - 1_000, y: paris.y - 1_000, width: 2_000, height: 2_000)
        canvas.addMarkers([inside, outside])
        #expect(canvas.shows(inside))
        #expect(!canvas.shows(outside), "a marker off screen was shown")
        canvas.removeMarkers([(id: "p:in", marker: inside)])
        #expect(!canvas.holds(inside))
        #expect(!canvas.shows(inside), "a marker gone from the map was shown at its coordinate")
    }

    /// The projection the clustering grids in: screen points per map point,
    /// and nothing before the canvas has a visible rect.
    @Test func theZoomScaleIsScreenPointsPerMapPoint() {
        let canvas = FakeMapCanvas()
        #expect(canvas.zoomScale == 0)
        canvas.visibleRect = MapRect(x: 0, y: 0, width: 780, height: 1_688)
        #expect(canvas.zoomScale == 0.5)
    }
}
