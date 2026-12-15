import CoreGraphics
import Foundation
import Testing
import CoreStorage
import UIKit
import DesignSystem
@testable import Maps

/// One meaning for the light (#2922): the halo breathes once, then only
/// turns slowly (the owner's device revision, 2026-12-15), fully static under
/// Reduce Motion; rings for what is new since the last visit, in the brand's
/// primary.
@MainActor
struct MapOneLightTests {
    // MARK: The halo

    @Test func theHaloBreathesOnceOnArrivalThenOnlyTurns() {
        #expect(MapFaceHalo.Breath.of(reducesMotion: false) == .once)
        #expect(MapFaceHalo().breath == .once, "the halo's only breath")
        // The one breath: up to full half-way, back to rest.
        #expect(MapFaceHalo.pulse(at: MapFaceHalo.period / 2, breath: .once) > 0.99)
        for beat in [MapFaceHalo.period, MapFaceHalo.period * 1.5, 30, 600] {
            #expect(MapFaceHalo.pulse(at: beat, breath: .once) == 0)
        }
        var halo = MapFaceHalo()
        halo.breath = .once
        for _ in 0..<(60 * 6) { halo.step(heard: true, elapsed: 1.0 / 60) }
        #expect(halo.level < 0.002)
        #expect(!halo.isMoving, "it never breathes again")
        // Its gradient turns slowly again (#2831's ~10–12 s a round), so
        // the halo keeps asking for frames.
        #expect((10...12).contains(MapFaceHalo.turnPeriod))
        #expect(MapFaceHalo.turns(reducesMotion: false))
        #expect(halo.asksFrames(reducesMotion: false))
        let start = MapFaceHalo.axis(at: 0, reducesMotion: false)
        #expect(start == MapFaceHalo.restingAxis)
        let quarter = MapFaceHalo.axis(at: MapFaceHalo.turnPeriod / 4, reducesMotion: false)
        #expect(abs(quarter.x * start.x + quarter.y * start.y) < 0.001, "a quarter of the period, a quarter turn")
        let round = MapFaceHalo.axis(at: MapFaceHalo.turnPeriod, reducesMotion: false)
        #expect(abs(round.x - start.x) < 0.001 && abs(round.y - start.y) < 0.001, "one period, one round")
    }

    @Test func underReduceMotionTheHaloIsFullyStatic() {
        #expect(MapFaceHalo.Breath.of(reducesMotion: true) == MapFaceHalo.Breath.none)
        var halo = MapFaceHalo()
        halo.breath = .none
        for _ in 0..<120 {
            halo.step(heard: true, elapsed: 1.0 / 60)
            #expect(halo.level == 0)
        }
        #expect(!halo.isMoving)
        // No turn either: no frame asked for, the gradient at rest.
        #expect(!MapFaceHalo.turns(reducesMotion: true))
        #expect(!halo.asksFrames(reducesMotion: true))
        for time in [0.0, 2.7, 5.5, 9.1] {
            #expect(MapFaceHalo.axis(at: time, reducesMotion: true) == MapFaceHalo.restingAxis)
        }
    }

    @Test func onlyTheHeardFaceAnimatesItsSheet() {
        #expect(MapFacesScene.sheetFaces(["a", "b", "c"]) == ["a"])
        #expect(MapFacesScene.sheetFaces([]).isEmpty)
    }

    // MARK: The rings

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aPersonWithNothingNewSinceTheLastVisitWearsNoRing() {
        let lastVisit = Self.now.addingTimeInterval(-3_600)
        // Posted before the last visit, never seen: today's rule rings them…
        let old = Self.now.addingTimeInterval(-7_200)
        #expect(MapRowUnseen.hasUnseen(lastActive: old, seenAt: nil))
        // …the MVP's does not.
        #expect(!MapRowUnseen.hasNew(lastActive: old, seenAt: nil, lastVisit: lastVisit))
        #expect(!MapRowUnseen.hasNew(lastActive: nil, seenAt: nil, lastVisit: lastVisit))
    }

    @Test func aPostNewSinceTheLastVisitRingsUntilItsPersonIsSeen() {
        let lastVisit = Self.now.addingTimeInterval(-3_600)
        let new = Self.now.addingTimeInterval(-600)
        #expect(MapRowUnseen.hasNew(lastActive: new, seenAt: nil, lastVisit: lastVisit))
        // Seen before it: still new.
        #expect(MapRowUnseen.hasNew(lastActive: new, seenAt: lastVisit, lastVisit: lastVisit))
        // Watched (the row's landing marks them seen): the ring empties.
        #expect(!MapRowUnseen.hasNew(lastActive: new, seenAt: Self.now, lastVisit: lastVisit))
    }

    @Test func eachVisitIsMeasuredFromTheOneBefore() throws {
        let defaults = try #require(UserDefaults(suiteName: "MapOneLightTests-\(UUID().uuidString)"))
        let store = MapSeenPeopleStore(defaults: defaults, scope: StorageScope())
        let first = store.startVisit(at: Self.now)
        #expect(first == Self.now.addingTimeInterval(-MapRowUnseen.firstVisitWindow))
        let later = Self.now.addingTimeInterval(86_400 * 2)
        #expect(store.startVisit(at: later) == Self.now)
        #expect(store.startVisit(at: later.addingTimeInterval(60)) == later)
    }

    @Test func theRingIsTheBrandsPrimaryNotTheGradient() {
        #expect(MapRowCell.ringColors == [Palette.tint, Palette.tint])
    }
}
