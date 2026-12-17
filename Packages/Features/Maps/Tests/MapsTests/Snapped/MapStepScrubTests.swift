import CoreGraphics
import DesignSystem
import Foundation
import Testing
@testable import Maps

/// The swipe scrubs the step (#2931): the heard face shrinks and
/// the target grows with the slide, through a critically damped follow, from
/// 18 pt up to the 120 pt reach and a little past it on a rubber band; a tick
/// crossing the reach; released, the step commits at the reach or projected
/// past it with its speed, else a fixed rewind; every face the step changes
/// morphs toward its size, shape and place after it, baked into its springs
/// on commit; an 18° hysteresis on the aim; a light tick at each new target
/// (#2832's, always on since #2945).
@MainActor
struct MapStepScrubTests {
    // MARK: The maths

    /// Nothing under the start (18 pt), halfway between it and the reach,
    /// all of it at the reach (120 pt), never more.
    @Test func progressRunsFromTheStartToTheReach() {
        let start = MapStepScrub.start
        let reach = MapStepScrub.reach
        #expect(start == 18 && reach == 120)
        #expect(MapStepScrub.progress(distance: 0) == 0)
        #expect(MapStepScrub.progress(distance: start - 1) == 0)
        #expect(MapStepScrub.progress(distance: start) == 0)
        #expect(abs(MapStepScrub.progress(distance: (start + reach) / 2) - 0.5) < 1e-9)
        #expect(MapStepScrub.progress(distance: reach) == 1)
        #expect(MapStepScrub.progress(distance: reach * 3) == 1)
    }

    /// What the faces follow is the progress up to the reach, then a rubber
    /// band: still growing, never past `1 + overshoot`.
    @Test func pastTheReachTheRubberBandStaysWithinTheOvershoot() {
        let reach = MapStepScrub.reach
        for distance in stride(from: CGFloat(0), through: reach, by: 10) {
            #expect(MapStepScrub.shownProgress(distance: distance) == MapStepScrub.progress(distance: distance))
        }
        let beyond = [reach + 1, reach * 1.5, reach * 3, reach * 100, 1e6].map {
            MapStepScrub.shownProgress(distance: $0)
        }
        #expect(beyond == beyond.sorted() && beyond.allSatisfy { $0 > 1 })
        #expect(beyond.allSatisfy { $0 <= 1 + MapStepScrub.overshoot })
        #expect(MapStepScrub.overshoot == 0.08)
        // The target's size follows the band, never past it.
        #expect(abs(MapStepScrub.grown(own: 40, heard: 120, progress: 5) - (120 + 80 * 0.08)) < 1e-9)
    }

    /// A release commits at the reach, or projected past it with its speed
    /// over 0.2 s, as iOS decides: a slow short release rewinds, a quick
    /// short flick commits.
    @Test func aReleaseCommitsAtTheReachOrProjectedPastIt() {
        #expect(!MapStepScrub.commits(distance: 60, speed: 50), "slow and short: 60 + 10 pt")
        #expect(!MapStepScrub.commits(distance: 119, speed: 0))
        #expect(MapStepScrub.commits(distance: 120, speed: 0), "at the reach")
        #expect(MapStepScrub.commits(distance: 200, speed: 0), "past it")
        #expect(MapStepScrub.commits(distance: 40, speed: 900), "a quick short flick: 40 + 180 pt")
        #expect(MapStepScrub.commits(distance: 100, speed: 100), "projected exactly onto it")
        #expect(!MapStepScrub.commits(distance: 100, speed: 99))
    }

    /// The faces follow the finger through a critically damped spring: they
    /// catch up with a jump of the finger without ever passing it, and a
    /// stalled frame never snaps them there.
    @Test func theFollowConvergesWithoutOvershoot() {
        var value = 0.0
        var velocity = 0.0
        var path: [Double] = []
        for _ in 0..<60 {
            (value, velocity) = MapStepScrub.follow(value: value, velocity: velocity, goal: 1, dt: 1.0 / 60)
            path.append(value)
        }
        #expect(path == path.sorted(), "never turns back")
        #expect(path.allSatisfy { $0 <= 1 }, "never past the finger")
        #expect(abs(value - 1) < 0.001 && abs(velocity) < 0.01, "there within a second")
        #expect(path[5] > 0.5, "a response of 0.16 s: more than halfway in 0.1 s")
        // And back down, from rest at 1 toward 0: never under it.
        var down = (1.0, 0.0)
        for _ in 0..<60 {
            down = MapStepScrub.follow(value: down.0, velocity: down.1, goal: 0, dt: 1.0 / 60)
            #expect(down.0 >= 0)
        }
        // A frame 5 s late moves it at most 0.1 s's worth.
        let stalled = MapStepScrub.follow(value: 0, velocity: 0, goal: 1, dt: 5)
        let tenth = MapStepScrub.follow(value: 0, velocity: 0, goal: 1, dt: 0.1)
        #expect(stalled.0 == tenth.0 && stalled.0 < 0.95)
        #expect(MapStepScrub.follow(value: 0.3, velocity: 0, goal: 1, dt: 0) == (0.3, 0))
    }

    /// The target grows from its own size toward the heard size; the heard
    /// face shrinks toward its rank's, never under it — and neither turns.
    @Test func theTargetGrowsAndTheHeardFaceShrinksNeverPastTheirSizes() {
        #expect(MapStepScrub.grown(own: 40, heard: 120, progress: 0) == 40)
        #expect(MapStepScrub.grown(own: 40, heard: 120, progress: 0.5) == 80)
        #expect(MapStepScrub.grown(own: 40, heard: 120, progress: 1) == 120)
        #expect(MapStepScrub.grown(own: 40, heard: 120, progress: -1) == 40)
        #expect(MapStepScrub.grown(own: 130, heard: 120, progress: 1) == 130, "a target never shrinks")
        #expect(MapStepScrub.shrunk(heard: 120, rank: 80, progress: 0.5) == 100)
        #expect(MapStepScrub.shrunk(heard: 120, rank: 80, progress: 1) == 80)
        #expect(MapStepScrub.shrunk(heard: 120, rank: 160, progress: 1) == 120, "the heard face never grows")
    }

    /// Released short: back in a fixed ~250 ms ease, whatever the finger.
    @Test func theRewindIsAFixedQuarterSecondEase() throws {
        #expect(MapStepScrub.rewindDuration == 0.25)
        #expect(MapStepScrub.rewound(from: 100, to: 40, elapsed: 0) == 100)
        let half = try #require(MapStepScrub.rewound(from: 100, to: 40, elapsed: 0.125))
        #expect(abs(half - 70) < 0.001, "eased in and out: halfway at half time")
        #expect(MapStepScrub.rewound(from: 100, to: 40, elapsed: 0.25) == nil)
    }

    @Test func theEdgeThumbnailGrowsFrom20To24Points() {
        #expect(MapStepScrub.edgeThumbSide(progress: 0) == 20)
        #expect(MapStepScrub.edgeThumbSide(progress: 0.5) == 22)
        #expect(MapStepScrub.edgeThumbSide(progress: 1.5) == 24)
    }

    /// One tick crossing the reach, none crossing back under it; armed
    /// again only well under it, so a finger resting on it never buzzes.
    @Test func crossingTheReachTicksOnce() {
        var arming = MapScrubArming()
        // Under, crossing, held, back under (none), near it again (not
        // armed), well under, crossing again (armed below 85 %).
        let ticks = [0.5, 1, 1, 0.95, 1, 0.5, 1].map { arming.update($0) }
        #expect(ticks == [false, true, false, false, false, false, true])
    }

    /// The aim stays on its face till the finger has turned 18° from where
    /// that face last won.
    @Test func theAimSwitchesFacesOnlyPastEighteenDegrees() {
        func way(_ degrees: Double) -> CGVector {
            CGVector(dx: cos(degrees * .pi / 180), dy: sin(degrees * .pi / 180))
        }
        #expect(MapStepScrub.hysteresis == 18)
        var latch = MapAimLatch()
        #expect(latch.update(best: "a", direction: way(0), latchedHolds: false) == "a")
        #expect(latch.update(best: "a", direction: way(3), latchedHolds: true) == "a")
        #expect(latch.update(best: "b", direction: way(14), latchedHolds: true) == "a", "11° past a's last win")
        #expect(latch.update(best: "b", direction: way(22), latchedHolds: true) == "b", "19° past")
        #expect(latch.update(best: "a", direction: way(12), latchedHolds: true) == "b", "back 10°: no flicker")
        #expect(latch.update(best: "a", direction: way(2), latchedHolds: true) == "a")
        #expect(latch.update(best: "d", direction: way(4), latchedHolds: false) == "d", "c left the cones")
    }

    // MARK: The faces

    /// Steps `scrub` frame by frame (60 a second) from `from` to `to`.
    private static func run(_ scrub: inout MapFacesScrub, from: Double, to: Double) {
        var now = from
        while now < to - 1e-9 {
            now = min(now + 1.0 / 60, to)
            scrub.step(at: now)
        }
    }

    /// The faces named follow the finger through the spring, from where
    /// they are drawn; a face the aim leaves rewinds from where it is, its
    /// shape with it; released short, every face rewinds and the lift goes.
    @Test func theFacesFollowThroughTheSpringAndRewind() throws {
        var scrub = MapFacesScrub()
        let bases = ["heard": 120.0, "a": 40.0, "b": 50.0, "neighbour": 60.0]
        let base: (String) -> Double? = { bases[$0] }
        scrub.follow(["heard": 80, "a": 120], progress: 0.5, lifted: "a", at: 0, base: base)
        // Joining, each starts at its own size: the finger's jump is the
        // spring's to catch up with, never a face's.
        #expect(scrub.diameter(of: "heard", base: 120, at: 0) == 120)
        #expect(scrub.diameter(of: "a", base: 40, at: 0) == 40)
        #expect(scrub.diameter(of: "neighbour", base: 60, at: 0) == nil, "a face not named is its own")
        #expect(scrub.liftedID == "a" && scrub.isMoving)
        Self.run(&scrub, from: 0, to: 1)
        let heard = try #require(scrub.diameter(of: "heard", base: 120, at: 1))
        let grown = try #require(scrub.diameter(of: "a", base: 40, at: 1))
        #expect(abs(heard - 100) < 0.01 && abs(grown - 80) < 0.01, "caught up with the finger")
        #expect(!scrub.isMoving, "at rest with the finger")
        // The aim moves to b: a rewinds from 80, its shape from halfway.
        scrub.follow(["heard": 80, "b": 120], progress: 0.5, lifted: "b", at: 1, base: base)
        guard case .rewinding(let from, let start, let weight) = scrub.phases["a"] else {
            Issue.record("a rewinds")
            return
        }
        #expect(abs(from - 80) < 0.01 && start == 1 && abs(weight - 0.5) < 0.001)
        #expect(scrub.diameter(of: "b", base: 50, at: 1) == 50, "b starts from its own size")
        #expect(scrub.isMoving)
        Self.run(&scrub, from: 1, to: 1.3)
        #expect(scrub.phases["a"] == nil, "rewound after 250 ms")
        // Released short: each rewinds from where it is drawn; the lift goes.
        let drawnB = try #require(scrub.diameter(of: "b", base: 50, at: 1.3))
        scrub.release(at: 1.3, base: base)
        guard case .rewinding(let fromB, 1.3, _) = scrub.phases["b"],
              case .rewinding = scrub.phases["heard"] else {
            Issue.record("both rewind")
            return
        }
        #expect(fromB == drawnB && scrub.liftedID == nil)
        Self.run(&scrub, from: 1.3, to: 1.6)
        #expect(!scrub.isActive)
    }

    /// ⚠️ THE OWNER'S RECORDING (#2948, 2026-12-15, record 3): the finger
    /// turned mid-slide and the face the aim turned to popped to the slide's
    /// size in a frame. Two causes: a face joining far behind the finger
    /// sprang to it on the finger's own 0.16 s follow (90 % in 0.1 s), and
    /// the follow's clock ran from the last frame drawn — none while the
    /// finger rests at the turn — so the first frame after it integrated up
    /// to 0.1 s at once. The face the aim turns to now grows into the slide,
    /// a few points a frame, and gets there all the same.
    @Test func aFaceTheAimTurnsToMidSlideGrowsIntoTheSlideAndNeverPops() throws {
        var scrub = MapFacesScrub()
        let bases = ["heard": 120.0, "a": 40.0, "b": 40.0]
        let base: (String) -> Double? = { bases[$0] }
        var now = 0.0
        // The slide toward a, out to 0.8 of the step.
        while now < 0.5 {
            now += 1.0 / 60
            scrub.follow(["heard": 80, "a": 120], progress: min(0.8, now * 2.5), lifted: "a", at: now, base: base)
            scrub.step(at: now)
        }
        // The finger rests at the turn (no frame asked for), then the aim
        // turns to b at the same distance.
        now += 0.2
        scrub.follow(["heard": 80, "b": 120], progress: 0.8, lifted: "b", at: now, base: base)
        var last = try #require(scrub.diameter(of: "b", base: 40, at: now))
        #expect(last == 40, "b starts from its own size")
        var steps: [Double] = []
        for _ in 0..<60 {
            now += 1.0 / 60
            scrub.follow(["heard": 80, "b": 120], progress: 0.8, lifted: "b", at: now, base: base)
            scrub.step(at: now)
            let size = try #require(scrub.diameter(of: "b", base: 40, at: now))
            steps.append(size - last)
            last = size
        }
        let span = 120.0 - 40
        #expect(steps.allSatisfy { $0 <= 0.1 * span }, "a few points a frame, never a pop: \(steps.map { Int($0) })")
        #expect(steps.allSatisfy { $0 >= -0.01 }, "it only grows toward the slide")
        #expect(abs(last - (40 + span * 0.8)) < 0.5, "at the slide's size within a second")
    }

    /// A face that followed the slide toward another size — a neighbour
    /// making room — and becomes the target grows on from where it is
    /// drawn, never from its progress toward the other size (measured on the
    /// simulator, #2948: 48 → 72 pt in one frame).
    @Test func aNeighbourThatBecomesTheTargetGrowsOnFromWhereItIsDrawn() throws {
        var scrub = MapFacesScrub()
        let bases = ["heard": 120.0, "a": 40.0, "n": 40.0]
        let base: (String) -> Double? = { bases[$0] }
        scrub.follow(["heard": 80, "a": 120, "n": 30], progress: 0.8, lifted: "a", at: 0, base: base)
        Self.run(&scrub, from: 0, to: 1)
        let room = try #require(scrub.diameter(of: "n", base: 40, at: 1))
        #expect(abs(room - 32) < 0.1, "making room: 40 → 30 by 0.8")
        scrub.follow(["heard": 80, "n": 120], progress: 0.8, lifted: "n", at: 1, base: base)
        var last = try #require(scrub.diameter(of: "n", base: 40, at: 1))
        #expect(abs(last - room) < 0.01, "from where it is drawn")
        var now = 1.0
        var steps: [Double] = []
        for _ in 0..<60 {
            now += 1.0 / 60
            scrub.step(at: now)
            let size = try #require(scrub.diameter(of: "n", base: 40, at: now))
            steps.append(size - last)
            last = size
        }
        #expect(steps.allSatisfy { abs($0) <= 0.1 * 80 }, "a few points a frame: \(steps.map { Int($0) })")
        #expect(abs(last - (40 + 80 * 0.8)) < 0.5, "at the slide's size within a second")
    }

    /// A finger that rests mid-slide (no frame drawn meanwhile) then moves
    /// on: the faces take the first frame after it as one frame, never as
    /// the time it rested.
    @Test func aFingerThatRestsThenMovesOnNeverJumpsTheFacesInOneFrame() throws {
        var scrub = MapFacesScrub()
        let base: (String) -> Double? = { _ in 40 }
        scrub.follow(["a": 120], progress: 0.5, lifted: "a", at: 0, base: base)
        Self.run(&scrub, from: 0, to: 1)
        let rested = try #require(scrub.diameter(of: "a", base: 40, at: 1))
        #expect(abs(rested - 80) < 0.01)
        scrub.follow(["a": 120], progress: 0.6, lifted: "a", at: 1.4, base: base)
        scrub.step(at: 1.4 + 1.0 / 60)
        let next = try #require(scrub.diameter(of: "a", base: 40, at: 1.4 + 1.0 / 60))
        #expect(next - rested < 0.03 * 80, "one frame's worth of the follow: \(next - rested) pt")
        #expect(next > rested)
    }

    /// The shape and place morph's weight is the size's own progress while
    /// following, held to 0…1 (the rubber band grows the size only); a
    /// rewind brings it back to 0 over the fixed rewind; a face not
    /// scrubbed has none.
    @Test func theMorphsWeightFollowsTheSizeAndDecaysOnARewind() throws {
        var scrub = MapFacesScrub()
        let base: (String) -> Double? = { _ in 40 }
        #expect(scrub.shapeWeight(of: "a", at: 0) == nil)
        scrub.follow(["a": 120], progress: 1 + MapStepScrub.overshoot, lifted: "a", at: 0, base: base)
        #expect(scrub.shapeWeight(of: "a", at: 0) == 0)
        Self.run(&scrub, from: 0, to: 0.05)
        let early = try #require(scrub.shapeWeight(of: "a", at: 0.05))
        #expect(early > 0 && early < 1)
        Self.run(&scrub, from: 0.05, to: 1)
        let grown = try #require(scrub.diameter(of: "a", base: 40, at: 1))
        #expect(scrub.shapeWeight(of: "a", at: 1) == 1, "never past its final shape")
        #expect(grown > 120 && grown <= 120 + 80 * MapStepScrub.overshoot, "the size rides the band")
        scrub.release(at: 1, base: base)
        #expect(scrub.shapeWeight(of: "a", at: 1) == 1)
        let half = try #require(scrub.shapeWeight(of: "a", at: 1.125))
        #expect(abs(half - 0.5) < 0.001, "halfway back at half the rewind")
        let weights = stride(from: 1.0, to: 1.25, by: 0.025).compactMap { scrub.shapeWeight(of: "a", at: $0) }
        #expect(weights == weights.sorted(by: >), "only ever back")
        #expect(scrub.shapeWeight(of: "a", at: 1.25) == nil, "its own shape again")
    }

    /// The shape morph mixes the aspect through its logarithm — 4:5 and
    /// 5:4 are as far from the square — and the corner straight.
    @Test func theShapeMixesTheAspectInLogarithm() {
        let tall = MapFaceVisualShape(aspect: 0.8, corner: 0.2)
        let wide = MapFaceVisualShape(aspect: 1.25, corner: 0.6)
        #expect(MapFaceVisualShape.mix(tall, wide, weight: 0) == tall)
        #expect(MapFaceVisualShape.mix(tall, wide, weight: 1).isNear(wide))
        #expect(MapFaceVisualShape.mix(tall, wide, weight: -1) == tall)
        #expect(MapFaceVisualShape.mix(tall, wide, weight: 3).isNear(wide))
        let middle = MapFaceVisualShape.mix(tall, wide, weight: 0.5)
        #expect(abs(middle.aspect - 1) < 1e-9, "the square halfway between 4:5 and 5:4")
        #expect(abs(middle.corner - 0.4) < 1e-9)
        let square = MapFaceVisualShape(aspect: 1, corner: 1)
        let toTall = MapFaceVisualShape.mix(square, tall, weight: 0.5).aspect
        let toWide = MapFaceVisualShape.mix(square, wide, weight: 0.5).aspect
        #expect(abs(log(toTall) + log(toWide)) < 1e-9, "symmetric about the square")
    }

    /// A model whose faces rest in their layout around Paris.
    private static func restingModel() -> MapFacesModel {
        let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 13)
        let candidates = PlacementFixtures.field(count: 40, centre: PlacementFixtures.paris, spread: 6_000, seed: 2931)
        var model = MapFacesModel()
        for (number, candidate) in candidates.enumerated() {
            model.upsert(
                id: candidate.id, coordinate: candidate.anchor.coordinate, priority: candidate.priority,
                isLocked: false
            )
            model.setPicture(cell: UInt32(number), for: candidate.id, at: 0)
        }
        model.apply(PlacementEngine.layout(camera.snapshot(PlacementIndex(candidates))), at: 0)
        model.step(at: 4)
        return model
    }

    private static func near(_ lhs: MapFaceMotion.Sample, _ rhs: MapFaceMotion.Sample) -> Bool {
        let pairs = [(lhs.dx, rhs.dx), (lhs.dy, rhs.dy), (lhs.scale, rhs.scale), (lhs.opacity, rhs.opacity),
                     (lhs.dot, rhs.dot), (lhs.corner, rhs.corner), (lhs.aspect, rhs.aspect)]
        return pairs.allSatisfy { abs($0.0 - $0.1) < 1e-6 }
    }

    /// What a face draws is its springs' sample under the scrub's shape and
    /// offset; none set, the sample itself.
    @Test func aFaceDrawsItsSpringsUnderTheScrubsShapeAndOffset() throws {
        var model = Self.restingModel()
        let id = try #require(model.records.values.first { $0.current.scale > 0 && $0.tier != nil }?.id)
        let own = try #require(model.records[id]?.current)
        #expect(model.records[id]?.drawn == own)
        model.setVisualShape(MapFaceVisualShape(aspect: 0.8, corner: 0.3), of: id)
        model.setVisualOffset(CGVector(dx: 12, dy: -7), of: id)
        let drawn = try #require(model.records[id]?.drawn)
        #expect(drawn.aspect == 0.8 && drawn.corner == 0.3)
        #expect(drawn.dx == own.dx + 12 && drawn.dy == own.dy - 7)
        #expect(drawn.scale == own.scale && drawn.opacity == own.opacity, "the size is the visual scale's")
    }

    /// The committed step: the face's springs take over from what it draws
    /// — size, shape and place — and the visual layers go, so nothing jumps
    /// as the layout after the step springs on from there.
    @Test func bakingHandsWhatAFaceDrawsToItsSprings() throws {
        var model = Self.restingModel()
        let id = try #require(model.records.values.first { $0.current.scale > 0 && $0.tier != nil }?.id)
        model.setVisualScale(1.4, of: id)
        model.setVisualShape(MapFaceVisualShape(aspect: 0.8, corner: 0.3), of: id)
        model.setVisualOffset(CGVector(dx: 12, dy: -7), of: id)
        var shown = try #require(model.records[id]?.drawn)
        shown.scale *= 1.4
        #expect(!model.active.contains(id))
        model.bakeVisual(of: id, at: 5)
        let record = try #require(model.records[id])
        #expect(Self.near(record.current, shown), "its springs at what it drew")
        #expect(record.visualScale == 1 && record.visualShape == nil && record.visualOffset == .zero)
        #expect(Self.near(record.drawn, shown), "drawn the same, without the layers")
        #expect(model.active.contains(id), "its springs move on from there")
        model.bakeVisual(of: "nobody", at: 5)
        #expect(model.records["nobody"] == nil, "an unknown face is left alone")
    }

    // MARK: The navigator

    private final class Host: MapSnappedNavHost {
        var candidates: [MapSnappedPick.Candidate] = []
        var offscreen: [MapSnappedPick.Candidate] = []
        var snappedViewSide: CGFloat = 800
        var snappedFocusSpot = CGPoint(x: 200, y: 300)
        var snappedDefaultFocus: String?
        var snappedZoom = 14.0
        private(set) var glides: [String] = []
        private(set) var scrubs: [MapSnappedScrub?] = []
        private(set) var ends: [Bool] = []
        func snappedCandidates() -> [MapSnappedPick.Candidate] { candidates }
        func snappedOffscreenCandidates() -> [MapSnappedPick.Candidate] { offscreen }
        func snappedChanged() {}
        func snappedGlide(to target: MapSnappedPick.Candidate) { glides.append(target.id) }
        func snappedReachField(_ direction: CGVector) -> MapSnappedReach.Field? { nil }
        func snappedFetch(_ viewport: MapViewport, done: @escaping @MainActor ([MapSnappedReach.Post]) -> Void) {
            done([])
        }
        func snappedIsOnScreen(_ post: MapSnappedReach.Post) -> Bool { false }
        func snappedFaceID(of post: MapSnappedReach.Post) -> String? { nil }
        func snappedScreenPoint(of post: MapSnappedReach.Post) -> CGPoint? { nil }
        func snappedRebound(_ direction: CGVector) {}
        func snappedPanBegan() {}
        func snappedPan(by delta: CGVector) {}
        func snappedPanEnded(velocity: CGVector) {}
        func snappedScrub(_ scrub: MapSnappedScrub?) { scrubs.append(scrub) }
        func snappedScrubEnded(commits: Bool) { ends.append(commits) }
    }

    private static func candidate(_ id: String, _ x: CGFloat, _ y: CGFloat) -> MapSnappedPick.Candidate {
        MapSnappedPick.Candidate(id: id, centre: CGPoint(x: x, y: y))
    }

    /// The focus at (200, 300); "below" straight down, "beside" 30° off it.
    private func scene() -> (Host, MapSnappedNavigator, haptics: () -> [Haptic]) {
        let host = Host()
        host.candidates = [Self.candidate("focus", 200, 300), Self.candidate("below", 200, 500),
                           Self.candidate("beside", 315, 500)]
        host.snappedDefaultFocus = "focus"
        let nav = MapSnappedNavigator(host: host)
        var haptics: [Haptic] = []
        nav.playHaptic = { haptics.append($0) }
        nav.after = { _, _ in }
        return (host, nav, { haptics })
    }

    /// A slow slide toward the face below (the swipe points the way,
    /// #2982): nothing under 18 pt; then the target grows with the finger,
    /// all of it at the 120 pt reach and a little past it on the band, a
    /// light tick as the target first shows and a light impact once a
    /// release now steps, crossing the reach (#2982: the pre-halo comes up
    /// to full with it); released past it the step lands on the face that
    /// grew.
    @Test func aSlowSlideScrubsTicksAtTheReachAndLandsOnTheFaceThatGrew() throws {
        let (host, nav, haptics) = scene()
        nav.scrub(translation: CGVector(dx: 0, dy: 12), speed: 0)
        #expect(host.scrubs.last == .some(nil), "under 18 pt nothing is aimed")
        var progresses: [Double] = []
        for distance in stride(from: 24.0, through: 144, by: 24) {
            nav.scrub(translation: CGVector(dx: 0, dy: distance), speed: 60)
            let shown = try #require(host.scrubs.last ?? nil)
            #expect(shown.target.id == "below" && shown.onScreen)
            progresses.append(shown.progress)
        }
        #expect(progresses == progresses.sorted())
        #expect(abs(progresses[0] - 6.0 / 102) < 1e-9 && progresses[4] == 1)
        #expect(progresses[5] > 1 && progresses[5] <= 1 + MapStepScrub.overshoot, "the band past the reach")
        #expect(haptics() == [.tick, .step], "the target's tick, then a release now steps: one crossing the reach")
        nav.fingerLifted(translation: CGVector(dx: 0, dy: 144), speed: 60)
        #expect(host.ends == [true])
        #expect(nav.focusedID == "below" && host.glides == ["below"])
    }

    /// The target's pre-halo comes up to full exactly when a release now
    /// steps (#2982): the scrub says so (`armed`) from the reach, or before
    /// it when the slide's speed projects it past.
    @Test func theScrubIsArmedExactlyWhenAReleaseNowSteps() throws {
        let (host, nav, _) = scene()
        let slides: [(distance: CGFloat, speed: CGFloat, armed: Bool)] = [
            (60, 0, false), (119, 0, false), (120, 0, true), (100, 100, true), (100, 99, false),
        ]
        for slide in slides {
            nav.scrub(translation: CGVector(dx: 0, dy: slide.distance), speed: slide.speed)
            let shown = try #require(host.scrubs.last ?? nil)
            #expect(shown.target.id == "below" && shown.armed == slide.armed, "\(slide)")
        }
    }

    /// Released short and slow — even past the old 40 pt step — both faces
    /// rewind, nothing steps.
    @Test func aShortSlowReleaseRewindsAndStaysPut() {
        let (host, nav, _) = scene()
        nav.scrub(translation: CGVector(dx: 0, dy: 60), speed: 50)
        #expect((host.scrubs.last ?? nil)?.target.id == "below")
        nav.fingerLifted(translation: CGVector(dx: 0, dy: 60), speed: 50)
        #expect(host.ends == [false])
        #expect(nav.focusedID == "focus" && host.glides.isEmpty)
    }

    /// A short quick flick steps, its release projected past the reach; one
    /// too quick to have shown a face steps as before (`isStep`).
    @Test func aShortFastFlickSteps() {
        let (host, nav, _) = scene()
        nav.scrub(translation: CGVector(dx: 0, dy: 24), speed: 900)
        nav.fingerLifted(translation: CGVector(dx: 0, dy: 40), speed: 900)
        #expect(host.ends == [true] && nav.focusedID == "below")
        // Too quick to have shown a face at all: it still steps.
        let (other, flick, _) = scene()
        flick.fingerLifted(translation: CGVector(dx: 0, dy: 20), speed: 900)
        #expect(other.ends.isEmpty && flick.focusedID == "below")
    }

    /// The finger drifting keeps the growing face till it has turned 18°
    /// from where that face last won; then the other face takes it (the
    /// margin itself: `theAimSwitchesFacesOnlyPastEighteenDegrees`). Each
    /// new target ticks, lightly (#2832, the owner 2026-12-15: "garde le
    /// tick"); a target held ticks no more.
    @Test func aDriftingFingerKeepsTheGrowingFaceAndTicksAtEachNewTarget() throws {
        let (host, nav, haptics) = scene()
        // Drawn as faces 50 pt wide (#2982: the corridor meets frames).
        host.candidates = host.candidates.map { face in
            var drawn = face
            drawn.drawn = MapSnappedPick.Frame(centre: face.centre, halves: CGSize(width: 25, height: 25), corner: 25)
            return drawn
        }
        nav.scrub(translation: CGVector(dx: 0, dy: 30), speed: 50)
        #expect((host.scrubs.last ?? nil)?.target.id == "below")
        // 16° toward "beside": neither on the corridor, the nearest within
        // ±45° still wins.
        nav.scrub(translation: CGVector(dx: 8.6, dy: 30), speed: 50)
        #expect((host.scrubs.last ?? nil)?.target.id == "below")
        // 30°: "beside" is the best now, but only 14° past below's last win.
        nav.scrub(translation: CGVector(dx: 17.3, dy: 30), speed: 50)
        #expect((host.scrubs.last ?? nil)?.target.id == "below")
        // 40°: past the margin, "beside" grows.
        nav.scrub(translation: CGVector(dx: 25.2, dy: 30), speed: 50)
        #expect((host.scrubs.last ?? nil)?.target.id == "beside")
        // Easing back a little: still "beside".
        nav.scrub(translation: CGVector(dx: 20.2, dy: 30), speed: 50)
        #expect((host.scrubs.last ?? nil)?.target.id == "beside")
        #expect(haptics() == [.tick, .tick], "one tick for below, one for beside")
    }

    /// A target off the screen is scrubbed as such: the canvas shows its
    /// edge thumbnail.
    @Test func anOffScreenTargetIsScrubbedOffScreen() throws {
        let (host, nav, _) = scene()
        host.candidates = [Self.candidate("focus", 200, 300)]
        host.offscreen = [Self.candidate("far", 200, 1_100)]
        nav.scrub(translation: CGVector(dx: 0, dy: 69), speed: 0)
        let shown = try #require(host.scrubs.last ?? nil)
        #expect(shown.target.id == "far" && !shown.onScreen && shown.progress == 0.5)
    }
}
