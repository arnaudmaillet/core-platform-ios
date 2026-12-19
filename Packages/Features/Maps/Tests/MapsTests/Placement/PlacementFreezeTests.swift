import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The layout held while the app moves the camera (#2863, the owner's device
/// 2026-12-13: every camera move of the app's laid the faces again, so faces
/// came and went and the others shifted): the same faces on the same spots on the
/// map, sliding with it, none larger but the focus; the focus through the
/// lens; the hold lifted only at rest, or by the viewer's own gesture.
@MainActor
struct PlacementFreezeTests {
    private static let scene = PlacementFixtures.Scene.denseCity
    /// The glide of one step: the map slides by this much.
    private static let glide = CGVector(dx: 90, dy: -60)

    private struct Held {
        let index: PlacementIndex
        let camera: PlacementTestCamera
        let layouts: PlacementRoomLayouts
        let freeze: PlacementFreeze
        /// The three it was laid with, the most popular faces first.
        let three: [String]
        /// The three after a step: another face focused, the old focus
        /// second.
        let stepped: [String]
    }

    /// The dense city laid with its first three faces, then held.
    private static func held() throws -> Held {
        let index = PlacementIndex(scene.candidates)
        let camera = scene.camera
        let first = PlacementEngine.layout(camera.snapshot(index))
        let faces = first.entries.filter { $0.tier.isFace }.map(\.id)
        try #require(faces.count > 8)
        let three = Array(faces.prefix(3))
        let layouts = PlacementEngine.layouts(PlacementSnapshot(
            index: index, region: camera.region(), projection: camera.projection, topIDs: three, previous: first
        ))
        let freeze = PlacementFreeze(
            laid: layouts.laid, resting: layouts.resting, camera: Self.camera(camera, moving: false),
            region: camera.region(), shownFor: three
        )
        return Held(
            index: index, camera: camera, layouts: layouts, freeze: freeze, three: three,
            stepped: [faces[6], three[0], three[1]]
        )
    }

    private static func camera(_ camera: PlacementTestCamera, moving: Bool, time: Double = 0) -> PlacementCamera {
        PlacementCamera(zoom: camera.zoom, visible: camera.visible, isGlobe: false, isMoving: moving, time: time)
    }

    /// Each drawn face's centre on the screen through `projection`: its
    /// anchor plus where it was laid (`undisplaced` when the lens moved it).
    private static func centres(
        _ layout: PlacementLayout, index: PlacementIndex, projection: PlacementProjection
    ) -> [String: CGPoint] {
        var centres: [String: CGPoint] = [:]
        for entry in layout.entries {
            guard let slot = index.slot(of: entry.id),
                  let anchor = projection.placed(index.candidates[slot].anchor)?.point else { continue }
            let offset = layout.undisplaced[entry.id] ?? entry.offset
            centres[entry.id] = CGPoint(x: anchor.x + offset.dx, y: anchor.y + offset.dy)
        }
        return centres
    }

    @Test func anAppMoveKeepsTheHeldFacesOnTheirSpotsOnTheMap() throws {
        let held = try Self.held()
        let glided = held.camera.moved(by: Self.glide)
        let moving = Self.camera(glided, moving: true, time: 1)
        #expect(held.freeze.decide(camera: moving, topIDs: held.three) == .hold, "the glide lays nothing")
        #expect(held.freeze.decide(camera: moving, topIDs: held.stepped) == .relens, "a new focus: the lens only")
        let drawn = held.freeze.layout(PlacementSnapshot(
            index: held.index, region: held.freeze.region, projection: glided.projection, topIDs: held.stepped
        ), freeArea: nil)
        let laid = held.layouts.laid
        #expect(Set(drawn.entries.map(\.id)) == Set(laid.entries.map(\.id)), "no face comes or goes")
        // Every face where it was laid on the map: it slid with the map, by
        // exactly the glide (the lens's pushes aside, kept in `undisplaced`).
        let before = Self.centres(laid, index: held.index, projection: held.camera.projection)
        let after = Self.centres(drawn, index: held.index, projection: glided.projection)
        // Spelled out: Xcode 26 cannot type-check the one-line version in time.
        var drift: Double = 0
        for (id, was) in before {
            guard let now = after[id] else { drift = .infinity; break }
            let dx = Double(now.x - was.x) + Double(Self.glide.dx)
            let dy = Double(now.y - was.y) + Double(Self.glide.dy)
            drift = max(drift, hypot(dx, dy))
        }
        #expect(drift < 1e-6, "a face left its spot on the map: \(drift) pt")
        // None larger but the focus, drawn first at its full size.
        let focus = try #require(drawn.entries.first)
        #expect(focus.id == held.stepped[0] && focus.tier == .topFirst, "the focus: \(focus)")
        let laidTiers = Dictionary(uniqueKeysWithValues: laid.entries.map { ($0.id, $0.tier) })
        for entry in drawn.entries.dropFirst() {
            let was = try #require(laidTiers[entry.id])
            #expect(entry.tier.rawValue >= was.rawValue, "\(entry.id) grew from \(was) to \(entry.tier)")
        }
        // The old focus, second now, shrinks in place to its rank's size.
        if laidTiers[held.three[0]] == .topFirst {
            #expect(drawn.entries.first { $0.id == held.three[0] }?.tier == .topSecond)
        }
        // What the pass would have done instead: faces come, go and move.
        let fresh = PlacementEngine.layouts(PlacementSnapshot(
            index: held.index, region: glided.region(), projection: glided.projection, topIDs: held.stepped,
            previous: held.layouts.resting
        ))
        let churn = PlacementFixtures.churn(
            from: held.layouts.shown, to: fresh.shown, index: held.index, inner: held.camera.visible
        )
        #expect(churn.changed > 0, "the scene no longer shows the reshuffle the hold prevents")
    }

    @Test func theHoldLiftsOnlyAtRestOnceItNoLongerCoversTheView() throws {
        let held = try Self.held()
        let screen = PlacementTestCamera.screen
        let far = held.camera.moved(by: CGVector(dx: screen.width * 2, dy: 0))
        #expect(held.freeze.decide(camera: Self.camera(far, moving: true), topIDs: held.three) == .hold,
                "never mid-animation")
        #expect(held.freeze.decide(camera: Self.camera(far, moving: false), topIDs: held.three) == .lift,
                "at rest, two screens away")
        let near = held.camera.moved(by: Self.glide)
        #expect(held.freeze.decide(camera: Self.camera(near, moving: false), topIDs: held.three) == .hold,
                "at rest, a step away: still held")
        let zoomed = held.camera.zoomed(by: 0.5)
        #expect(held.freeze.decide(camera: Self.camera(zoomed, moving: false), topIDs: held.three) == .lift,
                "another zoom")
        var touched = held.freeze
        touched.isTouched = true
        #expect(touched.decide(camera: Self.camera(near, moving: true), topIDs: held.three) == .hold)
        #expect(touched.decide(camera: Self.camera(near, moving: false), topIDs: held.three) == .lift,
                "a held face left the data: laid again at rest")
    }

    @Test func theViewersGestureLiftsTheHoldAndRunsThePassItHeldBack() throws {
        let held = try Self.held()
        let moving = Self.camera(held.camera.moved(by: Self.glide), moving: true, time: 1)
        var hold = PlacementHold()
        hold.hold(placing: false) { held.freeze }
        #expect(hold.isHeld)
        // The step's glide: the schedule asks for a pass (a new three, the
        // screen leaving the region); the hold draws the lens only.
        #expect(hold.step(camera: moving, topIDs: held.stepped, wantsPass: true) == .relens)
        #expect(hold.freeze?.shownFor == held.stepped)
        #expect(hold.step(camera: moving, topIDs: held.stepped, wantsPass: true) == .hold)
        // The next app move keeps the same hold.
        hold.hold(placing: false) { nil }
        #expect(hold.freeze?.laid == held.layouts.laid)
        // The viewer pans, pinches or zooms: the hold lifts, the pass runs
        // at once (their gesture moves the map), then the schedule decides.
        hold.release(lastTopIDs: held.three)
        #expect(!hold.isHeld)
        #expect(hold.step(camera: moving, topIDs: held.stepped, wantsPass: false) == .pass)
        #expect(hold.step(camera: moving, topIDs: held.stepped, wantsPass: true) == .schedule)
    }

    @Test func aHoldAskedForDuringAPassHoldsWhatItLands() throws {
        let held = try Self.held()
        var hold = PlacementHold()
        hold.hold(placing: true) { Issue.record("held before the pass landed"); return nil }
        #expect(!hold.isHeld && hold.waitsForPass)
        hold.passLanded { held.freeze }
        #expect(hold.isHeld && !hold.waitsForPass)
        // A gesture before the pass lands: nothing is held when it does.
        var lifted = PlacementHold()
        lifted.hold(placing: true) { nil }
        lifted.release(lastTopIDs: nil)
        lifted.passLanded { held.freeze }
        #expect(!lifted.isHeld)
    }
}
