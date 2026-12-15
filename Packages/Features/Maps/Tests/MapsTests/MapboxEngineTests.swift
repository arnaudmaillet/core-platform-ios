import CoreLocation
import CoreModels
import Foundation
import Testing
@testable import Maps

/// The map's engine (#2612; the only one, Debug and Release, since #2675):
/// what no longer chooses it, the base it asks Mapbox for, and the camera
/// arithmetic between the seam and Mapbox's zoom. None of it needs a map view
/// or a token (a map view in the test host would start Mapbox's renderer).
struct MapTokenTests {
    /// The token test reads the prefix alone: an unexpanded build setting or
    /// a secret token is no public token.
    @Test func onlyAPublicTokenCounts() {
        #expect(MapFlags.hasPublicToken("pk.test"))
        #expect(!MapFlags.hasPublicToken(nil))
        #expect(!MapFlags.hasPublicToken(""))
        #expect(!MapFlags.hasPublicToken("$(MAPBOX_ACCESS_TOKEN)"))
        #expect(!MapFlags.hasPublicToken("sk.secret"))
    }

    /// Without a public token (a simulator build), the map starts on the
    /// plain ground, a style with no source to fetch; with one, on the
    /// shipped style.
    @Test func aTokenlessBuildStartsOnAPlainGround() throws {
        #expect(MapboxTokenlessStyle.json(for: "pk.test") == nil)
        let json = try #require(MapboxTokenlessStyle.json(for: nil))
        #expect(MapboxTokenlessStyle.json(for: "$(MAPBOX_ACCESS_TOKEN)") == json)
        let style = try #require(
            try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        )
        #expect(style["version"] as? Int == 8)
        #expect((style["sources"] as? [String: Any])?.isEmpty == true)
        #expect((style["layers"] as? [[String: Any]])?.map { $0["type"] as? String } == ["background"])
    }
}

struct MapboxBaseStyleTests {
    @Test func theDefaultBaseIsFadedWithNoPOITransitOr3D() {
        let style = MapboxBaseStyle.launch(arguments: ["app"])
        #expect(style == MapboxBaseStyle(theme: .faded))
        let configs = style.configuration(dark: false)
        #expect(configs["theme"] == .string("faded"))
        #expect(configs["showPointOfInterestLabels"] == .bool(false))
        #expect(configs["showTransitLabels"] == .bool(false))
        #expect(configs["show3dObjects"] == .bool(false))
    }

    @Test func theOwnersComparisonArgumentTakesMonochrome() {
        let style = MapboxBaseStyle.launch(arguments: ["app", "-mapbox-theme", "monochrome"])
        #expect(style.theme == .monochrome)
        #expect(style.configuration(dark: false)["theme"] == .string("monochrome"))
    }

    @Test func anUnknownThemeKeepsFaded() {
        #expect(MapboxBaseStyle.launch(arguments: ["app", "-mapbox-theme", "neon"]).theme == .faded)
    }

    /// The diet is lit by the day in dark mode too (#2921): the night
    /// preset lights the map in blue; dark mode is the palette's.
    @Test func theDayLightsTheMapInLightAndDarkMode() {
        let style = MapboxBaseStyle()
        #expect(style.configuration(dark: false)["lightPreset"] == .string("day"))
        #expect(style.configuration(dark: true)["lightPreset"] == .string("day"))
    }
}

struct MapboxCameraMathTests {
    static let size = CGSize(width: 402, height: 874)
    static let paris = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)

    @Test func aCameraDistanceAndAZoomRoundTrip() {
        for zoom in stride(from: 1.0, through: 18.0, by: 1.7) {
            let distance = MapboxCameraMath.distance(zoom: zoom, latitude: Self.paris.latitude, viewHeight: 874)
            let back = MapboxCameraMath.zoom(distance: distance, latitude: Self.paris.latitude, viewHeight: 874)
            #expect(abs(back - zoom) < 1e-9)
        }
    }

    @Test func aCloserCameraIsADeeperZoom() {
        let far = MapboxCameraMath.zoom(distance: 3_000_000, latitude: 45, viewHeight: 874)
        let near = MapboxCameraMath.zoom(distance: 3_000, latitude: 45, viewHeight: 874)
        #expect(near > far)
    }

    @Test func theVisibleRectFramesTheZoomItWasReadAt() {
        let rect = MapboxCameraMath.visibleRect(center: Self.paris, zoom: 12, size: Self.size)
        #expect(abs(MapboxCameraMath.zoom(fitting: rect, in: Self.size) - 12) < 1e-9)
        let centre = MapPoint(x: rect.midX, y: rect.midY).coordinate
        #expect(abs(centre.latitude - Self.paris.latitude) < 1e-9)
        #expect(abs(centre.longitude - Self.paris.longitude) < 1e-9)
    }

    /// The clustering's scale on Mapbox: one screen point is the world's
    /// width over `512 · 2^zoom` points.
    @Test func theZoomScaleIsMapboxsWorldWidth() {
        let rect = MapboxCameraMath.visibleRect(center: Self.paris, zoom: 10, size: Self.size)
        let scale = Double(Self.size.width) / rect.width
        #expect(abs(scale - 512 * exp2(10) / WebMercator.worldSide) < 1e-12)
    }

    @Test func theWholeWorldFitsAtTheLowestZoom() {
        #expect(MapboxCameraMath.zoom(fitting: .world, in: Self.size) == 0)
    }

    @Test func aRegionFitsTheViewItsWholeSpanShowing() {
        let region = MapRegion(center: Self.paris, span: MapSpan(latitudeDelta: 0.09, longitudeDelta: 0.09))
        let zoom = MapboxCameraMath.zoom(fitting: region, in: Self.size)
        let shown = MapboxCameraMath.visibleRect(center: Self.paris, zoom: zoom, size: Self.size)
        let asked = MapboxCameraMath.rect(of: region)
        #expect(shown.width >= asked.width * 0.999_999)
        #expect(shown.height >= asked.height * 0.999_999)
        // Just fits: one axis is exactly the span's.
        #expect(abs(shown.width - asked.width) / asked.width < 1e-9 || abs(shown.height - asked.height) / asked.height < 1e-9)
    }

    @Test func aFarMoveFliesAndANearOneEases() {
        #expect(MapboxCameraMath.isFlight(fromZoom: 12, toZoom: 5, screens: 0.2))
        #expect(MapboxCameraMath.isFlight(fromZoom: 12, toZoom: 12, screens: 4))
        #expect(!MapboxCameraMath.isFlight(fromZoom: 12, toZoom: 12.5, screens: 0.5))
    }
}

/// The globe Mapbox draws below zoom 6, in map points (#2612).
struct MapGlobeProjectionTests {
    static let centre = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)

    /// Near the centre the globe and the flat map agree: Mapbox keeps them
    /// continuous there.
    @Test func nearTheCentreTheGlobeMeasuresAsTheFlatMap() {
        let globe = MapGlobeProjection(center: Self.centre)
        let near = CLLocationCoordinate2D(latitude: Self.centre.latitude + 0.01, longitude: Self.centre.longitude + 0.01)
        let onGlobe = globe.point(for: near)
        let flat = MapPoint(near)
        let origin = MapPoint(Self.centre)
        let globeOffset = hypot(onGlobe.x - origin.x, onGlobe.y - origin.y)
        let flatOffset = hypot(flat.x - origin.x, flat.y - origin.y)
        #expect(abs(globeOffset - flatOffset) / flatOffset < 0.001)
        #expect(globe.point(for: Self.centre) == origin)
    }

    /// Toward the rim the screen foreshortens: two pins 10° apart there stand
    /// far closer than the flat map says.
    @Test func towardTheRimTheGlobeBringsPinsTogether() {
        let globe = MapGlobeProjection(center: CLLocationCoordinate2D(latitude: 0, longitude: 0))
        let west = CLLocationCoordinate2D(latitude: 0, longitude: 70)
        let east = CLLocationCoordinate2D(latitude: 0, longitude: 80)
        let onGlobe = abs(globe.point(for: east).x - globe.point(for: west).x)
        let flat = abs(MapPoint(east).x - MapPoint(west).x)
        #expect(onGlobe < flat * 0.4)
    }

    @Test func theFarSideIsNeverMeasuredAgainstTheNearSide() {
        let globe = MapGlobeProjection(center: CLLocationCoordinate2D(latitude: 0, longitude: 0))
        let behind = globe.point(for: CLLocationCoordinate2D(latitude: 0, longitude: 179))
        #expect(behind.x > WebMercator.worldSide * 2)
        #expect(behind.y > WebMercator.worldSide * 2)
    }
}
