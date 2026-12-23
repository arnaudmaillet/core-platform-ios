import CoreGraphics
import CoreLocation
import CoreModels
import DesignSystem
import Testing
import TestSupport
import UIKit
@testable import Maps

/// Level 1 of the load suite (#3128): a still map draws nothing it does not
/// have to. Each frame it asks for is the whole map's, basemap and all.
@MainActor
@Suite(.serialized)
struct MapStillFramesTests {
    private func rig() async throws -> MapLoadRig {
        let home = MapLoadJourney.home
        let rig = try MapLoadRig(
            posts: MapLoadRig.field("home", around: home, zoom: 13, rows: 6, columns: 4), centre: home, zoom: 13
        )
        rig.scene.stillsDecoration = { false }
        rig.look(at: home, zoom: 13)
        #expect(await rig.rest())
        return rig
    }

    /// The pace once nothing moves and the last change's burst has passed.
    private func restingPace(_ rig: MapLoadRig) async -> MapFacesRepaintPace {
        _ = await settle {
            rig.drawOnly()
            return rig.scene.pace != .full
        }
        return rig.scene.pace
    }

    @Test func aStillMapWithNothingHeardAsksForNoFrame() async throws {
        let rig = try await rig()
        #expect(await restingPace(rig) == .none)
        let asked = rig.scene.askedFrames
        for _ in 0..<100 { rig.drawOnly() }
        #expect(rig.scene.askedFrames == asked, "a still map asks for its next frame")
    }

    /// A text, a voice or a track has no moving picture: the clip's 30 frames
    /// a second are for a clip.
    @Test func aHeardPostWithNoClipDoesNotHoldTheClipsPace() async throws {
        let rig = try await rig()
        let heard = try #require(rig.ids.first)
        rig.scene.setHeard(heard)
        #expect(await restingPace(rig) == .none)
        rig.scene.setHaloFace(heard)
        #expect(await restingPace(rig) == .sheets(MapFacesScene.haloPace))
    }

    /// While frames come, their pace; once they stop — paused, stalled, the
    /// clip ended — no longer.
    @Test func theClipsPaceLastsAsLongAsItsFrames() async throws {
        let rig = try await rig()
        let heard = try #require(rig.ids.first)
        let clip = try MapLoadRig.clipFrame()
        rig.scene.setHeard(heard)
        _ = await settle {
            rig.scene.heardFrame(clip, for: heard)
            rig.drawOnly()
            return rig.scene.pace != .full
        }
        #expect(rig.scene.pace == .sheets(MapFacesScene.heardPace))
        #expect(await settle {
            rig.drawOnly()
            return rig.scene.pace == .none
        }, "the map draws at the pace of a clip that stopped")
    }

    /// Untouched for 30 s (`IdleCalm`), the halo's turn rests, and goes on
    /// from there at the next touch: no jump in its colours.
    @Test func theHaloRestsWithTheAppsDecoration() async throws {
        let rig = try await rig()
        let heard = try #require(rig.ids.first)
        rig.scene.setHeard(heard)
        rig.scene.setHaloFace(heard)
        #expect(await restingPace(rig) == .sheets(MapFacesScene.haloPace))
        rig.scene.stillsDecoration = { true }
        #expect(await settle {
            rig.drawOnly()
            return rig.scene.pace == .none
        }, "an untouched map draws for its halo")
        rig.scene.stillsDecoration = { false }
        rig.scene.setNeedsFrame()
        #expect(await restingPace(rig) == .sheets(MapFacesScene.haloPace))
    }

    @Test func theHalosTurnStopsAndGoesOnFromThere() {
        var turn = MapHaloTurn()
        #expect(turn.time(at: 100, rests: false) == 100)
        #expect(turn.time(at: 101, rests: true) == 101)
        #expect(turn.time(at: 160, rests: true) == 101)
        #expect(turn.time(at: 200, rests: false) == 101)
        #expect(turn.time(at: 202, rests: false) == 103)
        #expect(turn.time(at: 210, rests: true) == 111)
        #expect(turn.time(at: 230, rests: false) == 111)
    }

    /// The map is blurred for an icon standing bare on it, for no other face.
    @Test func theMapIsBlurredOnlyUnderABareFace() async throws {
        let rig = try await rig()
        #expect(!rig.drawOnly().instances.isEmpty)
        #expect(!rig.drawOnly().showsBlurredMap, "covers and text bubbles blur the map")
        var list = rig.drawOnly()
        list.instances[0].flags = MapFaceInstance.Flags.bare | MapFaceInstance.Flags.bubble
        #expect(!list.showsBlurredMap)
        list.instances[0].flags = MapFaceInstance.Flags.bare
        #expect(list.showsBlurredMap)
    }

    /// The speaker's target follows the frames the map draws, and has no
    /// clock of its own.
    @Test func theFacesTellEachFrameTheyDraw() async throws {
        let rig = try await rig()
        var told = 0
        rig.scene.onFrame = { told += 1 }
        for _ in 0..<5 { rig.drawOnly() }
        #expect(told == 5)
    }
}
