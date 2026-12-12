import CoreModels
import CoreNetworking
import Foundation
import Testing
import TestSupport
@testable import Maps

/// The filter/viewport query choreography: which (viewport, filter) pairs the
/// view model asks the repository for, as pills and pans interleave.
@MainActor
struct MapsViewModelTests {
    private static let paris = MapViewport.make(
        centerLat: 48.8566, centerLng: 2.3522, latitudeSpan: 0.09, longitudeSpan: 0.09
    )

    @Test func viewportChangeQueriesUnfiltered() async {
        let provider = FakeGeoProvider()
        let viewModel = MapsViewModel(repository: provider)

        viewModel.viewportChanged(Self.paris)
        await waitUntil { provider.calls.count == 1 }

        #expect(provider.calls == [.init(viewport: Self.paris, filter: nil)])
    }

    @Test func filterChangeRequeriesTheLastViewport() async {
        let provider = FakeGeoProvider()
        let viewModel = MapsViewModel(repository: provider)
        viewModel.viewportChanged(Self.paris)
        await waitUntil { provider.calls.count == 1 }

        viewModel.filterChanged(.profile(ProfileID("prof-1")))
        await waitUntil { provider.calls.count == 2 }

        #expect(provider.calls.last == .init(viewport: Self.paris, filter: .profile(ProfileID("prof-1"))))
    }

    @Test func filterBeforeFirstSettleAppliesToTheFirstQuery() async {
        // Selecting a pill before the map's first settle must not fire a
        // viewport-less query — but the choice sticks to the query that the
        // settle then runs.
        let provider = FakeGeoProvider()
        let viewModel = MapsViewModel(repository: provider)

        viewModel.filterChanged(.profile(ProfileID("prof-2")))
        #expect(provider.calls.isEmpty)

        viewModel.viewportChanged(Self.paris)
        await waitUntil { provider.calls.count == 1 }
        #expect(provider.calls == [.init(viewport: Self.paris, filter: .profile(ProfileID("prof-2")))])
    }

    @Test func reselectingTheActiveFilterIsANoOp() async {
        let provider = FakeGeoProvider()
        let viewModel = MapsViewModel(repository: provider)
        viewModel.viewportChanged(Self.paris)
        viewModel.filterChanged(.profile(ProfileID("prof-3")))
        await waitUntil { provider.calls.count == 2 }

        // Same value again: the guard returns before any task is spawned.
        viewModel.filterChanged(.profile(ProfileID("prof-3")))

        #expect(provider.calls.count == 2)
        #expect(viewModel.activeFilter == .profile(ProfileID("prof-3")))
    }

    /// The map changes at the tap (#2712, the owner 2026-12-04): selecting a
    /// person keeps only the pins on their posts before the query answers;
    /// deselecting puts everyone's back at once.
    @Test func aSelectionShowsItsPostsAtOnceAndADeselectionPutsEveryoneBack() async {
        let provider = FakeGeoProvider()
        provider.stubbedPins = [
            MapPin(postID: PostID("a"), latitude: 48.85, longitude: 2.35, thumbnailURL: nil, kind: .photo),
            MapPin(postID: PostID("b"), latitude: 48.86, longitude: 2.36, thumbnailURL: nil, kind: .photo),
        ]
        let viewModel = MapsViewModel(repository: provider)
        viewModel.viewportChanged(Self.paris)
        await waitUntil { viewModel.pinCount == 2 }

        let ada = MapAuthorPost(latitude: 48.85, longitude: 2.35, publishedAt: Date())
        viewModel.filterChanged(.profile(ProfileID("ada")), showing: [ada])
        #expect(viewModel.pinCount == 1, "the selection waited for the query")

        viewModel.filterChanged(nil)
        #expect(viewModel.pinCount == 2, "the deselection waited for the query")
    }

    /// The row's ONE selection (#2703): a person, then another — each query
    /// carries exactly the person selected, never a merge of the two.
    ///
    /// Each query is sent once the one before it has reached the provider:
    /// two queries sent in one turn run their tasks on the shared executor,
    /// in no set order, and a loaded runner recorded the person's before
    /// the viewport's (`[ada, nil, lena]`, run 48907677791).
    @Test func switchingPeopleSendsOnlyTheNewOne() async throws {
        let provider = FakeGeoProvider()
        let viewModel = MapsViewModel(repository: provider)
        viewModel.viewportChanged(Self.paris)
        try #require(await waitUntil { provider.calls.count == 1 }, "the viewport's query never went")
        viewModel.filterChanged(MapRowSelection.person(ProfileID("ada")).filter)
        try #require(await waitUntil { provider.calls.count == 2 }, "Ada's query never went")
        viewModel.filterChanged(MapRowSelection.person(ProfileID("lena")).filter)
        try #require(await waitUntil { provider.calls.count == 3 }, "Lena's query never went")

        #expect(provider.calls.map(\.filter) == [nil, .profile(ProfileID("ada")), .profile(ProfileID("lena"))])
    }

    /// A place selects without filtering: no place filter on the wire.
    @Test func aPlaceSelectionQueriesEveryone() async {
        let provider = FakeGeoProvider()
        let viewModel = MapsViewModel(repository: provider)
        viewModel.viewportChanged(Self.paris)
        viewModel.filterChanged(.profile(ProfileID("ada")))
        await waitUntil { provider.calls.count == 2 }
        viewModel.filterChanged(MapRowSelection.place("https://example.test/place/city:paris").filter)
        await waitUntil { provider.calls.count == 3 }
        #expect(provider.calls.last == .init(viewport: Self.paris, filter: nil))
    }

    @Test func clearingTheFilterRequeriesAll() async {
        let provider = FakeGeoProvider()
        let viewModel = MapsViewModel(repository: provider)
        viewModel.viewportChanged(Self.paris)
        viewModel.filterChanged(.profile(ProfileID("prof-4")))
        await waitUntil { provider.calls.count == 2 }

        viewModel.filterChanged(nil)
        await waitUntil { provider.calls.count == 3 }

        #expect(provider.calls.last == .init(viewport: Self.paris, filter: nil))
        #expect(viewModel.activeFilter == nil)
    }

    /// The composition root's decoration seam: place tags ride an INJECTED
    /// transform, applied to every tile response — not ambient state read
    /// inside the view model. Identity is the default (every other test
    /// here runs undecorated), and whatever the root injected is what the
    /// diff carries out.
    @Test func injectedDecorationRunsOverEveryTileResponse() async {
        let provider = FakeGeoProvider()
        provider.stubbedPins = [
            MapPin(postID: PostID("post-1"), latitude: 48.85, longitude: 2.35,
                   thumbnailURL: nil, kind: .text)
        ]
        let place = MapPlace(id: "city:test", name: "Test", kind: .city)
        let viewModel = MapsViewModel(
            repository: provider,
            decorate: { pins in pins.map { $0.tagged(with: [place]) } }
        )
        var received: [MapPin] = []
        viewModel.onDiff = { received.append(contentsOf: $0.added) }

        viewModel.viewportChanged(Self.paris)
        await waitUntil { !received.isEmpty }

        #expect(received.count == 1)
        #expect(received[0].place?.id == "city:test",
                "the tile response reaches the diff wearing the injected tags")
    }

    // MARK: - Repeated failures (#798)

    /// Two failed queries in a row are reported once; more failures in the
    /// same run say nothing new.
    @Test func twoFailedQueriesInARowAreReportedOnce() async {
        let provider = FakeGeoProvider()
        provider.failing = true
        let viewModel = MapsViewModel(repository: provider)
        var reports = 0
        viewModel.onRepeatedQueryFailure = { _ in reports += 1 }

        viewModel.viewportChanged(Self.paris)
        await waitUntil { viewModel.consecutiveQueryFailures == 1 }
        #expect(reports == 0, "one failure is noise")

        viewModel.viewportChanged(Self.paris)
        await waitUntil { viewModel.consecutiveQueryFailures == 2 }
        #expect(reports == 1)

        viewModel.viewportChanged(Self.paris)
        await waitUntil { viewModel.consecutiveQueryFailures == 3 }
        #expect(reports == 1, "not repeated within the run")
    }

    /// The toast says why in toast words — short, no period, no "Try again"
    /// (the next pan retries) — and "Couldn't load the map" otherwise (#794).
    @Test(arguments: [
        (NetworkFailure.offline, "You\u{2019}re offline"),
        (NetworkFailure.timeout, "That took too long"),
        (NetworkFailure.server(code: "unavailable"), "Couldn't load the map"),
    ])
    func theRepeatedFailureToastIsWordedByWhyItFailed(failure: NetworkFailure, expected: String) async {
        let provider = FakeGeoProvider()
        provider.failing = true
        provider.failure = failure
        let viewModel = MapsViewModel(repository: provider)
        var said: [String] = []
        viewModel.onRepeatedQueryFailure = { said.append($0) }

        viewModel.viewportChanged(Self.paris)
        await waitUntil { viewModel.consecutiveQueryFailures == 1 }
        viewModel.viewportChanged(Self.paris)
        await waitUntil { viewModel.consecutiveQueryFailures == 2 }

        #expect(said == [expected])
    }

    /// A query that comes back ends the run: the next two failures are
    /// reported again, and a failure either side of a success is not a run.
    @Test func aSuccessfulQueryResetsTheRun() async {
        let provider = FakeGeoProvider()
        provider.failing = true
        let viewModel = MapsViewModel(repository: provider)
        var reports = 0
        viewModel.onRepeatedQueryFailure = { _ in reports += 1 }
        viewModel.viewportChanged(Self.paris)
        await waitUntil { viewModel.consecutiveQueryFailures == 1 }
        viewModel.viewportChanged(Self.paris)
        await waitUntil { viewModel.consecutiveQueryFailures == 2 }
        #expect(reports == 1)

        provider.failing = false
        viewModel.viewportChanged(Self.paris)
        await waitUntil { viewModel.consecutiveQueryFailures == 0 }

        provider.failing = true
        viewModel.viewportChanged(Self.paris)
        await waitUntil { viewModel.consecutiveQueryFailures == 1 }
        #expect(reports == 1, "a single failure after a success is not a run")

        viewModel.viewportChanged(Self.paris)
        await waitUntil { viewModel.consecutiveQueryFailures == 2 }
        #expect(reports == 2, "a new run is reported afresh")
    }

    /// Waits for `condition` on a budget of looks (`settle`), never a clock
    /// and never a bare count of yields: the query's task runs on the shared
    /// executor, which a loaded runner holds off while the main actor spins.
    @discardableResult
    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        await settle(until: condition)
    }
}

private final class FakeGeoProvider: GeoDiscoveryProviding, @unchecked Sendable {
    struct Call: Equatable {
        let viewport: MapViewport
        let filter: MapFilter?
    }

    private let lock = NSLock()
    private var _calls: [Call] = []
    var calls: [Call] { lock.withLock { _calls } }
    /// What every query answers with — empty by default, which is what the
    /// choreography tests want; the decoration test seeds real pins.
    var stubbedPins: [MapPin] = []
    private var _failing = false
    /// Every query throws while set (#798).
    var failing: Bool {
        get { lock.withLock { _failing } }
        set { lock.withLock { _failing = newValue } }
    }

    struct Offline: Error {}
    private var _failure: NetworkFailure?
    /// Why a failing query fails (#794); nil throws `Offline`, a plain error.
    var failure: NetworkFailure? {
        get { lock.withLock { _failure } }
        set { lock.withLock { _failure = newValue } }
    }

    func queryTile(_ viewport: MapViewport, filter: MapFilter?) async throws -> TileResult {
        let (fails, failure) = lock.withLock {
            _calls.append(Call(viewport: viewport, filter: filter))
            return (_failing, _failure)
        }
        if fails, let failure { throw GeoDiscoveryError.transport(message: "x", failure: failure) }
        if fails { throw Offline() }
        return TileResult(pins: lock.withLock { stubbedPins }, tileCount: 1)
    }
}
