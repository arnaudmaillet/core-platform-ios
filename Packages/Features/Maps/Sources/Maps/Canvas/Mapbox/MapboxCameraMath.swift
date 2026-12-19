import CoreLocation
import UIKit

/// The arithmetic between the seam's camera (`MapCamera`, `MapRegion`,
/// `MapRect`, in map points and degrees) and Mapbox's (a zoom level), #2612. Pure, for
/// tests.
///
/// - **Zoom ↔ map points.** Mapbox draws the world `512 · 2^zoom` points wide
///   (512-point tiles), so a view `w` points wide at `zoom` shows
///   `w · worldSide / (512 · 2^zoom)` map points — the visible rect the
///   clustering's scale is read from. At globe zoom that is the scale at the
///   centre, which is where Mapbox keeps the globe continuous with the flat map.
/// - **Zoom ↔ camera distance.** The depth ceiling and the QA camera speak in
///   metres of camera distance: the distance from which Mapbox's field of view
///   sees the view's height at that zoom and latitude.
enum MapboxCameraMath {
    /// Mapbox's tile side, in points: the world is 512 points wide at zoom 0.
    static let tileSize: Double = 512
    /// The zoom range the map allows.
    static let zoomRange: ClosedRange<Double> = 0...22
    /// Mapbox's vertical field of view, in degrees.
    static let fieldOfView: Double = 36.8699
    /// The Earth's circumference at the equator, metres (Web Mercator's).
    static let earthCircumference: Double = 40_075_016.686

    /// The world's width in screen points at `zoom`.
    static func worldPoints(zoom: Double) -> Double { tileSize * exp2(zoom) }

    /// The map points a view `size` wide shows at `zoom`, centred on `center`.
    static func visibleRect(center: CLLocationCoordinate2D, zoom: Double, size: CGSize) -> MapRect {
        let perPoint = WebMercator.worldSide / worldPoints(zoom: zoom)
        let width = Double(size.width) * perPoint
        let height = Double(size.height) * perPoint
        let mid = MapPoint(center)
        return MapRect(x: mid.x - width / 2, y: mid.y - height / 2, width: width, height: height)
    }

    /// The zoom at which `rect` just fits a view `size` wide, clamped.
    static func zoom(fitting rect: MapRect, in size: CGSize) -> Double {
        guard rect.width > 0, rect.height > 0, size.width > 0, size.height > 0 else { return zoomRange.lowerBound }
        let byWidth = Double(size.width) * WebMercator.worldSide / (tileSize * rect.width)
        let byHeight = Double(size.height) * WebMercator.worldSide / (tileSize * rect.height)
        return clamp(log2(min(byWidth, byHeight)))
    }

    /// The rect of map points `region` covers: its span about its centre.
    static func rect(of region: MapRegion) -> MapRect {
        let north = CLLocationCoordinate2D(
            latitude: min(region.center.latitude + region.span.latitudeDelta / 2, WebMercator.latitudeLimit),
            longitude: region.center.longitude - region.span.longitudeDelta / 2
        )
        let south = CLLocationCoordinate2D(
            latitude: max(region.center.latitude - region.span.latitudeDelta / 2, -WebMercator.latitudeLimit),
            longitude: region.center.longitude + region.span.longitudeDelta / 2
        )
        let width = region.span.longitudeDelta / 360 * WebMercator.worldSide
        let top = MapPoint(north).y
        let bottom = MapPoint(south).y
        return MapRect(x: MapPoint(north).x, y: top, width: width, height: max(bottom - top, 0))
    }

    /// The zoom that frames `region` in a view `size` wide: the whole span
    /// shows.
    static func zoom(fitting region: MapRegion, in size: CGSize) -> Double {
        zoom(fitting: rect(of: region), in: size)
    }

    /// Metres of camera distance at `zoom` over `latitude`, for a view
    /// `viewHeight` points tall.
    static func distance(zoom: Double, latitude: Double, viewHeight: Double) -> Double {
        let metresPerPoint = earthCircumference * max(cos(latitude * .pi / 180), 0.01) / worldPoints(zoom: zoom)
        let visibleHeight = max(viewHeight, 1) * metresPerPoint
        return visibleHeight / 2 / tan(fieldOfView * .pi / 360)
    }

    /// The zoom at `distance` metres over `latitude`, the inverse, clamped.
    static func zoom(distance: Double, latitude: Double, viewHeight: Double) -> Double {
        guard distance > 0 else { return zoomRange.upperBound }
        let visibleHeight = distance * 2 * tan(fieldOfView * .pi / 360)
        let metresPerPoint = visibleHeight / max(viewHeight, 1)
        let points = earthCircumference * max(cos(latitude * .pi / 180), 0.01) / metresPerPoint
        return clamp(log2(points / tileSize))
    }

    /// Whether a move from `fromZoom` to `toZoom`, its centre travelling
    /// `screens` view widths, is a flight (Mapbox's `fly`: out, across, back
    /// in) rather than an ease: the docked city, a country, the offer's close.
    static func isFlight(fromZoom: Double, toZoom: Double, screens: Double) -> Bool {
        abs(toZoom - fromZoom) >= 2 || screens >= 2
    }

    /// The ease of a short engine-standard move (`MapCameraMotion.standard`).
    static let standardEaseDuration: TimeInterval = 0.4

    static func clamp(_ zoom: Double) -> Double {
        guard zoom.isFinite else { return zoomRange.lowerBound }
        return min(max(zoom, zoomRange.lowerBound), zoomRange.upperBound)
    }

    /// `target` moved by whole turns the short way round from `start`.
    /// ⚠️ A CAMERA EASE RUNS THE RAW LONGITUDE: from -170° to 120° it crossed
    /// the Atlantic, not the Pacific (the owner 2026-12-09). A half turn
    /// exactly has two ways: east if `eastOnTie`, else west.
    static func shortWay(to target: Double, from start: Double, eastOnTie: Bool) -> Double {
        var value = target
        while value - start > 180 { value -= 360 }
        while value - start < -180 { value += 360 }
        guard abs(abs(value - start) - 180) <= 1e-6 else { return value }
        if eastOnTie, value < start { value += 360 }
        if !eastOnTie, value > start { value -= 360 }
        return value
    }
}
