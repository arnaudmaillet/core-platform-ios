import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The featured post's live pick (#2621, the owner, 2026-11-29): the preview
/// follows a slow map, with a wider give and a dwell; a fast pan, a fling or
/// a pinch picks nothing new and keeps the open preview while it is in sight;
/// a glide slowing down picks again before the rest. On its own, with a
/// clock the test sets (`MapLivePickFakeCanvasTests` drives it from a canvas).
@MainActor
struct MapLivePickTests {
    typealias Pick = MapLivePick<String>

    /// The clock the pick reads: each test moves it by hand.
    private final class Clock {
        var now: TimeInterval = 100
    }

    private let clock = Clock()

    private func makePick() -> Pick {
        let clock = clock
        return Pick(constants: .initial, clock: { clock.now })
    }

    private func motion(
        _ speed: CGFloat, finger: Bool = false, pinch: Bool = false, zoomRate: Double = 0
    ) -> MapMotionSample {
        MapMotionSample(speed: speed, zoomRate: zoomRate, isPinching: pinch, isFingerDown: finger || pinch)
    }

    private func candidate(_ id: String, _ distance: CGFloat) -> Pick.Candidate {
        Pick.Candidate(id: id, distance: distance)
    }

    // MARK: - The tuning

    /// The owner's starting values, in one place, and the speed tunable on
    /// the device with `-map-live-pick-speed`.
    @Test func theConstantsStartAtTheOwnersValuesAndTheSpeedIsTunable() {
        let initial = Pick.Constants.initial
        #expect(initial.speedThreshold == 250 && initial.fingerDwell == 0.15)
        #expect(initial.swapGive == 32 && initial.swapDwell == 0.12)
        #expect(initial.swapGive > MapCentrePick.give, "the live give is no wider than the rest pick's")
        #expect(Pick.Constants.launch(arguments: ["app"]) == initial)
        #expect(Pick.Constants.launch(arguments: ["app", "-map-live-pick-speed", "-5"]) == initial)
        #if DEBUG
        #expect(Pick.Constants.launch(arguments: ["app", "-map-live-pick-speed", "400"]).speedThreshold == 400)
        #endif
    }

    // MARK: - The speed gate

    /// Below the threshold, the finger lifted, the pick follows at once; at
    /// or above it, nothing new is picked.
    @Test func theSpeedGateFollowsBelowTheThresholdOnly() {
        var pick = makePick()
        let candidates = [candidate("a", 10)]
        #expect(pick.decide(motion(300), candidates: candidates, current: nil, currentVisible: false) == .keep)
        #expect(!pick.picksLive && !pick.isSlow)
        #expect(pick.decide(motion(250), candidates: candidates, current: nil, currentVisible: false) == .keep,
                "the threshold itself picked")
        #expect(pick.decide(motion(249), candidates: candidates, current: nil, currentVisible: false) == .pick("a"))
        #expect(pick.picksLive && pick.isSlow)
    }

    // MARK: - The finger

    /// A finger on the map picks once the map has stayed slow under it for
    /// 0.15 s — held still, or dragging gently — and a fast frame starts the
    /// wait over.
    @Test func aFingerHeldSlowPicksAfterTheDwell() {
        var pick = makePick()
        let candidates = [candidate("a", 10)]
        func decide(_ speed: CGFloat, at time: TimeInterval) -> Pick.Decision {
            clock.now = time
            return pick.decide(motion(speed, finger: true), candidates: candidates, current: nil, currentVisible: false)
        }
        #expect(decide(0, at: 100) == .keep)
        #expect(decide(0, at: 100.1) == .keep, "the finger picked before its dwell")
        #expect(decide(120, at: 100.15) == .pick("a"))
        #expect(decide(800, at: 100.2) == .keep)
        #expect(decide(0, at: 100.25) == .keep)
        #expect(decide(0, at: 100.35) == .keep, "a fast frame did not start the wait over")
        #expect(decide(0, at: 100.4) == .pick("a"))
    }

    // MARK: - The hysteresis

    /// Another marker takes the slot only nearer by more than 32 pt — 25 pt
    /// nearer keeps the featured one however long it lasts.
    @Test func theGiveKeepsTheFeaturedPostFromANearNeighbour() {
        var pick = makePick()
        for step in 0..<60 {
            clock.now = 100 + Double(step) / 60
            let decision = pick.decide(
                motion(100), candidates: [candidate("a", 50), candidate("b", 25)], current: "a", currentVisible: true
            )
            #expect(decision == .keep, "a neighbour inside the give took the slot")
        }
    }

    /// Nearer past the give, a marker must stay the nearest for 0.12 s; a
    /// frame where it falls back inside the give starts the dwell over, and
    /// another nearest starts its own.
    @Test func aNearerMarkerTakesTheSlotAfterTheDwell() {
        var pick = makePick()
        func decide(_ candidates: [Pick.Candidate], at time: TimeInterval) -> Pick.Decision {
            clock.now = time
            return pick.decide(motion(100), candidates: candidates, current: "a", currentVisible: true)
        }
        let near = [candidate("a", 50), candidate("b", 10)]
        #expect(decide(near, at: 100) == .keep)
        #expect(decide(near, at: 100.06) == .keep, "the swap skipped its dwell")
        #expect(decide(near, at: 100.12) == .pick("b"))

        #expect(decide(near, at: 101) == .keep)
        #expect(decide([candidate("a", 50), candidate("b", 30)], at: 101.06) == .keep)
        #expect(decide(near, at: 101.1) == .keep)
        #expect(decide(near, at: 101.18) == .keep, "falling back inside the give did not start the dwell over")
        #expect(decide(near, at: 101.22) == .pick("b"))

        #expect(decide(near, at: 102) == .keep)
        let other = [candidate("a", 50), candidate("b", 10), candidate("c", 5)]
        #expect(decide(other, at: 102.06) == .keep)
        #expect(decide(other, at: 102.12) == .keep, "another nearest inherited the first one's dwell")
        #expect(decide(other, at: 102.18) == .pick("c"))
    }

    /// The featured marker gone from the open part while the map is slow:
    /// the nearest takes the slot at once, or the slot empties.
    @Test func aSlowMapReplacesAFeaturedPostThatLeftAtOnce() {
        var pick = makePick()
        #expect(pick.decide(motion(100), candidates: [candidate("b", 90)], current: "a", currentVisible: false)
                == .pick("b"))
        #expect(pick.decide(motion(100), candidates: [], current: "a", currentVisible: false) == .fold)
        #expect(pick.decide(motion(100), candidates: [], current: nil, currentVisible: false) == .keep)
    }

    // MARK: - Fast

    /// Fast, the open preview stays while its marker is in the open part —
    /// however much nearer another is — and folds once it leaves; nothing
    /// featured stays so.
    @Test func fastTheOpenPreviewStaysWhileVisibleAndFoldsWhenItLeaves() {
        var pick = makePick()
        let candidates = [candidate("a", 200), candidate("b", 0)]
        for step in 0..<30 {
            clock.now = 100 + Double(step) / 60
            #expect(pick.decide(motion(900), candidates: candidates, current: "a", currentVisible: true) == .keep)
        }
        #expect(pick.decide(motion(900), candidates: candidates, current: "a", currentVisible: false) == .fold)
        #expect(pick.decide(motion(900), candidates: candidates, current: nil, currentVisible: false) == .keep)
    }

    /// A pinch picks nothing, slow or still; nor does a zoom gliding on with
    /// the fingers lifted. The open preview stays while in sight.
    @Test func aPinchOrAZoomHolds() {
        var pick = makePick()
        let candidates = [candidate("a", 60), candidate("b", 0)]
        for step in 0..<30 {
            clock.now = 100 + Double(step) / 60
            #expect(pick.decide(motion(0, pinch: true), candidates: candidates, current: "a", currentVisible: true)
                    == .keep, "a pinch swapped the featured post")
        }
        #expect(!pick.isSlow, "the clip played through a pinch")
        #expect(pick.decide(motion(0, zoomRate: 0.8), candidates: candidates, current: nil, currentVisible: false)
                == .keep, "a zoom glide picked")
        #expect(pick.decide(motion(0, pinch: true), candidates: candidates, current: "a", currentVisible: false)
                == .fold)
    }

    // MARK: - A glide slowing down

    /// A fling: nothing new while it is fast, the preview folding once its
    /// marker is gone; as the glide crosses the threshold, the nearest is
    /// picked at once — not at the rest.
    @Test func aGlideSlowingDownPicksAgainBeforeTheRest() {
        var pick = makePick()
        let ahead = [candidate("b", 40)]
        var decisions: [Pick.Decision] = []
        var current: String? = "a"
        for (step, speed) in [1_400, 1_100, 800, 520, 330, 255, 240, 180].enumerated() {
            clock.now = 100 + Double(step) / 60
            let visible = step < 2
            let decision = pick.decide(
                motion(CGFloat(speed)), candidates: visible ? [candidate("a", 120)] + ahead : ahead,
                current: current, currentVisible: visible
            )
            decisions.append(decision)
            switch decision {
            case .pick(let id): current = id
            case .fold: current = nil
            case .keep: break
            }
        }
        #expect(decisions == [.keep, .keep, .fold, .keep, .keep, .keep, .pick("b"), .keep])
    }

    // MARK: - The clip

    /// The clip plays while the map is slow and holds on a fast move; a move
    /// starts slow (nothing has said otherwise), and the rest resets it.
    @Test func theClipPlaysSlowAndHoldsFast() {
        var pick = makePick()
        pick.begin()
        #expect(pick.isSlow)
        pick.observe(motion(600))
        #expect(!pick.isSlow)
        pick.observe(motion(120, finger: true))
        #expect(pick.isSlow && !pick.picksLive, "a finger's slow frame picked before its dwell")
        pick.end()
        #expect(pick.isSlow && !pick.picksLive)
    }
}
