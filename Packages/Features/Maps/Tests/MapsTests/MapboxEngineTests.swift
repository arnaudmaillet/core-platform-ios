import CoreLocation
import CoreModels
import Foundation
import Testing
@testable import Maps

/// The Mapbox engine behind `-map-engine-mapbox` (#2612): which engine a
/// build gets, the base it asks Mapbox for, and the camera arithmetic between
/// the seam and Mapbox's zoom. None of it needs a map view or a token.
struct MapEngineSelectionTests {
    @Test func theFlagOffKeepsMapKit() {
        #expect(MapEngine.resolve(flagOn: false, token: "pk.test", isDebugBuild: true) == .mapKit)
    }

    @Test func theFlagOnWithAPublicTokenDrawsWithMapbox() {
        #expect(MapEngine.resolve(flagOn: true, token: "pk.test", isDebugBuild: true) == .mapbox)
    }

    @Test func theFlagOnWithoutATokenFallsBackToMapKitQuietly() {
        #expect(MapEngine.resolve(flagOn: true, token: nil, isDebugBuild: true) == .mapKit)
        #expect(MapEngine.resolve(flagOn: true, token: "", isDebugBuild: true) == .mapKit)
        // An unexpanded build setting, or a secret token, is no public token.
        #expect(MapEngine.resolve(flagOn: true, token: "$(MAPBOX_ACCESS_TOKEN)", isDebugBuild: true) == .mapKit)
        #expect(MapEngine.resolve(flagOn: true, token: "sk.secret", isDebugBuild: true) == .mapKit)
    }

    @Test func aReleaseBuildIsMapKitWhateverTheFlagSays() {
        #expect(MapEngine.resolve(flagOn: true, token: "pk.test", isDebugBuild: false) == .mapKit)
    }

    /// The test host carries no token: the suites never meet Mapbox.
    @Test func theTestHostDrawsWithMapKit() {
        #expect(MapEngine.current() == .mapKit)
    }
}

struct MapboxBaseStyleTests {
    @Test func theDefaultBaseIsFadedWithRoadLabelsAndNoPOITransitOr3D() {
        let style = MapboxBaseStyle.launch(arguments: ["app"])
        #expect(style == MapboxBaseStyle(theme: .faded, showsRoadLabels: true))
        let configs = style.configuration(dark: false)
        #expect(configs["theme"] == .string("faded"))
        #expect(configs["showPointOfInterestLabels"] == .bool(false))
        #expect(configs["showTransitLabels"] == .bool(false))
        #expect(configs["show3dObjects"] == .bool(false))
        #expect(configs["showRoadLabels"] == .bool(true))
        #expect(configs["showPlaceLabels"] == .bool(true))
    }

    @Test func theOwnersComparisonArgumentsTakeMonochromeAndTheRoadLabelsOff() {
        let style = MapboxBaseStyle.launch(arguments: ["app", "-mapbox-theme", "monochrome", "-mapbox-road-labels-off"])
        #expect(style.theme == .monochrome)
        #expect(!style.showsRoadLabels)
        #expect(style.configuration(dark: false)["theme"] == .string("monochrome"))
        #expect(style.configuration(dark: false)["showRoadLabels"] == .bool(false))
    }

    @Test func anUnknownThemeKeepsFaded() {
        #expect(MapboxBaseStyle.launch(arguments: ["app", "-mapbox-theme", "neon"]).theme == .faded)
    }

    @Test func theLightFollowsLightAndDarkMode() {
        let style = MapboxBaseStyle()
        #expect(style.configuration(dark: false)["lightPreset"] == .string("day"))
        #expect(style.configuration(dark: true)["lightPreset"] == .string("night"))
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

/// The globe the clustering measures on below zoom 6 (#2612).
struct MapClusterPositionsTests {
    static let centre = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)

    @Test func theFlatWorldIsMercator() {
        let coordinate = CLLocationCoordinate2D(latitude: 10, longitude: 20)
        #expect(MapClusterPositions.mercator.point(for: coordinate) == MapPoint(coordinate))
    }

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

    /// The engine on the globe: two pins near the rim that the flat map keeps
    /// apart would stand on each other on screen, so they group — and the
    /// group stands at their centroid on the map, not on the globe.
    @Test func onTheGlobeTheEngineGroupsPinsTheRimForeshortens() {
        let pins = [
            MapPin(postID: PostID("a"), latitude: 0, longitude: 70, thumbnailURL: URL(string: "mock://a"), kind: .photo),
            MapPin(postID: PostID("b"), latitude: 0, longitude: 88, thumbnailURL: URL(string: "mock://b"), kind: .photo),
        ]
        // A world zoom (the world 1448 points wide): a cell is 64 screen
        // points; the pins are 72 points apart on the flat map, 14 on the globe.
        let zoomScale = 512 * exp2(1.5) / WebMercator.worldSide
        let flat = MapClusterEngine.cluster(pins, zoomScale: zoomScale, cellPoints: 64)
        #expect(flat.count == 2)
        let globe = MapClusterPositions(globe: MapGlobeProjection(center: CLLocationCoordinate2D(latitude: 0, longitude: 0)))
        let curved = MapClusterEngine.cluster(pins, zoomScale: zoomScale, cellPoints: 64, positions: globe)
        #expect(curved.count == 1)
        #expect(abs((curved.first?.longitude ?? 0) - 79) < 1e-6)
    }
}
