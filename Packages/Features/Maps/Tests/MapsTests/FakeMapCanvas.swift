import CoreLocation
import UIKit
@testable import Maps

/// A map engine with no engine (#2611): it holds what it is told and reports
/// it back, so what reads the seam is tested without an engine.
@MainActor
final class FakeMapCanvas: MapMarkerHearing {
    let view = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
    weak var delegate: (any MapCanvasDelegate)?

    var visibleRect = MapRect(x: 0, y: 0, width: 0, height: 0)
    var region = MapRegion(
        center: CLLocationCoordinate2D(latitude: 0, longitude: 0),
        span: MapSpan(latitudeDelta: 1, longitudeDelta: 1)
    )
    var centerCoordinate: CLLocationCoordinate2D { region.center }
    var camera = MapCamera(
        centerCoordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0),
        centerCoordinateDistance: 1_000, pitch: 0, heading: 0
    )
    var minimumCameraDistance: Double?
    var showsCompass = false
    private(set) var markers: [any MapMarker] = []
    var hidden: Set<ObjectIdentifier> = []
    private(set) var selected: [any MapMarker] = []
    /// Set: the first whole frame waits for `draw()`; else it is there at once.
    var drawsLater = false
    private var onDrawn: (@MainActor () -> Void)?

    func whenDrawn(_ drawn: @escaping @MainActor () -> Void) {
        if drawsLater { onDrawn = drawn } else { drawn() }
    }

    func draw() { onDrawn?() }

    func point(for coordinate: CLLocationCoordinate2D) -> CGPoint {
        let point = MapPoint(coordinate)
        let scale = zoomScale
        return CGPoint(x: (point.x - visibleRect.minX) * scale, y: (point.y - visibleRect.minY) * scale)
    }

    func coordinate(for point: CGPoint) -> CLLocationCoordinate2D {
        let scale = zoomScale
        guard scale > 0 else { return region.center }
        return MapPoint(x: visibleRect.minX + point.x / scale, y: visibleRect.minY + point.y / scale).coordinate
    }

    func setCamera(_ camera: MapCamera, motion: MapCameraMotion) { self.camera = camera }
    func setRegion(_ region: MapRegion, motion: MapCameraMotion) { self.region = region }
    func setVisibleRect(_ rect: MapRect, motion: MapCameraMotion) {
        visibleRect = rect
        onVisibleRect?(rect, motion)
    }
    var onVisibleRect: ((MapRect, MapCameraMotion) -> Void)?
    func fit(_ rect: MapRect, insets: UIEdgeInsets, motion: MapCameraMotion) { visibleRect = rect }

    func markers(in rect: MapRect) -> [any MapMarker] {
        markers.filter { rect.contains(MapPoint($0.coordinate)) }
    }

    func addMarkers(_ markers: [any MapMarker]) { self.markers += markers }

    func removeMarkers(_ leaving: [(id: String, marker: any MapMarker)]) {
        markers.removeAll { marker in leaving.contains { $0.marker === marker } }
    }

    var departingMarkers: [String: any MapMarker] { [:] }
    func reclaimMarker(_ id: String) -> (any MapMarker)? { nil }
    func refreshMarker(_ marker: any MapMarker) { refreshed.append(marker) }
    private(set) var refreshed: [any MapMarker] = []
    func markerCard(for marker: any MapMarker) -> PinCardView? { nil }

    func setMarkerHidden(_ hidden: Bool, for marker: any MapMarker) {
        if hidden { self.hidden.insert(ObjectIdentifier(marker)) } else { self.hidden.remove(ObjectIdentifier(marker)) }
    }

    func selectMarker(_ marker: any MapMarker) {
        selected.append(marker)
        delegate?.canvas(self, didTap: marker, picture: nil)
    }

    // MARK: A face asked for by name (`MapMarkerHearing`)

    var fingerTouches = 0
    /// Whether a marker's face is drawn, 48 pt wide on its point.
    var draws: (any MapMarker) -> Bool = { _ in true }
    /// The face heard; asked for another, it does as `onHear` says.
    var heard: (any MapMarker)?
    var onHear: ((any MapMarker) -> Void)?

    func drawnMarkerFrame(for marker: any MapMarker) -> CGRect? {
        guard draws(marker) else { return nil }
        let point = point(for: marker.coordinate)
        return CGRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48)
    }

    func hears(_ marker: any MapMarker) -> Bool { heard === marker }

    func hear(_ marker: any MapMarker) {
        guard let onHear else { return heard = marker }
        onHear(marker)
    }

    let countries: any MapCountryLayer = FakeCountryLayer()
    func hostDidAppear() {}

    // MARK: Driving the events

    func startMoving() { delegate?.canvasWillMove(self) }
    func rest() { delegate?.canvasDidRest(self) }
}

/// Countries with no map: it records what it is told.
@MainActor
final class FakeCountryLayer: MapCountryLayer {
    var onMapTapped: ((CountryAtlas.Country?) -> Void)?
    var onTouchDown: (() -> Void)?
    var onMapGesture: (() -> Void)?
    var access: (any CountryAccess)?
    private(set) var selectedCode: String?
    private(set) var hasBorders = false

    func install() { hasBorders = true }
    func refreshStyles() {}
    func select(_ code: String?, animated: Bool) { selectedCode = code }
}

/// Writes down what a canvas tells its delegate, in order.
@MainActor
final class RecordingCanvasDelegate: MapCanvasDelegate {
    enum Event: Equatable {
        case willMove, didRest, didShow(Int), didTap(ObjectIdentifier), touchDown
        case touchEnded(cancelled: Bool)
    }

    private(set) var events: [Event] = []

    func canvasWillMove(_ canvas: any MapCanvas) { events.append(.willMove) }
    func canvasDidRest(_ canvas: any MapCanvas) { events.append(.didRest) }
    func canvas(_ canvas: any MapCanvas, didShow markers: [any MapMarker]) { events.append(.didShow(markers.count)) }
    func canvas(_ canvas: any MapCanvas, didTap marker: any MapMarker, picture: UIImage?) {
        events.append(.didTap(ObjectIdentifier(marker)))
    }
    func canvas(_ canvas: any MapCanvas, touchDownOn marker: any MapMarker) { events.append(.touchDown) }
    func canvas(_ canvas: any MapCanvas, touchEndedOn marker: any MapMarker, cancelled: Bool) {
        events.append(.touchEnded(cancelled: cancelled))
    }
    func canvas(_ canvas: any MapCanvas, dressFor marker: any MapMarker) -> MapMarkerDress { .neutral }
}
