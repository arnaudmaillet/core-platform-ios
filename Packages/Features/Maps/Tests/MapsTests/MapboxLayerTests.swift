import CoreLocation
import Foundation
@preconcurrency import MapboxMaps
import Testing
@testable import Maps

/// The Mapbox engine's markers (#2612): the features the store hands the
/// packed faces (#2676: the symbol layer, its source and the featured view's
/// handover went) and the redraw budget. Encoded by hand: no map view, no
/// token.
struct MapboxMarkerFeatureTests {
    private static func json(_ value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func aMarkersFeatureCarriesItsIdAndItsOrder() throws {
        let feature = MapboxMarkerFeature.feature(
            id: "m7", coordinate: CLLocationCoordinate2D(latitude: 48.85, longitude: 2.35), sortKey: 1_000_042
        )
        let encoded = try Self.json(feature)
        #expect(encoded["id"] as? String == "m7")
        let properties = try #require(encoded["properties"] as? [String: Any])
        #expect(properties["id"] as? String == "m7")
        #expect(properties["icon"] == nil, "no bitmap: the faces draw it")
        #expect(properties["rank"] as? Double == 1_000_042)
        let geometry = try #require(encoded["geometry"] as? [String: Any])
        let coordinates = try #require(geometry["coordinates"] as? [Double])
        #expect(coordinates == [2.35, 48.85])
    }

    @Test func anOpenMarkerDrawsOverALockedOneAndTheMostLikedOnTop() {
        let locked = MapboxMarkerFeature.sortKey(isLocked: true, likes: 900_000)
        let open = MapboxMarkerFeature.sortKey(isLocked: false, likes: 0)
        let liked = MapboxMarkerFeature.sortKey(isLocked: false, likes: 12)
        #expect(open > locked)
        #expect(liked > open)
    }
}

struct MapMarkerRedrawQueueTests {
    @Test func markersAreDrawnAFewPerFrameOldestFirst() {
        var queue = MapMarkerRedrawQueue(budget: 3)
        for index in 0..<10 { queue.enqueue("m\(index)") }
        #expect(queue.nextBatch() == ["m0", "m1", "m2"])
        #expect(queue.nextBatch() == ["m3", "m4", "m5"])
        #expect(queue.nextBatch() == ["m6", "m7", "m8"])
        #expect(queue.nextBatch() == ["m9"])
        #expect(queue.isEmpty)
        #expect(queue.nextBatch().isEmpty)
    }

    @Test func aMarkerAskingTwiceIsDrawnOnceInItsFirstPlace() {
        var queue = MapMarkerRedrawQueue(budget: 2)
        queue.enqueue("a")
        queue.enqueue("b")
        queue.enqueue("a")
        #expect(queue.pending == ["a", "b"])
    }

    @Test func aMarkerThatLeftIsNotDrawn() {
        var queue = MapMarkerRedrawQueue(budget: 3)
        ["a", "b", "c"].forEach { queue.enqueue($0) }
        queue.remove(["b"])
        #expect(queue.nextBatch() == ["a", "c"])
    }

    @Test func theDefaultBudgetIsTheSpikes() {
        #expect(MapMarkerRedrawQueue().budget == 3)
    }
}
