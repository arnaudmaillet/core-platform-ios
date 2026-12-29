import CoreContracts
import CoreLocation
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import CoreStorage
import Foundation
import Testing
import TestSupport
@testable import Maps

/// The posts past the screen's edges, for a glide's end (#3213): asked beside
/// the map's own questions, never in their place.
@MainActor
struct MapAheadPostsTests {
    /// A screen of 0.1° at 2.3° E, and the one `east` screens further.
    private nonisolated static func screen(east: Double = 0) -> MapViewport {
        MapViewport.make(centerLat: 48.85, centerLng: 2.3 + 0.1 * east, latitudeSpan: 0.2, longitudeSpan: 0.1)
    }

    /// Where a glide stopping there looks: a tenth of the screen round its
    /// centre.
    private nonisolated static func circle(east: Double) -> MapViewport {
        let lng = 2.3 + 0.1 * east
        return MapViewport(
            swLat: 48.84, swLng: lng - 0.01, neLat: 48.86, neLng: lng + 0.01, zoomLevel: screen().zoomLevel
        )
    }

    /// `count` posts from `first` in a screen's middle.
    private nonisolated static func pins(_ first: String, _ count: Int, east: Double = 0) -> [MapPin] {
        (0..<count).map { index in
            MapPin(
                postID: PostID("\(first)\(index)"), latitude: 48.85, longitude: 2.3 + 0.1 * east + Double(index) * 1e-4,
                thumbnailURL: nil, kind: .photo
            )
        }
    }

    private func ids(_ pins: [MapPin]) -> Set<String> { Set(pins.map(\.postID.rawValue)) }

    private func map(_ geo: Geo) -> MapsViewModel { MapsViewModel(repository: geo) }

    // MARK: - The ring

    /// At rest, half a screen more each way is asked for once: its posts are
    /// beside the map's own, none twice, none the screen's answer left out.
    @Test func aRingIsAskedForRoundTheScreenAtRest() async throws {
        let geo = Geo { area in
            area == Self.screen()
                ? Self.pins("a", 12)
                : Self.pins("a", 12) + Self.pins("gone", 1) + Self.pins("b", 3, east: 0.8)
        }
        let map = map(geo)
        map.viewportChanged(Self.screen(), atRest: true)
        #expect(await settle { geo.asked.count == 2 && !map.aheadPins.isEmpty })
        let ring = try #require(geo.asked.last)
        #expect(abs(ring.area.swLng - 2.2) < 1e-9 && abs(ring.area.neLng - 2.4) < 1e-9)
        #expect(abs(ring.area.swLat - 48.65) < 1e-9 && abs(ring.area.neLat - 49.05) < 1e-9)
        #expect(ring.area.zoomLevel == Self.screen().zoomLevel, "the server's zoom is the screen's")
        #expect(ring.window?.widens == false, "one question, whatever it holds")
        #expect(ids(map.aheadPins) == ["b0", "b1", "b2"])

        // Known: a glide that stops within the ring asks for nothing.
        #expect(await map.arrives(at: Self.screen(east: 0.45), near: Self.circle(east: 0.45)))
        // The next rest, still well within it, does not ask again.
        map.viewportChanged(Self.screen(east: 0.2), atRest: true)
        #expect(await settle { geo.asked.count == 3 })
        for _ in 0..<20 { await Task.yield() }
        #expect(geo.asked.count == 3, "the ring was asked again")
        map.viewportChanged(Self.screen(east: 0.4), atRest: true)
        #expect(await settle { geo.asked.count == 5 })
    }

    /// While the map moves, no ring.
    @Test func noRingIsAskedForUnderTheFinger() async {
        let geo = Geo { _ in Self.pins("a", 12) }
        let map = map(geo)
        map.viewportChanged(Self.screen(), atRest: false)
        #expect(await settle { map.pinCount == 12 })
        for _ in 0..<20 { await Task.yield() }
        #expect(geo.asked.count == 1)
    }

    /// The ring holds the window's posts only: where a view would hold fewer
    /// than the floor, older ones show, so its own answer is asked for.
    @Test func aQuietPlaceIsAskedForEvenWithinTheRing() async throws {
        let geo = Geo { area in
            if area == Self.screen(east: 0.9) { return Self.pins("old", 4, east: 0.9) }
            return Self.pins("a", 2) + (area == Self.screen() ? [] : Self.pins("b", 1, east: 0.8))
        }
        let map = map(geo)
        map.viewportChanged(Self.screen(), atRest: true)
        #expect(await settle { ids(map.aheadPins) == ["b0"] })
        #expect(!map.ahead.knows(Self.circle(east: 0.6), at: Self.screen(east: 0.9)))
        #expect(await map.arrives(at: Self.screen(east: 0.9), near: Self.circle(east: 0.9)))
        #expect(geo.asked.last?.area == Self.screen(east: 0.9))
        #expect(ids(map.aheadPins).isSuperset(of: ["old0", "old3"]))
    }

    /// An answer never says it was cut: a ring as full as one gets, or that
    /// lacks a post the screen shows, may lack the one at the stop too. The
    /// stop is asked for, as it is when the screen's own answer is that full.
    @Test(arguments: ["full", "lacks a post", "the screen's"])
    func aCutAnswerIsNotKnown(_ cut: String) async throws {
        let stop = Self.screen(east: 0.45), near = Self.circle(east: cut == "the screen's" ? 0.2 : 0.45)
        let geo = Geo { area in
            // The screen's own.
            if area == Self.screen() { return Self.pins("a", cut == "the screen's" ? 400 : 12) }
            if area == stop { return Self.pins("a", 12) + Self.pins("b", 1, east: 0.45) }
            // The ring's, `b` cut from it.
            let more = cut == "full" ? Self.pins("c", 388, east: 0.8) : []
            return Self.pins("a", cut == "lacks a post" ? 11 : 12) + more
        }
        let map = map(geo)
        map.viewportChanged(Self.screen(), atRest: true)
        #expect(await settle { geo.asked.count == 2 })
        for _ in 0..<20 { await Task.yield() }
        #expect(!map.ahead.knows(near, at: stop), "taken for all there is")
        #expect(await map.arrives(at: stop, near: near))
        #expect(geo.asked.last?.area == stop && map.aheadPins.contains { $0.postID == PostID("b0") })
    }

    /// The densest place the mock has, at the widest view with a ring: the
    /// ring holds every post the stop's own answer does.
    @Test func inTheDensestMockCityTheRingIsWhole() async throws {
        let bff = MockBFF()
        MockGeoDiscoveryService(dataset: MockSocialDataset(seedsWorld: true), spreadsHierarchy: true).register(on: bff)
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let repository = GeoDiscoveryRepository(geoClient: GeoDiscovery_V1_GeoDiscoveryServiceClient(client: client))
        var window = MapRecentWindow(openedAt: Date())
        window.widens = false
        for centre in [(48.8566, 2.3522), (35.6762, 139.6503)] {
            func view(east: Double) -> MapViewport {
                MapViewport.make(
                    centerLat: centre.0, centerLng: centre.1 + 0.12 * east, latitudeSpan: 0.24, longitudeSpan: 0.12
                )
            }
            let ring = try await repository.queryTile(
                view(east: 0).grown(by: MapAheadPosts.ring), filter: nil, window: window
            ).pins
            let stop = try await repository.queryTile(view(east: 0.5), filter: nil, window: window).pins
            #expect(ring.count < MapAheadPosts.fullAnswer, "\(ring.count) posts round \(centre)")
            #expect(Set(ring.map(\.postID)).isSuperset(of: stop.map(\.postID)))
        }
    }

    // MARK: - A glide's stop

    /// Where a glide will stop is asked for as the finger lifts: the map's
    /// own questions on the way neither cancel it nor take its posts away,
    /// till the rest is answered.
    @Test func theStopIsAskedForAndItsPostsStayTillTheRest() async throws {
        let stop = Self.screen(east: 3)
        let geo = Geo(holds: { $0 == stop }, pins: { area in
            area == stop ? Self.pins("b", 11, east: 3) : area == Self.screen() ? Self.pins("a", 12) : []
        })
        let map = map(geo)
        map.viewportChanged(Self.screen(), atRest: false)
        #expect(await settle { map.pinCount == 12 })

        let said = Said()
        Task { said.known = await map.arrives(at: stop, near: Self.circle(east: 3)) }
        #expect(await settle { geo.asked.last?.area == stop })
        #expect(map.pinCount == 12, "what is on the screen stays on it")
        // The map's own question meanwhile, answered first.
        map.viewportChanged(Self.screen(east: 0.5), atRest: false)
        #expect(await settle { map.pinCount == 0 })
        #expect(said.known == nil, "still waiting")
        geo.release()
        #expect(await settle { said.known == true })
        #expect(map.aheadPins.count == 11)
        map.viewportChanged(Self.screen(east: 2.6), atRest: false)
        #expect(await settle { geo.asked.last?.area == Self.screen(east: 2.6) })
        for _ in 0..<20 { await Task.yield() }
        #expect(map.aheadPins.count == 11, "a post left mid-glide")
        // The rest's answer says what is there.
        map.viewportChanged(Self.screen(east: 2.9), atRest: true)
        #expect(await settle { map.aheadPins.isEmpty })
    }

    /// A quiet view's glide asks for every period at once.
    @Test func fromAQuietViewEveryPeriodIsAskedAtOnce() async {
        let geo = Geo(period: MapRecentWindow.widenings[1]) { _ in Self.pins("a", 2) }
        let map = map(geo)
        map.viewportChanged(Self.screen(), atRest: false)
        #expect(await settle { map.pinCount == 2 })
        #expect(await map.arrives(at: Self.screen(east: 3), near: Self.circle(east: 3)))
        #expect(geo.asked.map { $0.window?.asksTogether } == [false, true])
    }

    /// A person selected, a new visit: what was asked ahead was for another
    /// map.
    @Test func anotherFilterForgetsThePostsAhead() async {
        let geo = Geo { area in area == Self.screen() ? Self.pins("a", 12) : Self.pins("b", 3, east: 0.8) }
        let map = map(geo)
        map.viewportChanged(Self.screen(), atRest: true)
        #expect(await settle { map.aheadPins.count == 3 })
        map.openWindow(at: Date(timeIntervalSince1970: 2_000_000_000))
        #expect(map.aheadPins.isEmpty)
    }

    /// A map at rest with its twelve posts and three ahead, and what it tells
    /// its screen from then on.
    private func atRest(_ geo: Geo, _ published: JustPublishedPosts? = nil) async -> (MapsViewModel, Told) {
        let map = MapsViewModel(repository: geo, localCache: nil, justPublished: published), told = Told()
        map.viewportChanged(Self.screen(), atRest: true)
        #expect(await settle { map.aheadPins.count == 3 })
        map.onDiff = { _ in told.diffs += 1 }
        map.ahead.onChange = { told.ahead += 1 }
        return (map, told)
    }

    private nonisolated static func ringed(_ area: MapViewport) -> [MapPin] {
        area == screen() ? pins("a", 12) : pins("a", 12) + pins("b", 3, east: 0.8)
    }

    /// ⚠️ Every post on the screen is already the person's: the map's own pins
    /// do not move, and the others' ahead stayed drawn past the edges, under a
    /// filter that leaves them out.
    @Test func aFilterThatChangesNoPinTellsThePostsAheadLeft() async {
        let (map, told) = await atRest(Geo { Self.ringed($0) })
        let theirs = Self.pins("a", 12).map {
            MapAuthorPost(latitude: $0.latitude, longitude: $0.longitude, publishedAt: Date(), postID: $0.postID)
        }
        map.filterChanged(.profile(ProfileID("ava")), showing: theirs)
        #expect(map.aheadPins.isEmpty && told.diffs == 0)
        #expect(told.ahead == 1, "nobody draws the map again")
    }

    /// The map's own diff has it drawn again: once is enough.
    @Test func aFilterThatChangesThePinsTellsOnce() async throws {
        let (map, told) = await atRest(Geo { Self.ringed($0) })
        let one = try #require(Self.pins("a", 12).first)
        let theirs = [MapAuthorPost(latitude: one.latitude, longitude: one.longitude, publishedAt: Date())]
        map.filterChanged(.profile(ProfileID("ava")), showing: theirs)
        #expect(map.aheadPins.isEmpty && told.diffs == 1 && told.ahead == 0)
    }

    @Test func anotherVisitTellsThePostsAheadLeft() async {
        let (map, told) = await atRest(Geo { Self.ringed($0) })
        map.openWindow(at: Date(timeIntervalSince1970: 2_000_000_000))
        #expect(told.ahead == 1 && told.diffs == 0)
    }

    /// Deleted, then put back, while only the ring holds it.
    @Test func aPostDeletedAheadLeavesTheMapAtOnce() async {
        let published = JustPublishedPosts(viewerEvents: ViewerEvents())
        published.add(MapJustPublishedTests.entry("b1", onMap: false))
        let (map, told) = await atRest(Geo { Self.ringed($0) }, published)
        published.withhold(PostID("b1"))
        #expect(ids(map.aheadPins) == ["b0", "b2"] && told.diffs == 0)
        #expect(told.ahead == 1, "its marker stays")
        published.restore(PostID("b1"))
        #expect(ids(map.aheadPins) == ["b0", "b1", "b2"])
        #expect(told.ahead == 2, "it does not come back")
    }
}

/// What the map told its screen: its own diffs, the posts ahead.
@MainActor
private final class Told {
    var diffs = 0
    var ahead = 0
}

/// What a glide was told, once it was.
@MainActor
private final class Said {
    var known: Bool?
}

/// A server that writes down what it is asked.
private final class Geo: GeoDiscoveryProviding, @unchecked Sendable {
    struct Question: Equatable {
        let area: MapViewport
        let window: MapRecentWindow?
    }

    private let lock = NSLock()
    private var questions: [Question] = []
    private var held: [CheckedContinuation<Void, Never>] = []
    private let holds: @Sendable (MapViewport) -> Bool
    private let period: TimeInterval
    private let pins: @Sendable (MapViewport) -> [MapPin]
    var asked: [Question] { lock.withLock { questions } }

    init(
        holds: @escaping @Sendable (MapViewport) -> Bool = { _ in false },
        period: TimeInterval = MapRecentWindow.length, pins: @escaping @Sendable (MapViewport) -> [MapPin]
    ) {
        self.holds = holds
        self.period = period
        self.pins = pins
    }

    func queryTile(_ viewport: MapViewport, filter: MapFilter?) async throws -> TileResult {
        try await queryTile(viewport, filter: filter, window: nil)
    }

    func queryTile(_ viewport: MapViewport, filter: MapFilter?, window: MapRecentWindow?) async throws -> TileResult {
        if holds(viewport) {
            await withCheckedContinuation { continuation in
                lock.withLock {
                    held.append(continuation)
                    questions.append(Question(area: viewport, window: window))
                }
            }
        } else {
            lock.withLock { questions.append(Question(area: viewport, window: window)) }
        }
        var result = TileResult(pins: pins(viewport), tileCount: 1)
        result.period = period
        return result
    }

    /// The held answers go.
    func release() {
        let waiting = lock.withLock {
            defer { held.removeAll() }
            return held
        }
        waiting.forEach { $0.resume() }
    }
}
