import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import Foundation
import Testing
import TestSupport
@testable import Maps

/// The map shows recent posts only (#2980, the owner 2026-12-16: 48 h): the
/// window's edge set at the visit's opening, widened step by step in a quiet
/// view until it holds `floor` posts, never in a busy one; the mock filters
/// as the server will (backend#1010).
@MainActor
struct MapRecentWindowTests {
    private nonisolated static let hour: TimeInterval = 3600
    private nonisolated static let opened = Date(timeIntervalSince1970: 2_000_000_000)

    private nonisolated static func pins(_ count: Int) -> [MapPin] {
        (0..<count).map { index in
            MapPin(
                postID: PostID("p\(index)"), latitude: 48.85, longitude: 2.35 + Double(index) * 0.001,
                thumbnailURL: nil, kind: .text
            )
        }
    }

    // MARK: - The window

    /// One constant, 48 h, measured from the visit's opening — never from
    /// the moment a view is asked: a post that crosses the edge while the
    /// viewer looks stays till the next opening.
    @Test func theWindowIsFortyEightHoursBeforeTheVisitsOpening() {
        #expect(MapRecentWindow.length == 48 * Self.hour)
        let window = MapRecentWindow(openedAt: Self.opened)
        #expect(window.since(step: 0) == Self.opened.addingTimeInterval(-48 * Self.hour))
        #expect(MapRecentWindow.wireValue(window.since(step: 0)) == "1999827200000")
    }

    /// A busy view never widens: one question, the window's period.
    @Test func aBusyViewNeverWidens() async throws {
        let asked = Asked()
        let result = try await MapRecentWindow(openedAt: Self.opened).answer { since in
            asked.append(since)
            return TileResult(pins: Self.pins(MapRecentWindow.floor), tileCount: 1)
        }
        #expect(asked.dates == [Self.opened.addingTimeInterval(-48 * Self.hour)])
        #expect(result.period == MapRecentWindow.length && result.pins.count == MapRecentWindow.floor)
    }

    /// A quiet view widens step by step, and stops at the first period that
    /// holds the floor: 3 posts in 48 h, 12 in 3 days.
    @Test func aQuietViewWidensUntilTheFloorIsReached() async throws {
        let asked = Asked()
        let result = try await MapRecentWindow(openedAt: Self.opened).answer { since in
            asked.append(since)
            let age = Self.opened.timeIntervalSince(since)
            return TileResult(pins: Self.pins(age > 48 * Self.hour ? 12 : 3), tileCount: 1)
        }
        #expect(asked.dates.map { Self.opened.timeIntervalSince($0) } == [48 * Self.hour, 72 * Self.hour])
        #expect(result.period == 72 * Self.hour && result.pins.count == 12)
    }

    /// A view with too few posts even a week back stops at the last step,
    /// with what it has: never an endless reach.
    @Test func aViewQuietEvenAWeekBackStopsAtTheLastStep() async throws {
        let asked = Asked()
        let result = try await MapRecentWindow(openedAt: Self.opened).answer { since in
            asked.append(since)
            return TileResult(pins: Self.pins(2), tileCount: 1)
        }
        #expect(asked.dates.map { Self.opened.timeIntervalSince($0) / Self.hour } == [48, 72, 168])
        #expect(result.period == 168 * Self.hour && result.pins.count == 2)
    }

    /// A glide's questions (#3213): the window alone, once; or every period
    /// at once, the answer the one asking in turn would have given.
    @Test(arguments: [(first: 12, period: 48.0), (first: 3, period: 72), (first: 0, period: 168)])
    func aGlidesQuestionsAreOneOrAllAtOnce(quiet: (first: Int, period: Double)) async throws {
        var once = MapRecentWindow(openedAt: Self.opened)
        once.widens = false
        let asked = Asked()
        let alone = try await once.answer { since in
            asked.append(since)
            return TileResult(pins: Self.pins(quiet.first), tileCount: 1)
        }
        #expect(asked.dates.count == 1 && alone.pins.count == quiet.first && alone.period == MapRecentWindow.length)

        var together = MapRecentWindow(openedAt: Self.opened)
        let answers: @Sendable (Date) -> TileResult = { since in
            let age = Self.opened.timeIntervalSince(since) / Self.hour
            return TileResult(pins: Self.pins(age >= quiet.period ? 11 : quiet.first), tileCount: 1)
        }
        let inTurn = try await together.answer { answers($0) }
        together.asksTogether = true
        let all = Asked()
        let result = try await together.answer { since in
            all.append(since)
            return answers(since)
        }
        #expect(Set(all.dates).count == 3)
        #expect(result == inTurn && result.period == quiet.period * Self.hour, "\(result.period ?? 0)")
    }

    // MARK: - The view model

    /// The view model asks with the visit's window; the same visit keeps it
    /// (nothing changes because time passed), a new visit opens a new one
    /// and asks again where the map is.
    @Test func theMapAsksWithTheVisitsWindowTillTheNextOpening() async {
        let provider = WindowedProvider()
        let viewModel = MapsViewModel(repository: provider)
        viewModel.openWindow(at: Self.opened)
        let paris = MapViewport.make(centerLat: 48.8566, centerLng: 2.3522, latitudeSpan: 0.09, longitudeSpan: 0.09)
        viewModel.viewportChanged(paris)
        #expect(await settle(until: { provider.windows.count == 1 }))
        viewModel.openWindow(at: Self.opened)
        viewModel.viewportChanged(paris)
        #expect(await settle(until: { provider.windows.count == 2 }))
        #expect(provider.windows.allSatisfy { $0?.openedAt == Self.opened }, "the same visit: the same edge")
        let later = Self.opened.addingTimeInterval(7 * Self.hour)
        viewModel.openWindow(at: later)
        #expect(await settle(until: { provider.windows.count == 3 }), "a new visit asks again at once")
        #expect(provider.windows.last??.openedAt == later)
    }

    // MARK: - End to end, over the mock

    /// Over production wire bytes, against the mock (#2980: it filters as
    /// the server will): around Paris, a busy view, every pin is a post of
    /// the last 48 h before the opening, and fewer than every post.
    @Test func theMockAnswersOnlyThePostsOfTheWindow() async throws {
        let dataset = MockSocialDataset()
        let bff = MockBFF()
        MockGeoDiscoveryService(dataset: dataset).register(on: bff)
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let repository = GeoDiscoveryRepository(geoClient: GeoDiscovery_V1_GeoDiscoveryServiceClient(client: client))
        let paris = MapViewport.make(centerLat: 48.8566, centerLng: 2.3522, latitudeSpan: 0.5, longitudeSpan: 0.5)
        // The mock dates its posts back from its launch: a moment ago.
        let launch = Date()

        let everyone = try await repository.queryTile(paris, filter: nil)
        let recent = try await repository.queryTile(paris, filter: nil, window: MapRecentWindow(openedAt: launch))

        #expect(recent.period == MapRecentWindow.length, "Paris is busy: no widening")
        #expect(recent.pins.count >= MapRecentWindow.floor && recent.pins.count < everyone.pins.count)
        let edge = Int64(launch.addingTimeInterval(-MapRecentWindow.length).timeIntervalSince1970 * 1000)
        #expect(recent.pins.allSatisfy { pin in
            (dataset.post(for: pin.postID.rawValue)?.publishedAtMS ?? 0) >= edge
        })
    }
}

/// The dates a window asked for, in order.
private final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [Date] = []
    var dates: [Date] { lock.withLock { asked } }

    func append(_ date: Date) { lock.withLock { asked.append(date) } }
}

/// A source that records the window each query asked with.
private final class WindowedProvider: GeoDiscoveryProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [MapRecentWindow?] = []
    var windows: [MapRecentWindow?] { lock.withLock { asked } }

    func queryTile(_ viewport: MapViewport, filter: MapFilter?) async throws -> TileResult {
        try await queryTile(viewport, filter: filter, window: nil)
    }

    func queryTile(_ viewport: MapViewport, filter: MapFilter?, window: MapRecentWindow?) async throws -> TileResult {
        lock.withLock { asked.append(window) }
        return TileResult(pins: [], tileCount: 1)
    }
}
