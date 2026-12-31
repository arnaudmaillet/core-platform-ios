import CoreLocation
import CoreModels
import Instrumentation
import Testing
import TestSupport
import UIKit
@testable import Maps

/// Level 1 of the load suite (#3128): a long session holds what a short one
/// holds. Counts only; what each row must hold is the issue's table.
@MainActor
@Suite(.serialized)
struct MapHeldObjectsTests {
    /// The counts that differ, as one line a failure can be read from.
    static func changes(_ start: [String: Int], _ now: [String: Int]) -> [String] {
        LiveCensus.changes(from: start, to: now).map { "\($0.name) \($0.was) → \($0.isNow)" }
    }

    /// 500 pans and zooms over ten cities, a clip heard in each, then back to
    /// the first: every table, cell, still and link as it was.
    @Test func fiveHundredMovesOverTenCitiesHoldWhatTheFirstViewHeld() async throws {
        let cities = MapLoadJourney.cities
        let posts = cities.enumerated().flatMap {
            MapLoadRig.field("city\($0.offset)", around: $0.element, zoom: 13, rows: 12, columns: 8)
        }
        let rig = try MapLoadRig(posts: posts, centre: cities[0], zoom: 13)
        rig.look(at: cities[0], zoom: 13)
        #expect(await rig.rest(), "the first city never came to rest")
        let start = rig.heldCounts
        #expect((start["faces.records"] ?? 0) > 20)
        #expect((start["atlas.cells"] ?? 0) > 20)

        let clip = try MapLoadRig.clipFrame()
        var moves = 0
        for city in cities {
            rig.look(at: city, zoom: 13)
            rig.frame()
            for step in 0..<50 {
                if step % 5 == 4 {
                    rig.look(at: city, zoom: [12.2, 11, 14, 13][(step / 5) % 4])
                } else {
                    rig.pan(CGVector(dx: Double((step % 3) - 1) * 160, dy: Double((step % 7) - 3) * 90))
                }
                moves += 1
                rig.frame()
                await Task.yield()
                if step % 10 == 0, let heard = rig.ids.first {
                    rig.scene.setHeard(heard)
                    rig.scene.heardFrame(clip, for: heard)
                }
            }
        }
        #expect(moves == 500)
        rig.scene.setHeard(nil)
        rig.look(at: cities[0], zoom: 13)
        #expect(await rig.rest(), "back on the first city, the map never came to rest")
        // A face that comes back is drawn from its small still (`MapMarkerStills`):
        // of whole pictures the layer holds fewer than at first, never more.
        let whole: Set = ["faces.images", "faces.imageKB"]
        let end = rig.heldCounts
        #expect(Self.changes(start.filter { !whole.contains($0.key) }, end.filter { !whole.contains($0.key) }) == [])
        for key in whole { #expect((end[key] ?? 0) <= (start[key] ?? 0), "\(key)") }
    }

    /// A post that had lost its place (panned out of the layout's region, or
    /// no room) when it left the map goes like any other: nothing of it is
    /// walked by the frames after.
    @Test(arguments: [false, true]) func aPostThatLeavesWithNoPlaceIsLetGo(reducesMotion: Bool) {
        let home = MapLoadJourney.home
        var model = MapFacesModel(reduceMotion: reducesMotion)
        for id in ["placed", "lost", "never"] {
            model.upsert(
                id: id, coordinate: home, priority: PlacementPriority(rank: .rest, score: 1), isLocked: false
            )
        }
        func layout(_ ids: [String]) -> PlacementLayout {
            PlacementLayout(
                entries: ids.map { PlacementEntry(id: $0, tier: .small, offset: .zero) }, region: .world,
                considered: ids.count, groups: [:]
            )
        }
        model.apply(layout(["placed", "lost"]), at: 0)
        model.step(at: 5)
        model.apply(layout(["placed"]), at: 5)
        model.step(at: 10)
        #expect(model.active.isEmpty)
        for id in ["lost", "never", "placed"] { model.remove(id, at: 10) }
        model.step(at: 10.01)
        model.step(at: 15)
        #expect(model.records.keys.sorted() == [], "still walked by every frame")
        #expect(model.drawOrder == [])
    }

    /// One view, forty clips heard one after the other (the reticle passing
    /// over the faces): the frames they froze on are kept for a few faces
    /// only, whatever was heard before. Each is over a megabyte.
    @Test func theFramesHeardFacesFrozeOnAreBounded() async throws {
        let home = MapLoadJourney.home
        let rig = try MapLoadRig(
            posts: MapLoadRig.field("home", around: home, zoom: 13, rows: 8, columns: 4), centre: home, zoom: 13
        )
        rig.look(at: home, zoom: 13)
        #expect(await rig.rest())
        let clip = try MapLoadRig.clipFrame()
        var most = 0
        for heard in rig.ids + rig.ids.prefix(8) {
            rig.scene.setHeard(heard)
            rig.scene.heardFrame(clip, for: heard)
            rig.frame()
            most = max(most, rig.scene.heldCounts["faces.stillKB"] ?? 0)
        }
        #expect(rig.ids.count > 20)
        #expect(most <= 10 * 1_024, "\(most / 1_024) MB of frozen frames")
    }

    /// More faces than the atlas has cells: a still map must not trade cells
    /// for ever, each trade a redraw and an upload.
    @Test func aFullAtlasStopsTradingCellsOnAStillMap() async throws {
        let home = MapLoadJourney.home
        let rig = try MapLoadRig(posts: [], centre: home, zoom: 13)
        rig.addFaces(MapLoadRig.field("x", around: home, zoom: 13, rows: 26, columns: 22, spacing: 40))
        #expect(await rig.rest())
        let atlas = rig.scene.renderer.atlas
        let (evicted, uploaded) = (atlas.evictions, atlas.uploadedCells)
        for _ in 0..<60 { rig.drawOnly() }
        await Task.yield()
        for _ in 0..<60 { rig.drawOnly() }
        #expect(atlas.evictions == evicted && atlas.uploadedCells == uploaded)
    }
}
