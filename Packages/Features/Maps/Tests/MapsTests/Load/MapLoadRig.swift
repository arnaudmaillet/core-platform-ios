import CoreLocation
import CoreModels
import CoreVideo
import MediaCore
import MediaCoreFixtures
import Metal
import QuartzCore
import Testing
import TestSupport
import UIKit
@testable import Maps

/// The faces' own drawing path with no map view (#3128, the load suite): the
/// store, the scene and the atlas as the canvas wires them, under a flat
/// camera the test moves. Each `frame()` is one of Mapbox's.
///
/// No network, no Mapbox and no duration: a test reads counts.
@MainActor
final class MapLoadRig: MapFacesSceneHost, MapboxMarkerStoreHost {
    static let screen = CGSize(width: 430, height: 932)

    let scene: MapFacesScene
    let store: MapboxMarkerStore
    private(set) var centre: CLLocationCoordinate2D
    private(set) var zoom: Double
    private var shown: [PostID: MapAnnotation] = [:]
    /// What the server has, and what it answers for the camera's view.
    private let posts: [MapPin]

    init(
        posts: [MapPin], centre: CLLocationCoordinate2D, zoom: Double,
        imagePipeline: ImagePipeline = ImagePipeline(fetcher: PlaceholderImageFetcher()),
        iconCatalog: (any AnimatedIconProviding)? = nil, previewCatalog: AnimatedIconCatalog? = nil
    ) throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        self.posts = posts
        self.centre = centre
        self.zoom = zoom
        scene = MapFacesScene(map: nil, reduceMotion: false)
        scene.renderer.renderingWillStart(
            device, colorPixelFormat: MTLPixelFormat.bgra8Unorm.rawValue,
            depthStencilPixelFormat: MTLPixelFormat.invalid.rawValue
        )
        store = MapboxMarkerStore(
            faces: scene, imagePipeline: imagePipeline, iconCatalog: iconCatalog, previewCatalog: previewCatalog
        )
        scene.host = self
        scene.installForTests()
        store.host = self
        // No time passes: a frame builds every card waiting, so that a test
        // reads the same counts at each run (`MapArrivalsTests` has a clock).
        store.clock = { 0 }
    }

    // MARK: - The canvas's part

    var facesVisibleRect: MapRect { MapboxCameraMath.visibleRect(center: centre, zoom: zoom, size: Self.screen) }
    var facesCameraIsMoving: Bool { false }
    var facesSheetsMayPlay: Bool { true }
    func facesPaceChanged(_ pace: MapFacesRepaintPace) {}
    func facesDidLayOut() {}
    func dress(for marker: any MapMarker) -> MapMarkerDress { .neutral }
    var arrivalsCentre: MapPoint { MapPoint(centre) }
    func didFirstDraw(_ markers: [any MapMarker]) {}

    /// `pins` as faces straight into the scene, no marker view behind them:
    /// thousands of them.
    func addFaces(_ pins: [MapPin]) {
        for (number, pin) in pins.enumerated() {
            scene.addSynthetic(
                id: pin.postID.rawValue, coordinate: CLLocationCoordinate2D(pin), likes: Double(number), number: number
            )
        }
    }

    // MARK: - The camera

    /// The camera there, and the answer for its view: posts that left the
    /// view leave the map, as the view model has it.
    func look(at centre: CLLocationCoordinate2D, zoom: Double) {
        (self.centre, self.zoom) = (centre, zoom)
        let visible = facesVisibleRect
        let answer = posts.filter { visible.contains(MapPoint(CLLocationCoordinate2D($0))) }
        let diff = MapAnnotationDiffer.diff(from: shown.mapValues(\.pin), to: answer)
        store.remove(diff.removed.compactMap { shown.removeValue(forKey: $0.postID) })
        let arrived = diff.added.map(MapAnnotation.init(pin:))
        for marker in arrived { shown[marker.pin.postID] = marker }
        store.add(arrived)
    }

    /// The camera moved by `offset` points of the screen.
    func pan(_ offset: CGVector) {
        let rect = facesVisibleRect
        let perPoint = rect.width / Self.screen.width
        let mid = MapPoint(x: rect.midX - offset.dx * perPoint, y: rect.midY - offset.dy * perPoint)
        look(at: mid.coordinate, zoom: zoom)
    }

    /// One of Mapbox's frames, the store's own step before it.
    @discardableResult
    func frame(at now: CFTimeInterval = CACurrentMediaTime()) -> MapFacesDrawList {
        store.step(at: now)
        return drawOnly()
    }

    @discardableResult
    func drawOnly() -> MapFacesDrawList {
        scene.renderer.drawList(for: MapFacesProjectionTests.flatFrame(centre: centre, zoom: zoom))
    }

    /// Frames until every post is dressed and nothing moves.
    func rest() async -> Bool {
        // The markers' clock waits for their covers: decoded beside the other
        // tests, they can take longer than a marker is watched. Only then is
        // it put past the watch, so that it ends.
        let waiting = CACurrentMediaTime()
        return await settle {
            let allDrawn = store.drawnCount == shown.count
            let now = allDrawn ? CACurrentMediaTime() + MapboxMarkerStore.watchSeconds * 2 : waiting
            for _ in 0..<8 { frame(at: now) }
            return allDrawn && !scene.isAnimating && store.heldCounts["markers.queued"] == 0
                && store.heldCounts["markers.leaving"] == 0
        }
    }

    var heldCounts: [String: Int] { scene.heldCounts.merging(store.heldCounts) { $0 + $1 } }

    /// The post's face on the map.
    func id(_ post: PostID) -> String? { shown[post].flatMap { store.id(of: $0) } }

    /// Every face's id, in the order the store took them.
    var ids: [String] { store.order }

    /// A decoded frame, as the player hands one: 720 × 1,280.
    static func clipFrame() throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:]]
            as CFDictionary
        CVPixelBufferCreate(nil, 720, 1_280, kCVPixelFormatType_32BGRA, attributes, &buffer)
        return try #require(buffer)
    }

    // MARK: - Posts

    /// `rows` × `columns` posts around `centre`, `spacing` points apart at
    /// `zoom`: far enough apart that each keeps its face there.
    static func field(
        _ name: String, around centre: CLLocationCoordinate2D, zoom: Double, rows: Int, columns: Int,
        spacing: Double = 104
    ) -> [MapPin] {
        let perPoint = WebMercator.worldSide / MapboxCameraMath.worldPoints(zoom: zoom)
        let middle = MapPoint(centre)
        return (0..<rows * columns).map { index in
            let column = Double(index % columns) - Double(columns - 1) / 2
            let row = Double(index / columns) - Double(rows - 1) / 2
            let point = MapPoint(
                x: middle.x + column * spacing * perPoint, y: middle.y + row * spacing * perPoint
            ).coordinate
            return MapPin(
                postID: PostID("\(name)-\(index)"), latitude: point.latitude, longitude: point.longitude,
                // A media post joins the map once its cover is in.
                thumbnailURL: index % 3 == 0 ? nil : URL(string: "mock://cover/\(name)-\(index)?w=64&h=64"),
                kind: index % 3 == 0 ? .text : index % 3 == 1 ? .photo : .video,
                likeCount: Int64(index)
            )
        }
    }
}

extension CLLocationCoordinate2D {
    fileprivate init(_ pin: MapPin) { self.init(latitude: pin.latitude, longitude: pin.longitude) }
}
