import CoreGraphics
import Testing
@testable import Maps

/// The heard face under a finger (#3249): it grows over its neighbours where
/// it was laid, and none of them moves; with no finger down, they make room.
struct PlacementFloatTests {
    private static func layouts(
        _ scene: PlacementFixtures.Scene, focus: String, floats: Bool, previous: PlacementLayout? = nil
    ) -> PlacementRoomLayouts {
        let camera = scene.camera
        var snapshot = PlacementSnapshot(
            index: PlacementIndex(scene.candidates), region: camera.region(), projection: camera.projection,
            topIDs: [focus], previous: previous
        )
        snapshot.floats = floats
        return PlacementEngine.layouts(snapshot)
    }

    /// Every face of a crowded scene heard in turn: only its size changes.
    @Test(arguments: PlacementFixtures.Scene.allCases)
    func onlyTheHeardFaceChanges(scene: PlacementFixtures.Scene) throws {
        let resting = Self.layouts(scene, focus: "none", floats: false).resting
        for face in resting.entries.filter(\.tier.isFace).prefix(12) {
            let shown = Self.layouts(scene, focus: face.id, floats: true, previous: resting).shown
            #expect(shown.entries.map(\.id) == resting.entries.map(\.id), "\(scene) \(face.id): none left, none came")
            for (was, now) in zip(resting.entries, shown.entries) where was.id != face.id {
                #expect(was == now, "\(scene) \(face.id): \(was.id) moved")
            }
            let heard = try #require(shown.entries.first { $0.id == face.id })
            #expect(heard.tier == .topFirst && heard.offset == face.offset && heard.diameter == nil)
            #expect(shown.groups == resting.groups && shown.undisplaced.isEmpty && shown.tethers.isEmpty)
        }
    }

    /// A post the resting layout hides, drawn till the finger landed only for
    /// its size: it stays drawn.
    @Test func aHiddenPostHeardBeforeTheFingerStaysDrawn() throws {
        let scene = PlacementFixtures.Scene.denseCity
        let resting = Self.layouts(scene, focus: "none", floats: false).resting
        let drawn = Set(resting.entries.filter(\.tier.isFace).map(\.id))
        let hidden = try #require(resting.groups.keys.sorted().compactMap { resting.groups[$0]?.first }
            .first { !drawn.contains($0) })
        let shown = Self.layouts(scene, focus: hidden, floats: true, previous: resting)
        #expect(shown.shown.entries.first { $0.id == hidden }?.tier == .topFirst)
        #expect(shown.resting == resting, "the next pass chains from the same layout")
    }

    /// The finger landing and lifting each lay the faces again, with a face
    /// heard; with none, nothing runs.
    @Test func theFingerLaysTheFacesAgainOnlyWithOneHeard() {
        let camera = PlacementFixtures.Scene.denseCity.camera
        func decide(_ topIDs: [String], from floated: Bool, to floats: Bool) -> PlacementDecision {
            let state = PlacementCamera(
                zoom: camera.zoom, visible: camera.visible, isGlobe: false, isMoving: true, time: 0
            )
            let last = PlacementRun(
                camera: state, region: camera.region(), dataVersion: 1, topIDs: topIDs, floats: floated
            )
            return PlacementSchedule.decide(last: last, camera: state, dataVersion: 1, topIDs: topIDs, floats: floats)
        }
        #expect(decide(["a"], from: false, to: true) == .run(.floatChanged))
        #expect(decide(["a"], from: true, to: false) == .run(.floatChanged))
        #expect(decide(["a"], from: true, to: true) == .reuse)
        #expect(decide([], from: false, to: true) == .reuse)
    }
}
