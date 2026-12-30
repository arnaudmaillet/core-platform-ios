import CoreModels
import CoreNavigation
import CoreStorage
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import Testing
import TestSupport
import Transitions
import UIKit
@testable import Maps

/// How a channel's marker opens its thread (#3229): flown behind the switch,
/// for a member; pushed as before without it; and a guest is asked in first,
/// whatever the switch says.
@MainActor
struct MapChannelFlightTests {
    private struct Posts: GeoDiscoveryProviding {
        func queryTile(_ viewport: MapViewport, filter: MapFilter?) async throws -> TileResult {
            TileResult(pins: [], tileCount: 1)
        }
    }

    private struct NoClip: VideoSource {
        func playableURL(for url: URL) async throws -> URL { url }
    }

    private final class Thread: UIViewController, ZoomTransitionDestination {
        func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { view.convert(view.bounds, to: container) }
        func zoomFlightChrome() -> UIView? { nil }
        func setZoomContentHidden(_ hidden: Bool) {}
        func zoomTransitionDidEnd() {}
        var isReadyForInteractiveDismissal: Bool { true }
        func setContentScrollEnabled(_ enabled: Bool) {}
    }

    @MainActor
    private final class Opened {
        var made: [ConversationID] = []
        var routed: [ConversationID] = []
    }

    private struct Rig {
        let map: MapsViewController
        let stack: UINavigationController
        let window: UIWindow
        let marker: MapAnnotation
        let opened: Opened
    }

    private func rig(isMember: Bool = true) throws -> Rig {
        let canvas = FakeMapCanvas()
        let opened = Opened()
        let defaults = try #require(UserDefaults(suiteName: "MapChannelFlightTests-\(UUID().uuidString)"))
        let map = MapsViewController(
            viewModel: MapsViewModel(repository: Posts(), localCache: nil, justPublished: nil),
            rowPeople: MapRowFeedTests.Source([]), followEvents: nil,
            favorites: MapFavoritesStore(defaults: defaults, scope: StorageScope()),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            videoPlayback: VideoPlaybackController(source: NoClip(), poolSize: 1, capacity: 1),
            makeSnapFeed: { _, _ in UIViewController() }, pushPlainSnapFeed: { _, _, _, _, _ in },
            prewarm: { _ in }, prewarmTextOpenings: { _ in }, openProfile: { _, _ in },
            openConversation: { _, _ in },
            openChannel: { opened.routed.append($0.channel.conversationID) },
            makeChannel: {
                opened.made.append($0.channel.conversationID)
                return Thread()
            },
            isMember: { isMember }, canvas: canvas
        )
        let window = UIWindow(frame: canvas.view.frame)
        let stack = UINavigationController(rootViewController: map)
        window.rootViewController = stack
        window.isHidden = false
        window.layoutIfNeeded()
        let marker = MapAnnotation(pin: MapPin(
            postID: PostID("p"), latitude: 0, longitude: 0, thumbnailURL: nil, kind: .text,
            embed: .channel(ChannelEmbed(conversationID: ConversationID("ch-film"), name: "Film stock club"))
        ))
        let point = MapPoint(marker.coordinate)
        canvas.visibleRect = MapRect(x: point.x - 390, y: point.y - 844, width: 780, height: 1_688)
        canvas.addMarkers([marker])
        return Rig(map: map, stack: stack, window: window, marker: marker, opened: opened)
    }

    @Test func behindTheSwitchAMemberFliesIn() async throws {
        let rig = try rig()
        defer { rig.window.isHidden = true }
        let opening = try #require(
            MapsViewController.showcaseOpening(of: rig.marker.pin, author: nil, showsEmbed: true)
        )
        rig.map.show(opening, from: rig.marker, fliesWords: true)
        #expect(rig.opened.made == [ConversationID("ch-film")] && rig.opened.routed.isEmpty)
        #expect(rig.stack.topViewController is Thread)
        #expect(rig.map.activeSession != nil, "pushed without its flight")
        // A second tap while it opens: held, and nothing more is built.
        rig.map.show(opening, from: rig.marker, fliesWords: true)
        #expect(rig.opened.made.count == 1 && rig.opened.routed.isEmpty)
        #expect(await TestSupport.settle { rig.stack.transitionCoordinator == nil })
    }

    @Test func withoutItTheThreadIsPushedAsBefore() throws {
        let rig = try rig()
        defer { rig.window.isHidden = true }
        let opening = try #require(
            MapsViewController.showcaseOpening(of: rig.marker.pin, author: nil, showsEmbed: true)
        )
        rig.map.show(opening, from: rig.marker, fliesWords: false)
        #expect(rig.opened.made.isEmpty && rig.opened.routed == [ConversationID("ch-film")])
        #expect(rig.map.activeSession == nil)
    }

    @Test func aGuestIsAskedInFirst() throws {
        let rig = try rig(isMember: false)
        defer { rig.window.isHidden = true }
        let opening = try #require(
            MapsViewController.showcaseOpening(of: rig.marker.pin, author: nil, showsEmbed: true)
        )
        rig.map.show(opening, from: rig.marker, fliesWords: true)
        #expect(rig.opened.made.isEmpty && rig.opened.routed == [ConversationID("ch-film")])
        #expect(rig.map.activeSession == nil)
    }
}
