import CoreModels
import CoreNetworking
import Foundation
import Testing
@testable import Maps

/// The faces keep up with the zoom (#2758): asked while the fingers move,
/// throttled; the stale answer never wins; a level already seen shows at
/// once; the pins land first and the counts only refine them.
@MainActor
struct MapZoomFollowTests {
    private static let paris = MapViewport.make(centerLat: 48.8566, centerLng: 2.3522,
                                                latitudeSpan: 0.09, longitudeSpan: 0.09)
    private static let france = MapViewport(swLat: 41, swLng: -5, neLat: 51, neLng: 9, zoomLevel: 5)

    private static func pin(_ id: String, likes: Int64 = 0) -> MapPin {
        MapPin(postID: PostID(id), latitude: 48.85, longitude: 2.35, thumbnailURL: nil, kind: .photo, likeCount: likes)
    }

    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<200 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    // MARK: - While moving

    /// A new server zoom band asks; the same band in the same area does not;
    /// nothing goes faster than the interval.
    @Test func whileMovingTheQueryRateIsThrottled() {
        var plan = MapMovingQueryPlan(interval: 0.3)
        let first = plan.shouldAskWhileMoving(Self.paris, now: 0)
        let tooSoon = plan.shouldAskWhileMoving(Self.france, now: 0.1)
        let newBand = plan.shouldAskWhileMoving(Self.france, now: 0.31)
        let sameAnswer = plan.shouldAskWhileMoving(Self.france, now: 0.7)
        // The screen leaving the last area asked for asks again.
        let east = MapViewport(swLat: 41, swLng: 3, neLat: 51, neLng: 17, zoomLevel: 5)
        let leftTheArea = plan.shouldAskWhileMoving(east, now: 1.1)
        #expect(first)
        #expect(!tooSoon, "asked within the interval")
        #expect(newBand, "a new zoom band did not ask")
        #expect(!sameAnswer, "the same answer was asked again")
        #expect(leftTheArea)
        // A continuous pinch over 3 s at a new band each frame: at most one
        // ask per interval.
        var pinch = MapMovingQueryPlan(interval: 0.3)
        var asks = 0
        for frame in 0..<180 {
            let band = Int32(3 + frame / 10)
            let viewport = MapViewport(swLat: 40, swLng: 0, neLat: 50, neLng: 10, zoomLevel: band)
            if pinch.shouldAskWhileMoving(viewport, now: Double(frame) / 60) { asks += 1 }
        }
        #expect(asks <= 11, "\(asks) asks in 3 s")
    }

    /// At rest, an ask under the fingers that already answers the camera
    /// lets the rest's query go at once.
    @Test func theRestGoesAtOnceWhenTheLastAskAnswersIt() {
        var plan = MapMovingQueryPlan()
        #expect(!plan.answersAtRest(Self.paris))
        plan.noteAsked(Self.france, at: 0)
        #expect(!plan.answersAtRest(Self.paris), "another zoom band answers nothing")
        let inside = MapViewport(swLat: 45, swLng: 0, neLat: 48, neLng: 4, zoomLevel: 5)
        #expect(plan.answersAtRest(inside))
    }

    // MARK: - Stale answers

    /// An older query answering after a newer one is dropped.
    @Test func aStaleAnswerNeverWins() async {
        let provider = ScriptedGeo()
        provider.script(Self.paris, pins: [Self.pin("old")], delay: .milliseconds(150))
        provider.script(Self.france, pins: [Self.pin("new")], delay: .milliseconds(10))
        let viewModel = MapsViewModel(repository: provider)
        var shown: Set<String> = []
        viewModel.onDiff = { diff in
            for pin in diff.added { shown.insert(pin.postID.rawValue) }
            for pin in diff.removed { shown.remove(pin.postID.rawValue) }
        }
        viewModel.viewportChanged(Self.paris)
        viewModel.viewportChanged(Self.france)
        #expect(await waitUntil { shown == ["new"] })
        try? await Task.sleep(for: .milliseconds(250))
        #expect(shown == ["new"], "the older answer landed over the newer one: \(shown)")
    }

    // MARK: - Revisits

    /// A zoom band and area already answered show at once, before the
    /// query's own answer.
    @Test func aLevelAlreadySeenShowsAtOnce() async {
        let provider = ScriptedGeo()
        provider.script(Self.france, pins: [Self.pin("seen")], delay: .zero)
        provider.script(Self.paris, pins: [Self.pin("city")], delay: .zero)
        let viewModel = MapsViewModel(repository: provider)
        var lastAdded: [String] = []
        viewModel.onDiff = { diff in lastAdded = diff.added.map(\.postID.rawValue) }
        viewModel.viewportChanged(Self.france)
        #expect(await waitUntil { lastAdded == ["seen"] })
        viewModel.viewportChanged(Self.paris)
        #expect(await waitUntil { lastAdded == ["city"] })
        provider.script(Self.france, pins: [Self.pin("seen")], delay: .milliseconds(300))
        viewModel.viewportChanged(Self.france)
        #expect(lastAdded == ["seen"], "the level seen waited for its query")
    }

    @Test func theAnswerCacheKeepsItsBandAndItsSize() {
        var cache = MapAnswerCache(capacity: 2)
        cache.record([Self.pin("a")], for: Self.france)
        #expect(cache.pins(for: Self.paris) == nil, "another zoom band answered")
        let inside = MapViewport(swLat: 45, swLng: 0, neLat: 48, neLng: 4, zoomLevel: 5)
        #expect(cache.pins(for: inside)?.map(\.postID.rawValue) == ["a"])
        cache.record([Self.pin("b")], for: Self.paris)
        cache.record([Self.pin("c")], for: MapViewport.world)
        #expect(cache.entries.count == 2 && cache.pins(for: inside) == nil, "the oldest stayed")
    }

    // MARK: - Pins first, counts after

    /// Counts already known come with the pins; when the fresh ones land the
    /// same, nothing moves — no reshuffle.
    @Test func knownCountsDoNotReshuffleWhenTheCountsLand() async {
        let provider = ScriptedGeo()
        provider.script(Self.paris, pins: [Self.pin("a", likes: 40), Self.pin("b", likes: 3)], delay: .zero)
        provider.refined = { $0 }
        let viewModel = MapsViewModel(repository: provider)
        var diffs: [MapAnnotationDiff] = []
        viewModel.onDiff = { diffs.append($0) }
        viewModel.viewportChanged(Self.paris)
        #expect(await waitUntil { provider.refinedCalls == 1 })
        try? await Task.sleep(for: .milliseconds(30))
        #expect(diffs.count == 1, "the counts landing moved the map: \(diffs.count) diffs")
    }

    /// Fresh counts that differ refine the pins in place: updates only, the
    /// same pins on the map.
    @Test func freshCountsRefineInPlace() async {
        let provider = ScriptedGeo()
        provider.script(Self.paris, pins: [Self.pin("a"), Self.pin("b")], delay: .zero)
        provider.refined = { pins in pins.map { $0.liked($0.postID.rawValue == "a" ? 90 : 1) } }
        let viewModel = MapsViewModel(repository: provider)
        var diffs: [MapAnnotationDiff] = []
        viewModel.onDiff = { diffs.append($0) }
        viewModel.viewportChanged(Self.paris)
        #expect(await waitUntil { diffs.count == 2 })
        let refine = diffs[1]
        #expect(refine.added.isEmpty && refine.removed.isEmpty)
        #expect(Set(refine.updated.map(\.postID.rawValue)) == ["a", "b"])
    }
}

/// A geo source whose answers are scripted per viewport, with a delay.
private final class ScriptedGeo: GeoDiscoveryProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: (pins: [MapPin], delay: Duration)] = [:]
    private var _refinedCalls = 0
    var refinedCalls: Int { lock.withLock { _refinedCalls } }
    var refined: (@Sendable ([MapPin]) -> [MapPin])?

    func script(_ viewport: MapViewport, pins: [MapPin], delay: Duration) {
        lock.withLock { answers["\(viewport)"] = (pins, delay) }
    }

    func queryTile(_ viewport: MapViewport, filter: MapFilter?) async throws -> TileResult {
        let answer = lock.withLock { answers["\(viewport)"] } ?? ([], .zero)
        if answer.delay > .zero { try? await Task.sleep(for: answer.delay) }
        return TileResult(pins: answer.pins, tileCount: 1)
    }

    func refineLikes(_ pins: [MapPin]) async -> [MapPin] {
        let refine = lock.withLock { () -> (@Sendable ([MapPin]) -> [MapPin])? in
            _refinedCalls += 1
            return refined
        }
        return refine?(pins) ?? pins
    }
}
