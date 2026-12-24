import CoreGraphics
import CoreLocation
import CoreModels
import CoreNetworking
import CoreStorage
import Foundation
import Testing
import TestSupport
import UIKit
@testable import Maps

/// The viewer's new post on the map (#3108): there at once, once, above the
/// others, and its face lands.
@MainActor
struct MapJustPublishedTests {
    private static let paris = MapViewport.make(
        centerLat: 48.8566, centerLng: 2.3522, latitudeSpan: 0.09, longitudeSpan: 0.09
    )
    private static let tokyo = MapViewport.make(
        centerLat: 35.68, centerLng: 139.76, latitudeSpan: 0.09, longitudeSpan: 0.09
    )

    private final class Tiles: GeoDiscoveryProviding, @unchecked Sendable {
        private let lock = NSLock()
        private var _pins: [MapPin] = []
        private var _asks = 0
        private var _fails = false
        var pins: [MapPin] {
            get { lock.withLock { _pins } }
            set { lock.withLock { _pins = newValue } }
        }
        var fails: Bool {
            get { lock.withLock { _fails } }
            set { lock.withLock { _fails = newValue } }
        }
        var asks: Int { lock.withLock { _asks } }

        func queryTile(_ viewport: MapViewport, filter: MapFilter?) async throws -> TileResult {
            let fails = lock.withLock {
                _asks += 1
                return _fails
            }
            if fails { throw GeoDiscoveryError.transport(message: "x", failure: .offline) }
            return TileResult(pins: pins, tileCount: 1)
        }
    }

    /// The map's pins as its screen folds the diffs in.
    private final class Shown {
        var pins: [PostID: MapPin] = [:]
        var ids: Set<String> { Set(pins.keys.map(\.rawValue)) }
        func take(_ diff: MapAnnotationDiff) {
            for pin in diff.removed { pins[pin.postID] = nil }
            for pin in diff.added + diff.updated { pins[pin.postID] = pin }
        }
    }

    private let tiles = Tiles()
    private let published = JustPublishedPosts(viewerEvents: ViewerEvents())
    private let shown = Shown()

    private func map(at viewport: MapViewport = MapJustPublishedTests.paris) async -> MapsViewModel {
        tiles.pins = [Self.pin("other", likes: 900)]
        let map = MapsViewModel(repository: tiles, localCache: nil, justPublished: published)
        map.onDiff = { [shown] in shown.take($0) }
        map.viewportChanged(viewport)
        await settled { shown.ids == ["other"] }
        return map
    }

    private func settled(_ condition: () -> Bool) async {
        #expect(await settle { condition() })
    }

    private static func pin(_ id: String, likes: Int64 = 0) -> MapPin {
        MapPin(
            postID: PostID(id), latitude: 48.86, longitude: 2.35, thumbnailURL: nil, kind: .text, likeCount: likes
        )
    }

    static func entry(
        _ id: String, by author: String = "ava", mime: String? = nil, onMap: Bool = true
    ) -> FeedEntry {
        let author = ProfileID(author)
        let media = mime.map {
            [MediaAttachment(
                url: URL(string: "https://cdn/x"), thumbnailURL: URL(string: "https://cdn/x-poster"), mimeType: $0,
                pixelWidth: 4, pixelHeight: 5
            )]
        }
        let post = Post(id: PostID(id), authorID: author, caption: "Hi", attachments: media ?? [], publishedAt: Date())
        let point = PostPlaceAreas(cities: [], country: { _, _ in nil })
            .point(latitude: 48.8566, longitude: 2.3522, at: .precise)
        return FeedEntry(
            post: onMap ? post.with(mapPoint: point) : post,
            author: AuthorSummary(id: author, handle: "ava", displayName: "Ava", avatarURL: nil)
        )
    }

    // MARK: - On the map

    @Test(arguments: [nil, "image/jpeg", "video/mp4"])
    func aNewPostIsOnTheMapWithoutAnAnswer(mime: String?) async throws {
        let map = await self.map()
        let asks = tiles.asks
        var told = 0
        map.onPublished = { told += 1 }

        published.add(Self.entry("mine", mime: mime))

        #expect(shown.ids == ["other", "mine"], "it waited for a query")
        #expect(tiles.asks == asks && told == 1)
        let pin = try #require(shown.pins[PostID("mine")])
        #expect(pin.isJustPublished && pin.isText == (mime == nil) && pin.likeCount == 0)
        #expect(pin.thumbnailURL?.absoluteString == (mime == nil ? nil : "https://cdn/x-poster"))
        #expect(shown.pins[PostID("other")]?.isJustPublished == false)
    }

    @Test func onePostOnceTheTileHoldsItAndTheTileIsRightFromThen() async {
        let map = await self.map()
        published.add(Self.entry("mine"))

        // An answer from before the post keeps it.
        var answers = 0
        map.onAnswered = { answers += 1 }
        map.viewportChanged(Self.paris)
        await settled { answers == 1 }
        #expect(shown.ids == ["other", "mine"])

        tiles.pins = [Self.pin("other", likes: 900), Self.pin("mine", likes: 3)]
        map.viewportChanged(Self.paris)
        await settled { shown.pins[PostID("mine")]?.likeCount == 3 }
        #expect(shown.pins.count == 2, "the post twice")
        #expect(shown.pins[PostID("mine")]?.isJustPublished == true, "it fell behind the others at the answer")

        // Deleted from another phone.
        tiles.pins = [Self.pin("other", likes: 900)]
        map.viewportChanged(Self.paris)
        await settled { shown.ids == ["other"] }
    }

    @Test func aDeletedPostLeavesTheMapAtOnce() async {
        let map = await self.map()
        published.add(Self.entry("mine"))
        // Kept aside while someone's posts are shown, it does not come back.
        map.filterChanged(.profile(ProfileID("ava")))
        #expect(shown.ids.contains("mine"))
        published.remove(PostID("mine"))
        #expect(!shown.ids.contains("mine"))
        map.filterChanged(nil)
        #expect(shown.ids == ["other"])
    }

    /// While Undo is offered the server still has it, and its tiles too.
    @Test func aPostBeingDeletedStaysOffWhateverTheTileHoldsAndUndoBringsItBack() async {
        let map = await self.map()
        published.add(Self.entry("mine"))
        published.withhold(PostID("mine"))
        #expect(shown.ids == ["other"])
        tiles.pins = [Self.pin("other", likes: 900), Self.pin("mine")]
        var answers = 0
        map.onAnswered = { answers += 1 }
        map.viewportChanged(Self.paris)
        await settled { answers == 1 }
        #expect(shown.ids == ["other"])
        published.restore(PostID("mine"))
        #expect(shown.ids == ["other", "mine"])
    }

    @Test func offTheMapElsewhereOrAmongSomeoneElsesItIsNotThere() async {
        let map = await self.map()
        published.add(Self.entry("hidden", onMap: false))
        #expect(shown.ids == ["other"], "a post off the map got a pin")

        map.filterChanged(.profile(ProfileID("tom")))
        published.add(Self.entry("mine"))
        #expect(!shown.ids.contains("mine"), "among Tom's posts")
        map.filterChanged(.profile(ProfileID("ava")))
        #expect(shown.ids.contains("mine"))
        map.filterChanged(nil)

        tiles.pins = []
        map.viewportChanged(Self.tokyo)
        await settled { shown.ids.isEmpty }
    }

    /// "View" from another city, the network down: the post is there to open.
    @Test func goingBackToItNeedsNoAnswer() async {
        let map = await self.map(at: Self.tokyo)
        published.add(Self.entry("mine"))
        #expect(!shown.ids.contains("mine"))
        tiles.fails = true
        map.viewportChanged(Self.paris)
        #expect(shown.ids.contains("mine"))
    }

    // MARK: - Its face

    @Test func itGoesBeforeTheMostLikedButNeverInALockedCountry() {
        let mine = MapboxMarkerFeature.sortKey(isLocked: false, likes: 0, published: 1)
        #expect(mine > MapboxMarkerFeature.sortKey(isLocked: false, likes: 999_999))
        #expect(MapboxMarkerFeature.sortKey(isLocked: true, likes: 0, published: 1) < 1_000_000)
    }

    /// Two from the same spot: "View" is on the last one.
    @Test func theLastPublishedGoesBeforeTheOneBefore() async {
        // Kept to the end: a map let go hears of no post.
        let map = await self.map()
        defer { withExtendedLifetime(map) {} }
        published.add(Self.entry("first"))
        published.add(Self.entry("last"))
        #expect(shown.pins[PostID("first")]?.publishedRank == 1 && shown.pins[PostID("last")]?.publishedRank == 2)
        // However many hearts the first has had meanwhile.
        let first = MapboxMarkerFeature.sortKey(isLocked: false, likes: 5_000_000, published: 1)
        #expect(MapboxMarkerFeature.sortKey(isLocked: false, likes: 0, published: 2) > first)
        var scale = MapPlaceScale()
        scale.follow(latitudeSpan: 1)
        let pins = [("a", 1), ("b", 2)].map {
            MapPlaceScaleTests.pin($0.0, .city, area: MapPlaceScaleTests.paris).justPublished($0.1)
        }
        // One face an author in a crowded city: the last one, not both.
        let faces = scale.shown(Self.crowd + pins) { ["a", "b"].contains($0.postID.rawValue) ? "me" : nil }
        #expect(faces.map(\.postID.rawValue).contains("b") && !faces.map(\.postID.rawValue).contains("a"))
        #expect(faces.count == PlacementRingTuning.faces)
    }

    @Test func aCityPostIsAmongItsCitysFaces() {
        var scale = MapPlaceScale()
        scale.follow(latitudeSpan: 1)
        let mine = MapPlaceScaleTests.pin("mine", .city, area: MapPlaceScaleTests.paris).justPublished(1)
        let faces = scale.shown(Self.crowd + [mine]).map(\.postID.rawValue)
        #expect(faces.contains("mine") && faces.count == PlacementRingTuning.faces)
    }

    /// More posts than a city's ring holds, all with more hearts than a new one.
    private static let crowd = (0..<6).map {
        MapPlaceScaleTests.pin("liked\($0)", .city, area: MapPlaceScaleTests.paris, likes: 50)
    }

    private func face(reduceMotion: Bool, landing: MapFaceLanding? = .falls, hasPicture: Bool = true) -> MapFacesModel {
        var model = MapFacesModel(reduceMotion: reduceMotion)
        model.upsert(
            id: "mine", coordinate: PlacementFixtures.paris.coordinate, priority: PlacementPriority(rank: .rest, score: 1),
            isLocked: false, landing: landing
        )
        if hasPicture { model.setPicture(cell: 1, for: "mine", at: 0) }
        model.apply(PlacementEntry(id: "mine", tier: .large, offset: .zero), at: 0)
        return model
    }

    @Test func itsFaceComesDownOnceOnItsSpot() throws {
        var model = face(reduceMotion: false)
        let start = try #require(model.records["mine"]?.current)
        #expect(start.dy == -MapFacesModel.landingHeight && start.opacity == 0)
        model.step(at: 4)
        let rest = try #require(model.records["mine"]?.current)
        #expect(rest.dy == 0 && rest.opacity == 1 && start.scale > rest.scale)
        // Laid again, it stays where it is, to what is left of the spring.
        model.apply(PlacementEntry(id: "mine", tier: .small, offset: .zero), at: 5)
        let again = try #require(model.records["mine"]?.current)
        #expect(abs(again.dy) < 0.001, "\(again.dy)")
    }

    @Test func itLandsWithItsPictureNotAsADot() throws {
        var model = face(reduceMotion: false, hasPicture: false)
        #expect(model.records["mine"]?.current.dy == 0)
        model.setPicture(cell: 1, for: "mine", at: 0.05)
        #expect(model.records["mine"]?.current.dy == -MapFacesModel.landingHeight)
    }

    @Test func withReduceMotionItFadesInWhereItStands() throws {
        // The iPhone's setting, then the app's own switch.
        for model in [face(reduceMotion: true), face(reduceMotion: false, landing: .fades)] {
            var model = model
            let start = try #require(model.records["mine"]?.current)
            model.step(at: 4)
            #expect(start.dy == 0 && start.opacity == 0 && start.scale == model.records["mine"]?.current.scale)
        }
    }

    @Test func anotherFaceComesInAsBefore() throws {
        let start = try #require(face(reduceMotion: false, landing: nil).records["mine"]?.current)
        #expect(start.dy == 0 && start.scale == 0)
    }

    // MARK: - View's camera

    @Test func theCameraFramesThePointAtItsLevelsScale() throws {
        let areas = PostPlaceAreas(cities: [MapPlaceScaleTests.paris], country: { _, _ in nil })
        for level in [PostPlacePrecision.precise, .neighbourhood, .city] {
            let point = try #require(areas.point(latitude: 48.8566, longitude: 2.3522, at: level))
            let region = PostPlaceScene.region(around: point)
            #expect(region.center.latitude == point.latitude && region.center.longitude == point.longitude)
            #expect(level.isShown(latitudeSpan: region.span.latitudeDelta), "\(level) out of its scale")
        }
    }

    /// The point stands in the middle of what the bars leave, at a scale its
    /// post is shown at — a country's too, whose own middle is elsewhere.
    @Test func thePointStandsOnTheReticle() throws {
        let areas = PostPlaceAreas(cities: [MapPlaceScaleTests.paris], country: { _, _ in MapPlaceScaleTests.france })
        let size = CGSize(width: 390, height: 844), insets = UIEdgeInsets(top: 100, left: 16, bottom: 200, right: 16)
        for level in [PostPlacePrecision.precise, .neighbourhood, .city, .country] {
            let point = try #require(areas.point(latitude: 48.8566, longitude: 2.3522, at: level))
            let frame = PostPlaceScene.frame(around: point, size: size, insets: insets)
            let scale = size.width / frame.width
            let at = MapPoint(CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude))
            #expect(abs((at.x - frame.minX) * scale - 195) < 0.5 && abs((at.y - frame.minY) * scale - 372) < 0.5)
            let top = MapPoint(x: frame.midX, y: frame.minY).coordinate.latitude
            let bottom = MapPoint(x: frame.midX, y: frame.maxY).coordinate.latitude
            var shown = MapPlaceScale()
            shown.follow(latitudeSpan: top - bottom)
            #expect(shown.shows(level), "\(level) out of its scale: \(top - bottom)")
        }
    }

    @Test func theCameraNeverGoesOutFromAFaceInView() {
        let frame = MapRect(x: 0, y: 0, width: 100, height: 200)
        func flies(_ width: Double, _ isInView: Bool) -> Bool {
            PostPlaceScene.flies(to: frame, from: MapRect(x: 0, y: 0, width: width, height: 0), isInView: isInView)
        }
        #expect(!flies(10, true) && !flies(100, true), "it moved the camera away")
        #expect(flies(1_000, true), "seen from afar")
        #expect(flies(10, false) && flies(100, false) && flies(1_000, false), "out of view")
    }
}
