import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import Foundation
import Testing
import TestSupport
@testable import Maps

/// In a country view each country has its own floor (#3238): what one shows
/// never depends on which others the map frames.
struct MapCountryWindowTests {
    private static func pins(_ name: String, _ count: Int) -> [MapPin] {
        (0..<count).map {
            MapPin(postID: PostID("\(name)\($0)"), latitude: 0, longitude: 0, thumbnailURL: nil, kind: .text)
        }
    }

    private static func country(_ pin: MapPin) -> String { String(pin.postID.rawValue.prefix(2)) }

    private static func area(_ code: String, _ kind: PostPlaceArea.Kind = .country) -> PostPlaceArea {
        PostPlaceArea(id: "\(kind):\(code)", kind: kind, name: code, countryCode: code, latitude: 0, longitude: 0)
    }

    /// Half the world round Asia, then all of it: the same posts stand in
    /// Asia. Over the mock's seeded world, busy in France, quiet elsewhere.
    @Test func aBusyCountryComingIntoTheViewTakesNoPostFromTheOthers() async throws {
        let bff = MockBFF()
        MockGeoDiscoveryService(dataset: MockSocialDataset(seedsWorld: true), spreadsHierarchy: true).register(on: bff)
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let repository = GeoDiscoveryRepository(geoClient: GeoDiscovery_V1_GeoDiscoveryServiceClient(client: client))
        let window = MapRecentWindow(openedAt: Date())
        // The areas two neighbouring views of a globe asked for, measured.
        let asia = MapViewport(swLat: -61, swLng: 60, neLat: 85, neLng: 166, zoomLevel: 1)
        let world = MapViewport(swLat: -61, swLng: -180, neLat: 85, neLng: 180, zoomLevel: 1)

        let near = try await repository.queryTile(asia, filter: nil, window: window)
        let wide = try await repository.queryTile(world, filter: nil, window: window)

        let there = Set(near.pins.map(\.postID))
        #expect(there.count > MapRecentWindow.floor)
        #expect(Set(wide.pins.filter { asia.contains($0) }.map(\.postID)) == there)
        #expect(wide.isByCountry && wide.period == MapRecentWindow.furthest)
        #expect(Set(wide.pins.map(\.postID)).count == wide.pins.count, "no post twice")
    }

    /// A country with enough recent posts shows those alone; the others show
    /// their older ones too.
    @Test func onlyAQuietCountryReachesBack() {
        let busy = Self.pins("fr", MapRecentWindow.floor)
        let result = MapRecentWindow.byCountry(
            recent: TileResult(pins: busy + Self.pins("la", 1), tileCount: 1),
            older: TileResult(pins: Self.pins("fr", 30) + Self.pins("la", 4) + Self.pins("np", 2), tileCount: 1),
            country: Self.country
        )
        let shown = Dictionary(grouping: result.pins, by: Self.country).mapValues(\.count)
        #expect(shown == ["fr": MapRecentWindow.floor, "la": 4, "np": 2])
        #expect(result.period == MapRecentWindow.furthest)

        let alone = MapRecentWindow.byCountry(
            recent: TileResult(pins: busy, tileCount: 1), older: TileResult(pins: Self.pins("fr", 30), tileCount: 1),
            country: Self.country
        )
        #expect(alone.pins == busy && alone.period == MapRecentWindow.length)
    }

    /// A country's number counts the posts it shows, by the same rule.
    @Test func aCountrysCountReachesAsFarBackAsItsPosts() {
        let said = MapRecentWindow.byCountry(
            recent: [
                PostPlaceCount(area: Self.area("fr"), posts: 57), PostPlaceCount(area: Self.area("la"), posts: 1),
                PostPlaceCount(area: Self.area("paris", .city), posts: 3),
            ],
            older: [
                PostPlaceCount(area: Self.area("fr"), posts: 200), PostPlaceCount(area: Self.area("la"), posts: 4),
                PostPlaceCount(area: Self.area("paris", .city), posts: 90),
            ]
        )
        let counts = Dictionary(uniqueKeysWithValues: said.counts.map { ($0.area.name ?? "", $0.posts) })
        #expect(counts == ["fr": 57, "la": 4, "paris": 3])
        #expect(said.quiet == [Self.area("la").id])
    }

    /// A globe that turns sends no post away: they stay on the map while
    /// countries are framed, and leave with that view, a filter or a visit.
    @MainActor
    @Test func aGlobeThatTurnsKeepsItsPosts() async {
        let east = MapViewport(swLat: -60, swLng: 0, neLat: 80, neLng: 170, zoomLevel: 1)
        let west = MapViewport(swLat: -60, swLng: -170, neLat: 80, neLng: -10, zoomLevel: 1)
        let close = MapViewport(swLat: -5, swLng: 90, neLat: 5, neLng: 100, zoomLevel: 5)
        let viewModel = MapsViewModel(repository: World())
        var onTheMap: Set<String> = []
        viewModel.onDiff = { diff in
            onTheMap.subtract(diff.removed.map(\.postID.rawValue))
            onTheMap.formUnion(diff.added.map(\.postID.rawValue))
        }
        func shown() -> Set<String> { onTheMap }

        viewModel.viewportChanged(east)
        #expect(await settle { shown() == ["asia"] })
        viewModel.viewportChanged(west)
        #expect(await settle { shown() == ["asia", "america"] })
        viewModel.viewportChanged(east)
        await Task.yield()
        #expect(shown() == ["asia", "america"], "there at once, and not sent away")
        viewModel.viewportChanged(close)
        #expect(await settle { shown() == ["asia"] }, "framed closer, the view's own posts alone")

        viewModel.viewportChanged(west)
        #expect(await settle { shown() == ["america"] }, "from a closer view, nothing is kept")
        viewModel.viewportChanged(east)
        #expect(await settle { shown() == ["asia", "america"] })
        viewModel.openWindow(at: viewModel.window.openedAt.addingTimeInterval(3600))
        #expect(await settle { shown() == ["asia"] }, "another visit")
    }

    /// One post in Asia, one in America, answered as the server does.
    private struct World: GeoDiscoveryProviding {
        func queryTile(_ viewport: MapViewport, filter: MapFilter?) async throws -> TileResult {
            let all = [("asia", 95.0), ("america", -90)].map {
                MapPin(postID: PostID($0.0), latitude: 0, longitude: $0.1, thumbnailURL: nil, kind: .text)
            }
            var result = TileResult(pins: all.filter { viewport.contains($0) }, tileCount: 1)
            result.period = MapRecentWindow.length
            result.isByCountry = MapRecentWindow.isByCountry(viewport)
            return result
        }
    }

    /// Only a view framed as countries: closer, the view's own floor holds.
    @Test(arguments: [(14.0, false), (22, false), (25, true), (147, true)])
    func aCityViewKeepsItsOwnFloor(span: Double, isByCountry: Bool) {
        let view = MapViewport.make(centerLat: 0, centerLng: 0, latitudeSpan: span, longitudeSpan: span)
        #expect(MapRecentWindow.isByCountry(view) == isByCountry)
    }
}
