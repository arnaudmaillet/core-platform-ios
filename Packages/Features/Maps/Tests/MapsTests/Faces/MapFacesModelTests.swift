import CoreGraphics
import CoreLocation
import Foundation
import LaunchArguments
@preconcurrency import MapboxMaps
import Testing
@testable import Maps

/// The faces' layout model (#2628): the placement's layout springs into the
/// faces the GPU draws, by identity — and what it draws never overlaps.
struct MapFacesModelTests {
    let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 13)

    /// The model fed `candidates`, each with a picture on the GPU.
    func model(_ candidates: [PlacementCandidate], reduceMotion: Bool = false) -> MapFacesModel {
        var model = MapFacesModel(reduceMotion: reduceMotion)
        for (number, candidate) in candidates.enumerated() {
            model.upsert(
                id: candidate.id, coordinate: candidate.anchor.coordinate, priority: candidate.priority,
                isLocked: false
            )
            model.setPicture(cell: UInt32(number), for: candidate.id, at: 0)
        }
        return model
    }

    /// The flat projection of `camera`, on an anchor.
    func project(_ camera: PlacementTestCamera) -> (MapFaceAnchor) -> CGPoint? {
        let projection = camera.projection
        return { anchor in
            projection.screenPoint(MapPoint(
                x: anchor.mercator.x * WebMercator.worldSide, y: anchor.mercator.y * WebMercator.worldSide
            ))
        }
    }

    func layout(_ candidates: [PlacementCandidate], camera: PlacementTestCamera, previous: PlacementLayout? = nil)
        -> PlacementLayout {
        PlacementEngine.layout(camera.snapshot(PlacementIndex(candidates), previous: previous))
    }

    var field: [PlacementCandidate] {
        PlacementFixtures.field(count: 700, centre: PlacementFixtures.paris, spread: 60_000, seed: 2628)
    }

    @Test func noTwoFacesOverlapOnceTheSpringsRest() {
        let candidates = field
        var model = model(candidates)
        let first = layout(candidates, camera: camera)
        model.apply(first, at: 0)
        model.step(at: 4)
        #expect(model.active.isEmpty)
        let slots = model.slots(project: project(camera))
        let faces = slots.filter { !$0.isDot }
        #expect(faces.count > 50)
        #expect(MapFacesQA.overlaps(faces) == 0)
        // Each face is drawn at its layout's tier and offset.
        let entries = Dictionary(uniqueKeysWithValues: first.entries.map { ($0.id, $0) })
        for slot in faces {
            #expect(slot.tier == entries[slot.id]?.tier)
            #expect(abs(slot.radius - PlacementConfig.default.radius(of: slot.tier)) < 0.01)
        }
    }

    @Test(arguments: [0.3, -0.4, 1.0])
    func aZoomStepReflowsOnSpringsAndLandsWithoutOverlap(step: Double) {
        let candidates = field
        var model = model(candidates)
        let first = layout(candidates, camera: camera)
        model.apply(first, at: 0)
        model.step(at: 4)
        let zoomed = camera.zoomed(by: step)
        let second = layout(candidates, camera: zoomed, previous: first)
        model.apply(second, at: 4)
        // Mid-flight: something moves, by identity.
        model.step(at: 4.05)
        #expect(!model.active.isEmpty)
        model.step(at: 8)
        #expect(model.active.isEmpty)
        #expect(MapFacesQA.overlaps(model.slots(project: project(zoomed)).filter { !$0.isDot }) == 0)
    }

    /// The halo's faces over every other (#2814): drawn last, the one
    /// wearing it above the halo's pass, the one being left under it — and
    /// the taps follow what is drawn on top.
    @Test func theHaloLiftsItsFacesAboveTheOthers() throws {
        let candidates = Array(field.prefix(40))
        var model = model(candidates)
        model.apply(layout(candidates, camera: camera), at: 0)
        model.step(at: 4)
        let order = model.drawOrder
        let project = project(camera)
        // The two lowest faces drawn: lifting them shows.
        let bottomUp = model.slots(project: project).map(\.id).reversed()
        let worn = try #require(bottomUp.first)
        let drawn = model.instances().count

        model.lifted = ([], [worn])
        #expect(model.layeredOrder.last == worn)
        let resting = model.layeredInstances()
        #expect(resting.instances.count == drawn && resting.aboveHalo == drawn - 1, "the halo under its face only")
        #expect(model.slots(project: project).first?.id == worn, "a tap in the overlap missed the haloed face")

        let left = try #require(bottomUp.dropFirst().first)
        model.lifted = ([left], [worn])
        #expect(Array(model.layeredOrder.suffix(2)) == [left, worn])
        #expect(model.layeredInstances().aboveHalo == drawn - 1, "the face left must stay under the halo")

        model.lifted = ([], [])
        #expect(model.layeredOrder == order)
        #expect(model.layeredInstances().aboveHalo == drawn, "no halo, nothing above it")

        model.lifted = ([], ["gone"])
        #expect(model.layeredOrder == order && model.layeredInstances().aboveHalo == drawn)
    }

    @Test func aFaceEntersFromNothingAtItsSlot() {
        let candidates = Array(field.prefix(40))
        var model = model(candidates)
        let layout = layout(candidates, camera: camera)
        model.apply(layout, at: 0)
        guard let entry = layout.entries.first, let record = model.records[entry.id] else {
            Issue.record("nothing placed")
            return
        }
        #expect(record.current.scale == 0)
        #expect(record.current.dx == Double(entry.offset.dx) && record.current.dy == Double(entry.offset.dy))
        model.step(at: 4)
        #expect(abs((model.records[entry.id]?.current.scale ?? 0) - 1) < 0.01)
    }

    @Test func aFaceWithoutItsPictureWaitsAsADotThenGrows() {
        var model = MapFacesModel()
        let anchor = PlacementFixtures.paris
        model.upsert(id: "a", coordinate: anchor.coordinate, priority: PlacementPriority(rank: .rest), isLocked: false)
        let layout = PlacementLayout(
            entries: [PlacementEntry(id: "a", tier: .large, offset: .zero)], region: .world, considered: 1
        )
        model.apply(layout, at: 0)
        model.step(at: 3)
        #expect(model.records["a"]?.current.dot == 1)
        #expect(abs((model.records["a"]?.current.scale ?? 0) - 8.0 / 48) < 0.01)
        model.setPicture(cell: 7, for: "a", at: 3)
        model.step(at: 6)
        #expect(model.records["a"]?.current.dot == 0)
        #expect(abs((model.records["a"]?.current.scale ?? 0) - 1) < 0.01)
    }

    @Test func aLeavingFaceSpringsOutThenGoes() {
        let candidates = Array(field.prefix(30))
        var model = model(candidates)
        model.apply(layout(candidates, camera: camera), at: 0)
        model.step(at: 3)
        guard let id = model.drawOrder.last else {
            Issue.record("nothing drawn")
            return
        }
        model.remove(id, at: 3)
        model.step(at: 3.05)
        #expect(model.records[id] != nil)
        model.step(at: 6)
        #expect(model.records[id] == nil)
        #expect(!model.drawOrder.contains(id))
    }

    @Test func underReduceMotionAFaceFadesInWhereItStands() {
        let candidates = Array(field.prefix(20))
        var model = model(candidates, reduceMotion: true)
        let layout = layout(candidates, camera: camera)
        model.apply(layout, at: 0)
        guard let entry = layout.entries.first, let record = model.records[entry.id] else {
            Issue.record("nothing placed")
            return
        }
        #expect(abs(record.current.scale - PlacementConfig.default.radius(of: entry.tier) / 24) < 0.01)
        #expect(record.current.opacity == 0)
        model.step(at: 3)
        #expect(model.records[entry.id]?.current.opacity == 1)
    }

    @Test func theInstancesAreDrawnInPriorityOrderTheHighestLast() {
        let candidates = Array(field.prefix(60))
        var model = model(candidates)
        let layout = layout(candidates, camera: camera)
        model.apply(layout, at: 0)
        model.step(at: 3)
        let instances = model.instances()
        guard let top = layout.entries.first, let record = model.records[top.id], let last = instances.last else {
            Issue.record("nothing drawn")
            return
        }
        #expect(last.mercHi == MapFacesGeo.split(record.anchor.mercator).hi)
        #expect(instances.count == layout.entries.count)
    }

    @Test func aFlyingFaceIsFlaggedHidden() {
        let candidates = Array(field.prefix(10))
        var model = model(candidates)
        model.apply(layout(candidates, camera: camera), at: 0)
        model.step(at: 3)
        guard let id = model.drawOrder.last else { return }
        let drawn = model.instances().count
        model.setConcealed(true, for: id)
        #expect(model.records[id].map { MapFacesModel.instance(of: $0, size: 48).flags & 1 } == 1)
        #expect(model.instances().count == drawn - 1)
        model.setConcealed(false, for: id)
        #expect(model.instances().count == drawn)
    }

    /// A flying face that wears the halo stays in the draw list while its
    /// halo fades (#2773), flagged hidden; out of it once faded.
    @Test func aFlyingFaceKeepsItsHaloWhileItFades() {
        let candidates = Array(field.prefix(10))
        var model = model(candidates)
        model.apply(layout(candidates, camera: camera), at: 0)
        model.step(at: 3)
        guard let id = model.drawOrder.last else { return }
        let drawn = model.instances().count
        model.setHalo(id)
        model.setConcealed(true, for: id)
        #expect(model.instances().count == drawn - 1)
        #expect(model.instances(keepingHalo: true).count == drawn)
        // Without the halo, nothing keeps it.
        model.setHalo(nil)
        #expect(model.instances(keepingHalo: true).count == drawn - 1)
    }

    @Test func aLockedFaceAndAPressedOneAreFlagged() {
        var model = MapFacesModel()
        model.upsert(id: "a", coordinate: PlacementFixtures.paris.coordinate, priority: .init(rank: .rest), isLocked: true)
        model.setHighlighted("a")
        guard let record = model.records["a"] else { return }
        let flags = MapFacesModel.instance(of: record, size: 48).flags
        #expect(flags & MapFaceInstance.Flags.locked != 0)
        #expect(flags & MapFaceInstance.Flags.highlight != 0)
    }

    /// An icon's face is flagged bare, the shader's cue to drop its rim
    /// (#2756); a cover's is not, and a cover replacing the icon clears it.
    @Test func anIconsFaceIsFlaggedBare() {
        var model = MapFacesModel()
        model.upsert(id: "a", coordinate: PlacementFixtures.paris.coordinate, priority: .init(rank: .rest), isLocked: false)
        model.setPicture(cell: 3, isBare: true, for: "a", at: 0)
        let bare = model.records["a"].map { MapFacesModel.instance(of: $0, size: 48).flags } ?? 0
        #expect(bare & MapFaceInstance.Flags.bare != 0)
        model.setPicture(cell: 3, isBare: false, for: "a", at: 0)
        let cover = model.records["a"].map { MapFacesModel.instance(of: $0, size: 48).flags } ?? 0
        #expect(cover & MapFaceInstance.Flags.bare == 0)
    }
}

/// Our tap on the layout model (#2628): the topmost face under the finger,
/// else the nearest within a 44-point target; a dot only when no face is
/// within reach.
struct MapFacesHitTests {
    func slot(_ id: String, _ x: CGFloat, _ y: CGFloat, radius: Double, dot: Bool = false) -> MapFaceSlot {
        MapFaceSlot(id: id, centre: CGPoint(x: x, y: y), radius: radius, isDot: dot, tier: dot ? .dot : .large)
    }

    @Test func theTopmostFaceUnderTheFingerWins() {
        let slots = [slot("top", 100, 100, radius: 24), slot("under", 120, 100, radius: 16)]
        #expect(MapFacesModel.hitTest(CGPoint(x: 110, y: 100), in: slots) == "top")
        #expect(MapFacesModel.hitTest(CGPoint(x: 133, y: 100), in: slots) == "under")
    }

    @Test func aSmallFaceIsReachedWithinAFortyFourPointTarget() {
        let slots = [slot("small", 300, 300, radius: 8)]
        #expect(MapFacesModel.hitTest(CGPoint(x: 300, y: 318), in: slots) == "small")
        #expect(MapFacesModel.hitTest(CGPoint(x: 300, y: 324), in: slots) == nil)
    }

    @Test func aDotTakesTheTapWithinAFortyFourPointTargetUnlessAFaceIsInReach() {
        let dot = slot("dot", 50, 50, radius: 4, dot: true)
        #expect(MapFacesModel.hitTest(CGPoint(x: 50, y: 50), in: [dot]) == "dot")
        #expect(MapFacesModel.hitTest(CGPoint(x: 50, y: 71), in: [dot]) == "dot")
        #expect(MapFacesModel.hitTest(CGPoint(x: 50, y: 74), in: [dot]) == nil)
        // A face beside the dot wins, even nearer the dot.
        let beside = [dot, slot("face", 80, 50, radius: 24)]
        #expect(MapFacesModel.hitTest(CGPoint(x: 58, y: 50), in: beside) == "face")
    }

    @Test func theEmptyMapTakesNoTap() {
        #expect(MapFacesModel.hitTest(CGPoint(x: 500, y: 500), in: [slot("a", 0, 0, radius: 24)]) == nil)
    }
}

/// VoiceOver on the faces (#2628): an element per placed face, framed where
/// it is drawn, and the dots read by area.
struct MapFacesAccessibilityTests {
    func slot(_ id: String, _ x: CGFloat, _ y: CGFloat, radius: Double, dot: Bool = false) -> MapFaceSlot {
        MapFaceSlot(id: id, centre: CGPoint(x: x, y: y), radius: radius, isDot: dot, tier: dot ? .dot : .medium)
    }

    @Test func everyFaceIsAnElementFramedWhereItIsDrawnAndDotsAreReadByArea() {
        let slots = [
            slot("a", 100, 100, radius: 24), slot("b", 200, 150, radius: 16),
            slot("d1", 10, 10, radius: 4, dot: true), slot("d2", 30, 20, radius: 4, dot: true),
            slot("d3", 60, 60, radius: 4, dot: true), slot("d4", 300, 300, radius: 4, dot: true),
        ]
        let items = MapFacesAccessibility.items(slots: slots) { id in ("Photo post \(id)", nil, nil) }
        let faces = items.filter { if case .marker = $0.target { true } else { false } }
        #expect(faces.map(\.label) == ["Photo post a", "Photo post b"])
        #expect(faces.first?.frame == CGRect(x: 76, y: 76, width: 48, height: 48))
        let groups = items.compactMap { item -> [String]? in
            if case .dots(let ids) = item.target { return ids }
            return nil
        }
        #expect(groups == [["d1", "d2", "d3"], ["d4"]])
        #expect(items.contains { $0.label == "3 more posts here" })
        #expect(items.contains { $0.label == "1 more post here" })
        let dotFrames = items.filter { if case .dots = $0.target { true } else { false } }.map(\.frame)
        #expect(dotFrames.allSatisfy { $0.width >= 44 && $0.height >= 44 })
    }

    @Test func aFaceItCannotNameIsNotRead() {
        let items = MapFacesAccessibility.items(slots: [slot("x", 10, 10, radius: 24)]) { _ in nil }
        #expect(items.isEmpty)
    }
}

/// The atlas's cells (#2628): least recently drawn first out, never one a
/// frame in flight still reads.
struct MapFacesCellTableTests {
    @Test func theLeastRecentlyDrawnCellGoesFirst() {
        var table = MapFacesCellTable(capacity: 3)
        #expect(table.allocate("a", frame: 0)?.cell != nil)
        #expect(table.allocate("b", frame: 1)?.cell != nil)
        #expect(table.allocate("c", frame: 2)?.cell != nil)
        if let cell = table.cell(of: "b") { table.touch(cell, frame: 10) }
        if let cell = table.cell(of: "c") { table.touch(cell, frame: 9) }
        let taken = table.allocate("d", frame: 10)
        #expect(taken?.evicted == "a")
        #expect(table.cell(of: "a") == nil)
        // Every cell drawn within the last three frames: none is taken.
        #expect(table.allocate("e", frame: 11) == nil)
    }

    @Test func aReleasedCellIsReused() {
        var table = MapFacesCellTable(capacity: 1)
        let first = table.allocate("a", frame: 0)?.cell
        table.release("a")
        #expect(table.allocate("b", frame: 1)?.cell == first)
        #expect(table.allocate("b", frame: 2)?.evicted == nil)
    }
}

/// The store's markers on the faces (#2628; no switch since #2676).
struct MapFacesFlagTests {
    @Test func aStoreFeatureBecomesAFaceWithItsOrder() {
        let feature = MapboxMarkerFeature.feature(
            id: "m3", coordinate: CLLocationCoordinate2D(latitude: 41.4, longitude: 2.17),
            sortKey: MapboxMarkerFeature.sortKey(isLocked: false, likes: 42)
        )
        let marker = MapFacesScene.marker(from: feature)
        #expect(marker?.id == "m3")
        #expect(marker?.rank == 1_000_042)
        #expect(marker?.coordinate.latitude == 41.4)
    }
}
