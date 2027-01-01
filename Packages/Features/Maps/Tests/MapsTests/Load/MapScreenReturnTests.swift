import CoreLocation
import CoreModels
import CoreStorage
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import Testing
import TestSupport
import UIKit
@testable import Maps

/// Level 1 of the load suite (#3128): the map left for a reader and come back
/// to, fifty times — one map, the same views, gestures and pins — and a map
/// let go leaves nothing behind.
@MainActor
struct MapScreenReturnTests {
    private struct Posts: GeoDiscoveryProviding {
        let pins: [MapPin]
        func queryTile(_ viewport: MapViewport, filter: MapFilter?) async throws -> TileResult {
            TileResult(pins: pins, tileCount: 1)
        }
    }

    private struct NoClip: VideoSource {
        func playableURL(for url: URL) async throws -> URL { url }
    }

    static func screen(
        _ canvas: FakeMapCanvas, justPublished: JustPublishedPosts? = nil,
        makeReader: @escaping @MainActor () -> UIViewController = { UIViewController() },
        locator: (any CurrentCountryLocating)? = nil, homeTapNotice: MapHomeTapNotice? = nil, isMember: Bool = true
    ) throws -> MapsViewController {
        let home = MapLoadJourney.home
        let pins = MapLoadRig.field("home", around: home, zoom: 13, rows: 6, columns: 4)
        let defaults = try #require(UserDefaults(suiteName: "MapScreenReturnTests-\(UUID().uuidString)"))
        canvas.visibleRect = MapboxCameraMath.visibleRect(center: home, zoom: 13, size: canvas.view.bounds.size)
        canvas.region = MapRegion(center: home, span: MapSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))
        return MapsViewController(
            viewModel: MapsViewModel(
                repository: Posts(pins: pins), localCache: nil, justPublished: justPublished
            ), rowPeople: MapRowFeedTests.Source([]),
            followEvents: nil, favorites: MapFavoritesStore(defaults: defaults, scope: StorageScope()),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            videoPlayback: VideoPlaybackController(source: NoClip(), poolSize: 1, capacity: 1),
            makeSnapFeed: { _, _ in makeReader() }, pushPlainSnapFeed: { _, _, _, _, _ in },
            prewarm: { _ in }, prewarmTextOpenings: { _ in }, openProfile: { _, _ in },
            openConversation: { _, _ in }, isMember: { isMember }, locator: locator, homeTapNotice: homeTapNotice, canvas: canvas
        )
    }

    private func counts(_ map: MapsViewController) -> [String: Int] {
        let tree = MapboxCanvas.tree(of: map.view)
        return map.heldCounts.merging(["views": tree.views, "gestures": tree.gestures]) { $0 + $1 }
    }

    @Test func fiftyReadersLeaveTheMapAsItWas() async throws {
        let canvas = FakeMapCanvas()
        let map = try Self.screen(canvas)
        let window = UIWindow(frame: canvas.view.frame)
        let navigation = UINavigationController(rootViewController: map)
        window.rootViewController = navigation
        window.isHidden = false
        defer { window.isHidden = true }

        func visitReader() async {
            let reader = UIViewController()
            navigation.pushViewController(reader, animated: false)
            navigation.view.layoutIfNeeded()
            await Task.yield()
            navigation.setViewControllers([map], animated: false)
            navigation.view.layoutIfNeeded()
            await Task.yield()
        }
        await visitReader()
        #expect(await settle { (map.heldCounts["screen.pins"] ?? 0) > 0 && !canvas.markers.isEmpty }, "no pin came")
        let start = counts(map)
        for _ in 0..<50 { await visitReader() }
        let settled = await settle(looks: 300) { counts(map) == start }
        #expect(settled, "\(MapHeldObjectsTests.changes(start, counts(map)))")
        #expect(canvas.markers.count == start["screen.pins"])
    }

    @Test func aMapLetGoIsFreed() async throws {
        weak var held: MapsViewController?
        try await { @MainActor in
            let map = try Self.screen(FakeMapCanvas())
            held = map
            map.loadViewIfNeeded()
            map.beginAppearanceTransition(true, animated: false)
            map.endAppearanceTransition()
            await Task.yield()
            map.beginAppearanceTransition(false, animated: false)
            map.endAppearanceTransition()
        }()
        #expect(await settle(looks: 500) { held == nil }, "a map no one shows is still alive")
    }
}
