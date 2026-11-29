import CoreLocation
import Foundation
@preconcurrency import MapboxMaps
import Testing
@testable import Maps

/// The Mapbox engine's markers (#2612): their layer and features, the redraw
/// budget, and the featured post's handover between the layer and its view.
/// Encoded and stepped by hand: no map view, no token.
struct MapboxMarkerLayerSpecTests {
    private static func json(_ value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func aMarkersFeatureCarriesItsIdItsPictureAndItsOrder() throws {
        let feature = MapboxMarkerLayerSpec.feature(
            id: "m7", coordinate: CLLocationCoordinate2D(latitude: 48.85, longitude: 2.35), sortKey: 1_000_042
        )
        let encoded = try Self.json(feature)
        #expect(encoded["id"] as? String == "m7")
        let properties = try #require(encoded["properties"] as? [String: Any])
        #expect(properties["id"] as? String == "m7")
        #expect(properties["icon"] as? String == "map-marker-m7")
        #expect(properties["rank"] as? Double == 1_000_042)
        let geometry = try #require(encoded["geometry"] as? [String: Any])
        let coordinates = try #require(geometry["coordinates"] as? [Double])
        #expect(coordinates == [2.35, 48.85])
    }

    /// Option (a), the owner's: every marker drawn, our clustering decides.
    @Test func theLayerAlwaysDrawsItsMarkersInSortKeyOrder() throws {
        let layer = try Self.json(MapboxMarkerLayerSpec.layer())
        let layout = try #require(layer["layout"] as? [String: Any])
        #expect(layout["icon-allow-overlap"] as? Bool == true)
        #expect(layout["icon-ignore-placement"] as? Bool == true)
        #expect(layout["symbol-sort-key"] != nil)
        // Over the basemap's labels: no slot puts it above the whole style.
        #expect(layer["slot"] == nil)
    }

    /// Hidden by feature state, at once: no transition, or it would fade.
    @Test func aMarkerHidesByFeatureStateWithoutAFade() throws {
        let layer = try Self.json(MapboxMarkerLayerSpec.layer())
        let paint = try #require(layer["paint"] as? [String: Any])
        let opacity = String(describing: paint["icon-opacity"] ?? "")
        #expect(opacity.contains("feature-state"))
        #expect(opacity.contains(MapboxMarkerLayerSpec.featuredKey))
        #expect(opacity.contains(MapboxMarkerLayerSpec.concealedKey))
        let transition = try #require(paint["icon-opacity-transition"] as? [String: Any])
        #expect(transition["duration"] as? Double == 0)
    }

    @Test func anOpenMarkerDrawsOverALockedOneAndTheMostLikedOnTop() {
        let locked = MapboxMarkerLayerSpec.sortKey(isLocked: true, likes: 900_000)
        let open = MapboxMarkerLayerSpec.sortKey(isLocked: false, likes: 0)
        let liked = MapboxMarkerLayerSpec.sortKey(isLocked: false, likes: 12)
        #expect(open > locked)
        #expect(liked > open)
    }

    @Test func theSourceKeysFeatureStateByTheMarkersID() throws {
        let source = try Self.json(MapboxMarkerLayerSpec.source())
        #expect(source["promoteId"] as? String == "id")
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
        queue.remove("b")
        #expect(queue.nextBatch() == ["a", "c"])
    }

    @Test func theDefaultBudgetIsTheSpikes() {
        #expect(MapMarkerRedrawQueue().budget == 3)
    }
}

/// The handover's order, against a fake engine whose frames, feature-state
/// answers and folds are stepped by hand.
@MainActor
struct MapFeaturedHandoverTests {
    @MainActor
    final class FakeSteps: MapFeaturedHandoverSteps {
        var calls: [String] = []
        var frames: [@MainActor () -> Void] = []
        var applied: [@MainActor () -> Void] = []
        var folds: [@MainActor () -> Void] = []
        var onScreen = true

        func placeView(_ id: String) { calls.append("place \(id)") }
        func isViewOnScreen(_ id: String) -> Bool { onScreen }
        func setMarkerFeatured(_ featured: Bool, _ id: String, applied: @escaping @MainActor () -> Void) {
            calls.append("\(featured ? "hide" : "show") marker \(id)")
            self.applied.append(applied)
        }
        func releaseView(_ id: String) { calls.append("release \(id)") }
        func removeView(_ id: String) { calls.append("remove \(id)") }
        func afterNextFrame(_ body: @escaping @MainActor () -> Void) { frames.append(body) }
        func afterFold(_ id: String, _ body: @escaping @MainActor () -> Void) { folds.append(body) }

        func frame() {
            let due = frames
            frames.removeAll()
            due.forEach { $0() }
        }

        func apply() {
            let due = applied
            applied.removeAll()
            due.forEach { $0() }
        }

        func endFold() {
            let due = folds
            folds.removeAll()
            due.forEach { $0() }
        }
    }

    @Test func theViewGoesOnTopFirstThenTheMarkerHidesThenTheViewUnfolds() {
        let steps = FakeSteps()
        let handover = MapFeaturedHandover(steps: steps)
        handover.unfold("m1")
        #expect(steps.calls == ["place m1"])
        #expect(handover.phases["m1"] == .placing)
        steps.frame()
        #expect(steps.calls == ["place m1", "hide marker m1"])
        // Not unfolded before the map took the state, and drew a frame with it.
        steps.apply()
        #expect(steps.calls.last == "hide marker m1")
        steps.frame()
        #expect(steps.calls == ["place m1", "hide marker m1", "release m1"])
        #expect(handover.phases["m1"] == .shown)
    }

    @Test func aViewNotYetDrawnWaitsAFewFramesBeforeTheMarkerHides() {
        let steps = FakeSteps()
        steps.onScreen = false
        let handover = MapFeaturedHandover(steps: steps)
        handover.unfold("m1")
        steps.frame()
        steps.frame()
        #expect(steps.calls == ["place m1"])
        steps.onScreen = true
        steps.frame()
        #expect(steps.calls == ["place m1", "hide marker m1"])
    }

    @Test func onAFoldTheMarkerComesBackFirstAndTheViewLeavesAFrameLater() {
        let steps = FakeSteps()
        let handover = MapFeaturedHandover(steps: steps)
        handover.unfold("m1")
        steps.frame(); steps.apply(); steps.frame()
        steps.calls.removeAll()
        handover.fold("m1")
        #expect(handover.phases["m1"] == .folding)
        #expect(!steps.calls.contains { $0.hasPrefix("show") })
        steps.endFold()
        #expect(steps.calls.last == "show marker m1")
        steps.apply()
        #expect(!steps.calls.contains("remove m1"))
        steps.frame()
        #expect(steps.calls.last == "remove m1")
        #expect(!handover.hasView("m1"))
    }

    @Test func featuringAPostAgainWhileItFoldsKeepsItsViewAndHidesTheMarkerAgain() {
        let steps = FakeSteps()
        let handover = MapFeaturedHandover(steps: steps)
        handover.unfold("m1")
        steps.frame(); steps.apply(); steps.frame()
        handover.fold("m1")
        steps.endFold()
        steps.calls.removeAll()
        handover.unfold("m1")
        // The fold's "marker back" answer is superseded: the view stays.
        steps.apply(); steps.frame(); steps.apply(); steps.frame()
        #expect(!steps.calls.contains("remove m1"))
        #expect(!steps.calls.contains("place m1"))
        #expect(steps.calls.contains("hide marker m1"))
        #expect(handover.phases["m1"] == .shown)
    }

    @Test func aMarkerLeavingTakesItsViewAtOnce() {
        let steps = FakeSteps()
        let handover = MapFeaturedHandover(steps: steps)
        handover.unfold("m1")
        handover.drop("m1")
        #expect(steps.calls == ["place m1", "remove m1"])
        // Its pending steps do nothing.
        steps.frame(); steps.apply(); steps.frame()
        #expect(steps.calls == ["place m1", "remove m1"])
    }

    @Test func twoPostsHandOverIndependently() {
        let steps = FakeSteps()
        let handover = MapFeaturedHandover(steps: steps)
        handover.unfold("m1")
        steps.frame(); steps.apply(); steps.frame()
        handover.fold("m1")
        handover.unfold("m2")
        steps.frame(); steps.apply(); steps.frame()
        #expect(handover.phases["m2"] == .shown)
        #expect(handover.phases["m1"] == .folding)
        steps.endFold(); steps.apply(); steps.frame()
        #expect(!handover.hasView("m1"))
        #expect(handover.hasView("m2"))
    }
}
