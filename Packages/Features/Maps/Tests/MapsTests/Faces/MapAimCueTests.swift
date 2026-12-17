import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The aim's cue besides the halo bridge (#2982, the owner's design
/// 2026-12-16/17): the target's quiet pre-halo, up to full exactly when a
/// release now steps; the light impact once per crossing, again only after
/// falling under 85 %; the other satellites dimmed in place; and the two
/// faces wearing their words. Stepped frame by frame, never by a clock.
struct MapAimCueTests {
    static let tuning = MapAimCueTuning.standard
    static let frame = 1.0 / 60

    /// Steps `halo` a frame at a time till `done`, within `budget` frames:
    /// whether it came.
    static func step(
        _ halo: inout MapPreHalo, arriving: Bool = false, budget: Int = 60, until done: (MapPreHalo) -> Bool
    ) -> Bool {
        for _ in 0..<budget {
            halo.step(elapsed: frame, haloArriving: arriving, tuning: tuning)
            if done(halo) { return true }
        }
        return false
    }

    // MARK: - The pre-halo

    /// Aimed, it comes up to its quiet level (pulse 0.5); armed — a release
    /// now steps — it comes up to full (pulse 1) in 0.12 s, and back down
    /// when the finger falls short again.
    @Test func thePreHaloComesUpToFullExactlyWhenAReleaseNowSteps() {
        var halo = MapPreHalo()
        halo.aim("t")
        #expect(Self.step(&halo) { $0.progress == 1 && !$0.isMoving })
        #expect(halo.isShown && halo.level(tuning: Self.tuning) == Self.tuning.preHaloLevel)
        halo.aim("t", armed: true)
        #expect(Self.step(&halo, budget: 1) { _ in true })
        let rising = halo.level(tuning: Self.tuning)
        #expect(rising > Self.tuning.preHaloLevel && rising < 1, "\(rising)")
        var frames = 1
        #expect(Self.step(&halo) { frames += 1; return $0.intensity == 1 })
        #expect(frames <= 8, "\(frames) frames: in 0.12 s")
        #expect(halo.level(tuning: Self.tuning) == 1)
        halo.aim("t", armed: false)
        #expect(Self.step(&halo) { $0.intensity == 0 })
        #expect(halo.level(tuning: Self.tuning) == Self.tuning.preHaloLevel && halo.isShown)
    }

    /// A new target starts quiet, however armed the last was.
    @Test func aNewTargetStartsQuiet() {
        var halo = MapPreHalo()
        halo.aim("t", armed: true)
        #expect(Self.step(&halo) { $0.intensity == 1 && $0.progress == 1 })
        halo.aim("u", armed: true)
        #expect(halo.id == "u" && halo.intensity == 0)
    }

    /// At a commit it stays on its face while the halo heads there, then
    /// fades; on a cancel it fades at once.
    @Test func atACommitItWaitsForTheHaloThenGives() {
        var held = MapPreHalo()
        held.aim("t")
        #expect(Self.step(&held) { $0.progress == 1 })
        held.release(commits: true)
        #expect(!Self.step(&held, arriving: true, budget: 30) { $0.progress < 1 }, "held while the halo heads there")
        #expect(Self.step(&held) { $0.id == nil }, "then gone")
        var cancelled = MapPreHalo()
        cancelled.aim("t")
        #expect(Self.step(&cancelled) { $0.progress == 1 })
        cancelled.release(commits: false)
        #expect(Self.step(&cancelled, budget: 1) { $0.progress < 1 })
        #expect(Self.step(&cancelled) { !$0.isShown })
    }

    // MARK: - The light impact

    /// How far a release is from stepping: 1 exactly when it would step
    /// (the 120 pt reach, the slide projected 0.2 s with its speed), never
    /// 1 below it.
    @Test func theCommitProgressIsOneExactlyWhenAReleaseNowSteps() {
        for (distance, speed) in [(CGFloat(120), CGFloat(0)), (100, 100), (60, 300), (200, 0)] {
            #expect(MapStepScrub.commits(distance: distance, speed: speed))
            #expect(MapStepScrub.commitProgress(distance: distance, speed: speed) == 1, "\(distance), \(speed)")
        }
        for (distance, speed) in [(CGFloat(119.99), CGFloat(0)), (100, 99), (18, 0)] {
            #expect(!MapStepScrub.commits(distance: distance, speed: speed))
            #expect(MapStepScrub.commitProgress(distance: distance, speed: speed) < 1, "\(distance), \(speed)")
        }
        #expect(MapStepScrub.commitProgress(distance: 18, speed: 0) == 0)
        #expect(abs(MapStepScrub.commitProgress(distance: 69, speed: 0) - 0.5) < 1e-9)
    }

    /// One impact per crossing: again only after falling under 85 % of the
    /// way to it.
    @Test func theImpactPlaysOncePerCrossingAndRearmsUnder85Percent() {
        var arming = MapScrubArming()
        let crossings = [0.5, 1, 1, 0.9, 1, 0.86, 1, 0.84, 0.95, 1, 1].map { arming.update($0) }
        #expect(crossings == [false, true, false, false, false, false, false, false, false, true, false])
        #expect(MapStepScrub.rearmBelow == 0.85)
    }

    // MARK: - The other satellites

    /// A target aimed, the heard face's other satellites dim to 70 % in
    /// place; released, they come back.
    @Test func theOtherSatellitesDimTo70PercentAndComeBack() {
        let tuning = Self.tuning
        var dim = MapAimDim()
        dim.dim(["a", "b"])
        for _ in 0..<60 where dim.isMoving { dim.step(elapsed: Self.frame, tuning: tuning) }
        #expect(dim.ids == ["a", "b"] && abs(dim.alpha(tuning: tuning) - 0.7) < 1e-9)
        dim.dim(nil)
        for _ in 0..<60 where dim.share > 0 { dim.step(elapsed: Self.frame, tuning: tuning) }
        #expect(dim.alpha(tuning: tuning) == 1 && dim.ids.isEmpty)
    }
}

/// The faces wearing their words (#2982, r26, the owner's device recording
/// 2026-12-17: the heard wide tile drawn empty while the aimed text target
/// wore its words): two slots, the faces grown furthest toward their tiles,
/// the heard face first on a tie, then by id — never a dictionary's order.
struct MapTextTileWearersTests {
    /// The heard tile and the aimed text target, both fully grown: both wear
    /// their words — one slot left one of them empty.
    @Test func theHeardTileAndTheAimedTextTargetBothWearTheirWords() {
        let both = MapFacesTextTiles.wearers(growths: ["target": 1, "heard": 1], heard: "heard")
        #expect(both == ["heard", "target"])
        #expect(MapFacesTextTiles.slots == 2)
    }

    /// The furthest grown first; a tie, the heard face, then the id; none
    /// at 0; two at most.
    @Test func theFurthestGrownWearThemInADeterministicOrder() {
        let growths: [String: Double] = ["c": 0.4, "b": 1, "a": 1, "d": 0, "e": 0.9]
        #expect(MapFacesTextTiles.wearers(growths: growths, heard: nil) == ["a", "b"])
        #expect(MapFacesTextTiles.wearers(growths: growths, heard: "b") == ["b", "a"])
        #expect(MapFacesTextTiles.wearers(growths: ["c": 0.4, "d": 0], heard: "d") == ["c"])
        #expect(MapFacesTextTiles.wearers(growths: [:], heard: "d").isEmpty)
    }
}
