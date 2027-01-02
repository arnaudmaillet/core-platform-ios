import CoreLocation
import CoreModels
import CoreStorage
import Foundation
import QuartzCore
import Testing
import TestSupport
import UIKit
@testable import Maps

/// "View" on a post just published (#3108): the map goes to it and its face
/// is the one heard. And a post published while the app was away: its face is
/// there on the way back, with no touch.
@MainActor
struct MapPostShowingTests {
    private let published = JustPublishedPosts(viewerEvents: ViewerEvents())
    private let canvas = FakeMapCanvas()
    private let map: MapsViewController
    private let window: UIWindow
    private let mine = PostID("mine")
    /// Where `MapJustPublishedTests.entry` publishes.
    private let point: PostPlacePoint

    init() throws {
        map = try MapScreenReturnTests.screen(canvas, justPublished: published)
        window = UIWindow(frame: canvas.view.frame)
        point = try #require(PostPlaceAreas(cities: [], country: { _, _ in nil })
            .point(latitude: 48.8566, longitude: 2.3522, at: .precise))
        // The engine's part: the region follows the camera, and it comes to
        // rest.
        canvas.onVisibleRect = { [canvas] rect, _ in Self.camera(of: canvas, on: rect) }
    }

    private static func camera(of canvas: FakeMapCanvas, on rect: MapRect) {
        canvas.visibleRect = rect
        let north = MapPoint(x: rect.minX, y: rect.minY).coordinate, south = MapPoint(x: rect.maxX, y: rect.maxY).coordinate
        canvas.region = MapRegion(
            center: MapPoint(x: rect.midX, y: rect.midY).coordinate,
            span: MapSpan(
                latitudeDelta: north.latitude - south.latitude,
                longitudeDelta: rect.width / WebMercator.worldSide * 360
            )
        )
        canvas.rest()
    }

    /// The map on screen, `times` as wide as what frames the post, its middle
    /// `offset` of that width east of it.
    private func open(_ times: Double, offset: Double = 0) async {
        window.rootViewController = map
        window.isHidden = false
        window.layoutIfNeeded()
        let frame = self.frame
        let width = frame.width * times, height = frame.height * times
        Self.camera(of: canvas, on: MapRect(
            x: frame.midX - width / 2 + offset * frame.width, y: frame.midY - height / 2, width: width, height: height
        ))
        #expect(await settle { !canvas.markers.isEmpty }, "no pin came")
    }

    private var frame: MapRect {
        PostPlaceScene.frame(around: point, size: map.view.bounds.size, insets: map.chromeInsets)
    }

    private var marker: (any MapMarker)? { map.displayed[MapsViewController.singleIdentity(mine)] }

    private func isHeard() async -> Bool {
        await settle { marker != nil && canvas.heard === marker && map.mvp.postShowing.task == nil }
    }

    private func isFramed() -> Bool {
        abs(canvas.visibleRect.midX - frame.midX) < 1 && abs(canvas.visibleRect.width - frame.width) < 1
    }

    // MARK: - View

    /// Zoomed far out, on another continent, and seen from farther out.
    @Test(arguments: [(400.0, 0.0), (1.0, 4_000.0), (3.0, 0.1)])
    func theMapGoesToThePostAndHearsIt(times: Double, offset: Double) async {
        await open(times, offset: offset)
        published.add(MapJustPublishedTests.entry("mine"))
        var unshown = 0
        map.showPost(mine, at: point) { unshown += 1 }
        #expect(await isHeard())
        #expect(isFramed() && unshown == 0 && canvas.selected.isEmpty, "opened, or framed elsewhere")
    }

    @Test func fromCloserTheCameraStaysAtItsScale() async {
        await open(0.3, offset: 0.05)
        published.add(MapJustPublishedTests.entry("mine"))
        let before = canvas.visibleRect
        map.showPost(mine, at: point) {}
        #expect(await isHeard())
        #expect(canvas.visibleRect == before, "the camera went out")
    }

    /// The pick at rest hears another post of the city: View's wins.
    @Test func aNeighbourHeardMeanwhileGivesItBack() async throws {
        await open(1)
        published.add(MapJustPublishedTests.entry("mine"))
        let neighbour = try #require(canvas.markers.first { $0 !== marker })
        var asks = 0
        canvas.onHear = { [canvas] marker in
            asks += 1
            canvas.heard = asks < 3 ? neighbour : marker
        }
        map.showPost(mine, at: point) {}
        #expect(await isHeard())
        #expect(asks == 3)
    }

    @Test func amongSomeoneElsesPostsEveryonesAreBack() async {
        await open(1)
        map.selectInRow(.person(ProfileID("tom")))
        map.viewModel.filterChanged(.profile(ProfileID("tom")))
        published.add(MapJustPublishedTests.entry("mine"))
        #expect(marker == nil && map.filterBar.selection != nil)
        map.showPost(mine, at: point) {}
        #expect(await isHeard())
        #expect(map.filterBar.selection == nil && map.viewModel.activeFilter == nil)
    }

    @Test func aFingerOnTheMapCallsItOff() async {
        await open(400)
        published.add(MapJustPublishedTests.entry("mine"))
        canvas.draws = { _ in false }
        var unshown = 0
        map.showPost(mine, at: point) { unshown += 1 }
        canvas.fingerTouches += 1
        #expect(await settle { map.mvp.postShowing.task == nil })
        canvas.draws = { _ in true }
        #expect(canvas.heard == nil && unshown == 0)
    }

    @Test func aFaceNeverDrawnSaysSoOnce() async {
        await open(1)
        published.add(MapJustPublishedTests.entry("mine"))
        canvas.draws = { [mine] in ($0 as? MapAnnotation)?.pin.postID != mine }
        map.mvp.postShowing.looks = 3
        var unshown = 0
        map.showPost(mine, at: point) { unshown += 1 }
        #expect(await settle { unshown > 0 })
        #expect(unshown == 1 && map.mvp.postShowing.task == nil)
    }

    /// It travels there, as the tap on Home does (#3278): never a cut, but
    /// under Reduce Motion.
    @Test(arguments: [true, false])
    func theMapTravelsToThePost(reduced: Bool) async {
        await open(400)
        published.add(MapJustPublishedTests.entry("mine"))
        map.mvp.postShowing.reducesMotion = { reduced }
        var motions: [MapCameraMotion] = []
        let moves = canvas.onVisibleRect
        canvas.onVisibleRect = { rect, motion in
            motions.append(motion)
            moves?(rect, motion)
        }
        map.showPost(mine, at: point) {}
        #expect(await isHeard())
        #expect(motions == [reduced ? .instant : .travel])
    }

    /// The looks a trip of `travel` looks takes, the face drawn `late` looks
    /// after the map is there. Nil: never.
    private func show(travel: Int?, late: Int?) async -> (looks: Int, unshown: Int) {
        await open(400)
        published.add(MapJustPublishedTests.entry("mine"))
        canvas.draws = { [mine] in ($0 as? MapAnnotation)?.pin.postID != mine }
        let arrives = canvas.onVisibleRect
        var target = canvas.visibleRect
        canvas.onVisibleRect = { [canvas] rect, _ in
            target = rect
            canvas.isTravelling = true
        }
        var looks = 0, unshown = 0
        map.mvp.postShowing.pause = { [canvas] in
            looks += 1
            if looks == travel {
                canvas.isTravelling = false
                arrives?(target, .travel)
            }
            if let travel, let late, looks == travel + late { canvas.draws = { _ in true } }
            await Task.yield()
        }
        map.showPost(mine, at: point) { unshown += 1 }
        #expect(await settle { map.mvp.postShowing.task == nil })
        return (looks, unshown)
    }

    /// The longest trip, then a face 3 s late: it still has its 4 s.
    @Test func theTripTakesNothingFromTheTimeTheFaceHas() async {
        let trip = MapPostShowingState.travelLooks, late = Int(3 / MapPostShowingState.look)
        let shown = await show(travel: trip, late: late)
        #expect(shown.unshown == 0 && shown.looks >= trip + late, "\(shown)")
        #expect(canvas.heard != nil && canvas.heard === marker)
    }

    @Test func aTripThatNeverEndsGivesUp() async {
        let shown = await show(travel: nil, late: nil)
        #expect(shown.unshown == 1, "\(shown)")
        #expect(shown.looks == MapPostShowingState.travelLooks + map.mvp.postShowing.looks)
    }

    // MARK: - Published while the app was away

    @Test func backInFrontOnlyThePostsPublishedAreDrawnAgain() async {
        await open(1)
        published.add(MapJustPublishedTests.entry("mine", mime: "video/mp4"))
        let before = canvas.refreshed.count
        map.showPublishedWhileAway()
        let refreshed = canvas.refreshed.dropFirst(before).compactMap { ($0 as? MapAnnotation)?.pin.postID }
        #expect(refreshed == [mine])
    }

    /// The map draws nothing while the app is away, its cover is still on its
    /// way when the first looks are over, and the app's last camera move holds
    /// the faces' layout until a touch. Nothing touches the map here.
    @Test func publishedWhileAwayItsFaceIsThereWithNoTouch() async throws {
        let home = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
        let rig = try MapLoadRig(
            posts: MapLoadRig.field("other", around: home, zoom: 15, rows: 1, columns: 2, spacing: 260),
            centre: home, zoom: 15
        )
        rig.look(at: home, zoom: 15)
        #expect(await rig.rest())
        rig.scene.holdLayout()
        #expect(rig.scene.hold.isHeld)
        func isLaid(_ marker: MapAnnotation) -> Bool {
            let id = rig.store.id(of: marker)
            return rig.scene.lastLayout?.entries.contains { $0.id == id && $0.tier.isFace } == true
        }

        let mine = MapAnnotation(pin: MapPin(
            postID: PostID("mine"), latitude: home.latitude, longitude: home.longitude,
            thumbnailURL: URL(string: "mock://cover/away?w=64&h=64"), kind: .photo
        ).justPublished(1))
        rig.store.add([mine])
        // The way back's first looks, long after it was published: in this
        // same turn, before its cover can land.
        for _ in 0..<8 { rig.store.step(at: CACurrentMediaTime() + MapboxMarkerStore.watchSeconds * 2) }
        #expect(!isLaid(mine) && rig.store.heldCounts["markers.link"] == 0, "the test proves nothing")

        rig.store.refresh(mine)
        let isThere = await settle {
            for _ in 0..<4 { rig.frame() }
            return isLaid(mine)
        }
        #expect(isThere, "its face waits for a touch")
    }
}
