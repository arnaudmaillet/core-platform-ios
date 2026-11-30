import CoreGraphics
import CoreModels
import Foundation
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Maps

/// A candidate standing at `point` on `camera`'s screen.
private func candidate(
    _ id: String, at point: CGPoint, on camera: PlacementTestCamera, score: Double = 0
) -> PlacementCandidate {
    let visible = camera.visible
    let anchor = MapPoint(x: visible.minX + point.x / camera.scale, y: visible.minY + point.y / camera.scale)
    return PlacementCandidate(id: id, anchor: anchor, priority: PlacementPriority(rank: .rest, score: score))
}

/// The room `size` big centred on `entry`'s face, on `camera`'s screen.
private func room(
    _ size: CGSize, around entry: PlacementEntry, index: PlacementIndex, camera: PlacementTestCamera
) -> CGRect? {
    guard let slot = index.slot(of: entry.id),
          let point = camera.projection.screenPoint(index.candidates[slot].anchor) else { return nil }
    let centre = CGPoint(x: point.x + entry.offset.dx, y: point.y + entry.offset.dy)
    return CGRect(
        x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height
    )
}

/// The featured view's room among the faces (#2629): the featured face keeps
/// its slot, no other centre lies in the grown view's room, and the
/// neighbours that made room go back to their slots once it goes.
struct PlacementRoomTests {
    let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 14)
    let grown = CGSize(width: 168, height: 168)

    var field: [PlacementCandidate] {
        PlacementFixtures.field(count: 600, centre: camera.centre, spread: camera.visible.width * 0.5, seed: 2629)
    }

    /// The face placed nearest the screen's centre in `layout`.
    func central(_ layout: PlacementLayout, index: PlacementIndex) -> PlacementEntry? {
        let centre = CGPoint(x: PlacementTestCamera.screen.width / 2, y: PlacementTestCamera.screen.height / 2)
        let circles = PlacementFixtures.circles(layout, index: index, projection: camera.projection)
        let faces = Dictionary(uniqueKeysWithValues: layout.entries.filter { $0.tier.isFace }.map { ($0.id, $0) })
        let nearest = circles.filter { faces[$0.id] != nil }.min {
            hypot($0.x - centre.x, $0.y - centre.y) < hypot($1.x - centre.x, $1.y - centre.y)
        }
        return nearest.flatMap { faces[$0.id] }
    }

    @Test func theFeaturedFaceKeepsItsSlotAndIsLarge() {
        let index = PlacementIndex([
            candidate("f", at: CGPoint(x: 200, y: 400), on: camera),
            candidate("o", at: CGPoint(x: 320, y: 600), on: camera, score: 9),
        ])
        let previous = PlacementLayout(entries: [
            PlacementEntry(id: "o", tier: .large, offset: .zero),
            PlacementEntry(id: "f", tier: .medium, offset: CGVector(dx: 10, dy: -6)),
        ], region: camera.region(), considered: 2)
        let layouts = PlacementEngine.layouts(
            camera.snapshot(index, featuredID: "f", previous: previous).with(room: grown, previous: previous)
        )
        for layout in [layouts.shown, layouts.resting] {
            #expect(layout.entries.first == PlacementEntry(id: "f", tier: .large, offset: CGVector(dx: 10, dy: -6)))
        }
    }

    @Test func noOtherCentreLiesInTheGrownViewsRoomAndNeighboursAreNudgedRatherThanHidden() throws {
        let index = PlacementIndex(field)
        let first = PlacementEngine.layout(camera.snapshot(index))
        let featured = try #require(central(first, index: index))
        let layouts = PlacementEngine.layouts(
            camera.snapshot(index, featuredID: featured.id, previous: first).with(room: grown, previous: first)
        )
        let shown = layouts.shown
        let kept = try #require(shown.entries.first)
        #expect(kept.id == featured.id && kept.offset == featured.offset)
        let area = try #require(room(grown, around: kept, index: index, camera: camera))
        let circles = PlacementFixtures.circles(shown, index: index, projection: camera.projection)
        let inside = circles.filter { $0.id != featured.id && area.contains(CGPoint(x: $0.x, y: $0.y)) }
        #expect(inside.isEmpty, "\(inside.count) centres under the view: \(inside.prefix(3).map(\.id))")
        #expect(PlacementFixtures.worstOverlap(circles).depth < 1e-6)
        // Faces standing just inside the room's edge were moved out of it,
        // not hidden: the neighbours make room.
        let resting = Dictionary(uniqueKeysWithValues: layouts.resting.entries.map { ($0.id, $0) })
        let nudged = shown.entries.filter { entry in
            guard let before = resting[entry.id], entry.id != featured.id else { return false }
            return before.offset != entry.offset
        }
        #expect(!nudged.isEmpty, "no neighbour moved out of the room")
        // The resting layout is the pass without the room.
        let plain = PlacementEngine.layout(camera.snapshot(index, featuredID: featured.id, previous: first))
        #expect(layouts.resting == plain)
    }

    @Test func theNeighboursGoBackToTheirSlotsOnceTheRoomGoes() throws {
        let index = PlacementIndex(field)
        let first = PlacementEngine.layout(camera.snapshot(index))
        let featured = try #require(central(first, index: index))
        let made = PlacementEngine.layouts(
            camera.snapshot(index, featuredID: featured.id, previous: first).with(room: grown, previous: first)
        )
        let moved = made.shown.entries.filter { made.resting.entries.contains($0) == false }.map(\.id)
            + made.resting.entries.filter { entry in !made.shown.entries.contains { $0.id == entry.id } }.map(\.id)
        #expect(!moved.isEmpty)
        // The fold is over: no featured post, no room, from the resting layout.
        let back = PlacementEngine.layouts(camera.snapshot(index, previous: made.resting)).shown
        let resting = Dictionary(uniqueKeysWithValues: made.resting.entries.map { ($0.id, $0) })
        let now = Dictionary(uniqueKeysWithValues: back.entries.map { ($0.id, $0) })
        for id in Set(moved) where id != featured.id {
            #expect(now[id] == resting[id], "\(id) did not go back to its slot")
        }
    }

    @Test func aNewRoomOrANewShapeRerunsThePassAndTheSameRoomDoesNot() {
        let camera = PlacementCamera(
            zoom: 14, visible: self.camera.visible, isGlobe: false, isMoving: false, time: 10
        )
        let last = PlacementRun(
            camera: camera, region: self.camera.region(), dataVersion: 1, featuredID: "f", featuredRoom: grown
        )
        func decide(_ room: CGSize?) -> PlacementDecision {
            PlacementSchedule.decide(last: last, camera: camera, dataVersion: 1, featuredID: "f", featuredRoom: room)
        }
        #expect(decide(grown) == .reuse)
        #expect(decide(CGSize(width: 126, height: 224)) == .run(.featuredChanged))
        #expect(decide(nil) == .run(.featuredChanged))
    }
}

/// The centre pick on the faces' layout model (#2629): the face nearest the
/// open centre, kept within the 18 pt give, never a dot; the featured face
/// counts under its view.
struct MapFacesFeaturedPickTests {
    let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 14)
    var centre: CGPoint { CGPoint(x: PlacementTestCamera.screen.width / 2, y: PlacementTestCamera.screen.height / 2) }

    /// The model fed `candidates`, laid out on `camera` and settled; `pictured`
    /// says who has a picture on the GPU (a face without one is a dot).
    func settled(_ candidates: [PlacementCandidate], pictured: (String) -> Bool = { _ in true }) -> MapFacesModel {
        var model = MapFacesModel()
        for (number, candidate) in candidates.enumerated() {
            model.upsert(
                id: candidate.id, coordinate: candidate.anchor.coordinate, priority: candidate.priority, isLocked: false
            )
            if pictured(candidate.id) { model.setPicture(cell: UInt32(number), for: candidate.id, at: 0) }
        }
        model.apply(PlacementEngine.layout(camera.snapshot(PlacementIndex(candidates))), at: 0)
        model.step(at: 4)
        return model
    }

    func pick(_ model: MapFacesModel, on camera: PlacementTestCamera, current: String?) -> String? {
        let projection = camera.projection
        let centres = model.pickCentres { anchor in
            projection.screenPoint(MapPoint(
                x: anchor.mercator.x * WebMercator.worldSide, y: anchor.mercator.y * WebMercator.worldSide
            ))
        }
        let candidates = centres.map { (id: $0.key, point: $0.value) }.sorted { $0.id < $1.id }
        return MapCentrePick.pick(candidates: candidates, centre: centre, current: current)
    }

    var pair: [PlacementCandidate] {
        [
            candidate("a", at: CGPoint(x: centre.x - 16, y: centre.y), on: camera),
            candidate("b", at: CGPoint(x: centre.x + 44, y: centre.y), on: camera),
        ]
    }

    @Test func theFaceNearestTheCentreIsPickedAndAPanWithinTheGiveKeepsIt() {
        let model = settled(pair)
        #expect(pick(model, on: camera, current: nil) == "a")
        // 15 pt to the left: b is now 2 pt nearer, well within 18 pt.
        let small = camera.moved(by: CGVector(dx: 15, dy: 0))
        #expect(pick(model, on: small, current: "a") == "a", "a small pan changed the pick")
        #expect(pick(model, on: small, current: nil) == "b")
        // 30 pt: b nearer by more than the give.
        #expect(pick(model, on: camera.moved(by: CGVector(dx: 30, dy: 0)), current: "a") == "b")
    }

    @Test func aDotIsNeverPicked() {
        // `a`, nearest, has no picture yet: it waits as a dot.
        let model = settled(pair) { $0 != "a" }
        #expect(model.records["a"]?.current.dot == 1)
        #expect(pick(model, on: camera, current: nil) == "b")
        #expect(pick(model, on: camera, current: "a") == "b", "the dot kept the pick")
    }

    @Test func theFeaturedFaceStillCountsUnderItsView() {
        var model = settled(pair)
        model.setFeatured(true, for: "a")
        #expect(model.instances().count == 1, "the featured face is drawn under its view")
        #expect(pick(model, on: camera.moved(by: CGVector(dx: 15, dy: 0)), current: "a") == "a")
    }
}

/// The neighbours make room on their springs and come back on them (#2629).
struct MapFacesRoomSpringTests {
    let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 14)
    let grown = CGSize(width: 168, height: 168)

    func project(_ anchor: MapFaceAnchor) -> CGPoint? {
        camera.projection.screenPoint(MapPoint(
            x: anchor.mercator.x * WebMercator.worldSide, y: anchor.mercator.y * WebMercator.worldSide
        ))
    }

    @Test func theNeighboursSpringOutOfTheRoomAndBack() throws {
        let candidates = PlacementFixtures.field(
            count: 500, centre: camera.centre, spread: camera.visible.width * 0.5, seed: 26_290
        )
        let index = PlacementIndex(candidates)
        var model = MapFacesModel()
        for (number, candidate) in candidates.enumerated() {
            model.upsert(
                id: candidate.id, coordinate: candidate.anchor.coordinate, priority: candidate.priority, isLocked: false
            )
            model.setPicture(cell: UInt32(number), for: candidate.id, at: 0)
        }
        let first = PlacementEngine.layout(camera.snapshot(index))
        model.apply(first, at: 0)
        model.step(at: 4)
        let before = Dictionary(uniqueKeysWithValues: model.slots(project: project).map { ($0.id, $0) })
        let centre = CGPoint(x: PlacementTestCamera.screen.width / 2, y: PlacementTestCamera.screen.height / 2)
        let featured = try #require(before.values.filter { !$0.isDot }.min {
            hypot($0.centre.x - centre.x, $0.centre.y - centre.y) < hypot($1.centre.x - centre.x, $1.centre.y - centre.y)
        })
        model.setFeatured(true, for: featured.id)

        // The view grows: the room is made, on springs.
        let made = PlacementEngine.layouts(
            camera.snapshot(index, featuredID: featured.id, previous: first).with(room: grown, previous: first)
        )
        model.apply(made.shown, at: 4)
        model.step(at: 4.08)
        #expect(!model.active.isEmpty, "the neighbours jumped")
        model.step(at: 8)
        #expect(model.active.isEmpty)
        let area = CGRect(
            x: featured.centre.x - grown.width / 2, y: featured.centre.y - grown.height / 2,
            width: grown.width, height: grown.height
        )
        let during = model.slots(project: project)
        #expect(during.allSatisfy { !area.contains($0.centre) }, "a face's centre is under the grown view")
        // Who made room: moved out of their resting slot, or hidden.
        let home = Dictionary(uniqueKeysWithValues: made.resting.entries.map { ($0.id, $0) })
        let shown = Dictionary(uniqueKeysWithValues: made.shown.entries.map { ($0.id, $0) })
        let madeRoom = home.keys.filter { $0 != featured.id && shown[$0] != home[$0] }
        #expect(!madeRoom.isEmpty, "no neighbour made room")
        let movedIDs = madeRoom.filter { id in
            guard let now = during.first(where: { $0.id == id }), let old = before[id] else { return false }
            return hypot(old.centre.x - now.centre.x, old.centre.y - now.centre.y) > 0.5
        }
        #expect(!movedIDs.isEmpty, "no neighbour moved on its springs")

        // The view folds and its face is back: the room goes, the
        // neighbours spring back to their slots.
        model.setFeatured(false, for: featured.id)
        let back = PlacementEngine.layouts(camera.snapshot(index, previous: made.resting)).shown
        model.apply(back, at: 8)
        model.step(at: 8.08)
        #expect(!model.active.isEmpty, "the neighbours jumped back")
        model.step(at: 12)
        let after = Dictionary(uniqueKeysWithValues: model.slots(project: project).map { ($0.id, $0) })
        for id in madeRoom {
            let slot = try #require(home[id])
            let record = try #require(model.records[id])
            let anchor = try #require(project(record.anchor))
            let now = try #require(after[id], "\(id) did not come back")
            let distance = hypot(anchor.x + slot.offset.dx - now.centre.x, anchor.y + slot.offset.dy - now.centre.y)
            #expect(distance < 0.01, "\(id) is not back in its slot")
            #expect(now.tier == slot.tier)
        }
    }
}

/// The handover with the Metal face (#2629), against a fake canvas whose
/// frames and folds are stepped by hand: one face in every frame.
@MainActor
struct MapFacesHandoverTests {
    @MainActor
    final class FakeSteps: MapFacesHandoverSteps {
        var calls: [String] = []
        var frames: [@MainActor () -> Void] = []
        var folds: [@MainActor () -> Void] = []
        var onScreen = true

        func placeTwin(_ id: String) { calls.append("twin \(id)") }
        func isTwinOnScreen(_ id: String) -> Bool { onScreen }
        func setFaceHidden(_ hidden: Bool, _ id: String) { calls.append("\(hidden ? "hide" : "show") face \(id)") }
        func prepareFold(_ id: String) { calls.append("fold to face \(id)") }
        func releaseView(_ id: String) { calls.append("release \(id)") }
        func dismissView(_ id: String) { calls.append("dismiss \(id)") }
        func afterNextFrame(_ body: @escaping @MainActor () -> Void) { frames.append(body) }
        func afterFold(_ id: String, _ body: @escaping @MainActor () -> Void) { folds.append(body) }
        func roomChanged() { calls.append("room") }

        func frame() {
            let due = frames
            frames.removeAll()
            due.forEach { $0() }
        }

        func endFold() {
            let due = folds
            folds.removeAll()
            due.forEach { $0() }
        }
    }

    @Test func theTwinGoesOverTheFaceThenTheFaceHidesThenTheViewGrowsAndTakesItsRoom() {
        let steps = FakeSteps()
        let handover = MapFacesHandover(steps: steps)
        handover.unfold("m1")
        #expect(steps.calls == ["twin m1"])
        #expect(handover.roomID == nil)
        // Frame 1 drew the twin over the face: the face hides.
        steps.frame()
        #expect(steps.calls == ["twin m1", "hide face m1"])
        #expect(handover.roomID == nil, "the room was taken while the face was still drawn under its twin")
        // Frame 2 drew the twin alone: the view grows, and makes room.
        steps.frame()
        #expect(steps.calls == ["twin m1", "hide face m1", "release m1", "room"])
        #expect(handover.phases["m1"] == .shown && handover.roomID == "m1")
    }

    @Test func aTwinNotYetDrawnWaitsAFewFramesBeforeTheFaceHides() {
        let steps = FakeSteps()
        steps.onScreen = false
        let handover = MapFacesHandover(steps: steps)
        handover.unfold("m1")
        steps.frame()
        steps.frame()
        #expect(steps.calls == ["twin m1"])
        steps.onScreen = true
        steps.frame()
        #expect(steps.calls.last == "hide face m1")
    }

    @Test func onAFoldTheViewShrinksToTheFaceThenTheFaceComesBackThenTheViewLeaves() {
        let steps = FakeSteps()
        let handover = MapFacesHandover(steps: steps)
        handover.unfold("m1")
        steps.frame(); steps.frame()
        steps.calls.removeAll()
        handover.fold("m1")
        #expect(steps.calls == ["fold to face m1", "release m1", "room"])
        #expect(handover.roomID == "m1", "the room went before the view folded")
        steps.frame()
        #expect(!steps.calls.contains("show face m1"), "the face came back under a grown view")
        steps.endFold()
        #expect(steps.calls.suffix(2) == ["show face m1", "room"])
        #expect(handover.roomID == nil)
        #expect(!steps.calls.contains("dismiss m1"), "the view left in the frame the face came back")
        steps.frame()
        #expect(steps.calls.last == "dismiss m1")
        #expect(!handover.hasView("m1"))
    }

    @Test func theNewestViewOwnsTheRoomWhileTheOldOneFolds() {
        let steps = FakeSteps()
        let handover = MapFacesHandover(steps: steps)
        handover.unfold("m1")
        steps.frame(); steps.frame()
        handover.fold("m1")
        #expect(handover.roomID == "m1")
        handover.unfold("m2")
        steps.frame(); steps.frame()
        #expect(handover.roomID == "m2")
        steps.endFold(); steps.frame()
        #expect(!handover.hasView("m1") && handover.roomID == "m2")
    }

    @Test func featuringAFaceAgainWhileItFoldsKeepsItsViewAndHidesTheFaceAgain() {
        let steps = FakeSteps()
        let handover = MapFacesHandover(steps: steps)
        handover.unfold("m1")
        steps.frame(); steps.frame()
        handover.fold("m1")
        steps.endFold()
        steps.calls.removeAll()
        handover.unfold("m1")
        steps.frame(); steps.frame()
        #expect(!steps.calls.contains("dismiss m1") && !steps.calls.contains("twin m1"))
        #expect(steps.calls.first == "hide face m1")
        #expect(handover.phases["m1"] == .shown && handover.roomID == "m1")
    }

    @Test func aFaceLeavingTakesItsViewAndItsRoomAtOnce() {
        let steps = FakeSteps()
        let handover = MapFacesHandover(steps: steps)
        handover.unfold("m1")
        steps.frame(); steps.frame()
        steps.calls.removeAll()
        handover.drop("m1")
        #expect(steps.calls == ["dismiss m1", "room"])
        #expect(handover.roomID == nil)
        steps.frame(); steps.endFold()
        #expect(steps.calls == ["dismiss m1", "room"])
    }
}

/// The featured view over a face (#2629): it stands as the face — a circle
/// its size — grows to what a media marker grows to, on the marker's
/// corner, and folds back to the face as it then stands; the hero's card
/// wears the face's circle.
@MainActor
struct MapFacesFeaturedViewTests {
    private func marker(in window: UIWindow, side: CGFloat) -> MapAnnotationView {
        let view = MapAnnotationView(annotation: nil, reuseIdentifier: nil)
        let pin = MapPin(
            postID: PostID("v"), latitude: 48.85, longitude: 2.35, thumbnailURL: URL(string: "mock://media/v"),
            kind: .video
        )
        view.configure(with: pin, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        view.center = CGPoint(x: 200, y: 400)
        window.addSubview(view)
        let card = view.card
        card.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        card.restingCornerOverride = side / 2
        card.setCornerRadius(side / 2)
        view.featuredHalo.facePose = MapFeaturedHalo.FacePose(side: side)
        return view
    }

    @Test func itGrowsFromTheFaceToTheMediaMarkersSizeAndFoldsBackToTheFaceAsItStands() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.isHidden = false
        defer { window.isHidden = true }
        let view = marker(in: window, side: 32)
        var changes = 0
        view.featuredHalo.onFootprintChange = { changes += 1 }
        let card = view.card
        #expect(card.debugContentView.layer.mask == nil, "the face wore the tile")
        view.setFeatured(true, animated: false)
        #expect(card.bounds.size == CGSize(width: 168, height: 168), "it did not grow to a media marker's size")
        #expect(card.layer.cornerRadius == PinCardView.cornerRadius)
        #expect(card.restingCornerOverride == nil && card.debugContentView.layer.mask != nil, "grown, not on the tile")
        view.featuredHalo.setGrownAspect(9.0 / 16, in: view, animated: false)
        #expect(view.featuredHalo.footprint == CGSize(width: 126, height: 224))
        #expect(changes >= 2, "the faces were not told the room changed")
        // A pass made the face large while it was hidden: the fold lands there.
        view.featuredHalo.facePose = MapFeaturedHalo.FacePose(side: 48)
        view.setFeatured(false, animated: false)
        #expect(card.bounds.size == CGSize(width: 48, height: 48))
        #expect(card.layer.cornerRadius == 24 && card.restingCornerOverride == 24)
        #expect(card.debugContentView.layer.mask == nil, "the folded face wore the tile")
        #expect(view.featuredHalo.footprint == nil)
    }

    @Test func itSqueezesAsACircleThenSpringsOnTheMarkersCorner() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.isHidden = false
        defer { window.isHidden = true }
        let view = marker(in: window, side: 48)
        let card = view.card
        var corners: [CGFloat] = []
        var ends: [(Bool) -> Void] = []
        view.featuredHalo.animate = { _, animations, completion in
            animations()
            corners.append(card.layer.cornerRadius)
            ends.append(completion)
        }
        view.setFeatured(true, animated: true)
        #expect(card.bounds.size == CGSize(width: 43, height: 43))
        #expect(corners == [21.5], "the face did not squeeze as a circle")
        ends[0](true)
        #expect(corners.last == PinCardView.cornerRadius)
        ends[1](true)
        view.setFeatured(false, animated: true)
        ends[2](true)
        #expect(corners.last == 24, "the fold did not end on the face's circle")
    }

    @Test func theHerosCardRestsOnTheFacesCircle() {
        let card = PinCardView(frame: CGRect(x: 0, y: 0, width: 48, height: 48))
        card.setFace(.media)
        #expect(card.zoomRestingCornerRadius == PinCardView.cornerRadius)
        card.restingCornerOverride = 24
        card.setFace(.media)
        #expect(card.zoomRestingCornerRadius == 24)
        #expect(card.layer.cornerRadius == 24)
        card.restingCornerOverride = nil
        #expect(card.zoomRestingCornerRadius == PinCardView.cornerRadius)
    }
}
