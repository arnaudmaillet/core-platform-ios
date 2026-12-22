import CoreGraphics
import Foundation
import Testing
@testable import EmoteKit

/// The reaction preview's one pace (#3088, the owner: one homogeneous,
/// sharp spring, the app's sheet pace): open in 0.2 s, closed in 0.16 s, the
/// page's interface over the last 30 % of the way home; on the way back the
/// rail leaves early and there is never a frame with neither the rail nor
/// the interface. And the swipe down's model: the panel first, then home,
/// finished or sprung back at the release.
@Suite(.sharesMainThread)
struct ReactionPaceTests {
    // MARK: - The pace

    /// The sheet pace's numbers (`SheetPace`, #3018): 0.2 s open, 0.16 s
    /// closed, the interface over 30 %.
    @Test func theNumbersAreTheSheetPaces() {
        #expect(ReactionPace.open == 0.2 && ReactionPace.close == 0.16)
        #expect(ReactionPace.interfaceSpan == 0.3)
        #expect(ReactionPanelGrowth.response == ReactionPace.openResponse, "the panel grows on another spring")
        #expect(ReactionRailUnfurl.capsuleResponse == ReactionPace.openResponse, "the rail unfurls on another spring")
    }

    /// One spring, no bounce: 99 % of the way at the leg's duration, never
    /// past it, more than four fifths at half.
    @Test func eachLegIsNinetyNinePercentThereAtItsDuration() {
        for duration in [ReactionPace.open, ReactionPace.close] {
            let spring = ReactionSpringCurve(
                from: 0, to: 1, velocity: 0, response: ReactionPace.response(for: duration)
            )
            #expect(abs(spring.value(at: duration) - 0.99) < 0.002, "\(duration) s: \(spring.value(at: duration))")
            #expect(spring.value(at: duration / 2) > 0.8)
            var last: CGFloat = 0
            for step in 1...60 {
                let value = spring.value(at: duration * Double(step) / 20)
                #expect(value >= last && value <= 1, "it overshot or went back")
                last = value
            }
        }
    }

    /// Taken over mid-way, a spring goes on from where it stands at the
    /// speed it had: no jump, no lost speed.
    @Test func aSpringTakenOverGoesOnFromWhereItStandsAtItsSpeed() {
        let lift = ReactionSpringCurve(from: 0, to: 1, velocity: 0, response: ReactionPace.openResponse)
        let turn = 0.03
        let home = ReactionSpringCurve(
            from: lift.value(at: turn), to: 0, velocity: lift.velocity(at: turn), response: ReactionPace.closeResponse
        )
        #expect(abs(home.value(at: 0) - lift.value(at: turn)) < 0.0001)
        #expect(abs(home.velocity(at: 0) - lift.velocity(at: turn)) < 0.0001)
        #expect(home.value(at: 0.004) > home.value(at: 0), "the turn lost the lift's speed")
        #expect(home.isSettled(at: 1) && abs(home.value(at: 1)) < 0.001)
    }

    // MARK: - The way back

    /// Every frame of a close at 120 Hz — shares on the close's spring —
    /// shows the rail or the page's interface; the interface starts coming
    /// back before the preview has landed (90 % of the way) and over more
    /// than half the close; the rail is gone by 0.12 s (it faded over
    /// 0.18 s before).
    @Test func theWayBackNeverShowsNeitherTheRailNorTheInterface() throws {
        let close = ReactionSpringCurve(from: 1, to: 0, velocity: 0, response: ReactionPace.closeResponse)
        var interfaceStart: TimeInterval?
        var railGone: TimeInterval?
        for frame in 0...40 {
            let time = Double(frame) / 120
            let share = close.value(at: time)
            let rail = ReactionPresence.railAlpha(share)
            let interface = ReactionPresence.interface(share)
            #expect(rail + interface > 0.25, "frame \(frame): rail \(rail), interface \(interface)")
            if interface > 0, interfaceStart == nil { interfaceStart = time }
            if rail == 0, railGone == nil { railGone = time }
        }
        let start = try #require(interfaceStart)
        let landed = ReactionRailUnfurl.time(toReach: 0.9, response: ReactionPace.closeResponse)
        #expect(start < landed, "the interface waits for the landing: \(start) s against \(landed) s")
        #expect(ReactionPace.close - start > ReactionPace.close * 0.5, "the interface pops in")
        #expect(try #require(railGone) < 0.12, "the rail leaves late")
    }

    /// The copy fades into the page over the last 30 % of the share and is
    /// whole above it; the backdrop is the share itself; the rail drops away
    /// as it leaves.
    @Test func thePartsFollowTheShare() {
        #expect(ReactionPresence.copyAlpha(1) == 1 && ReactionPresence.copyAlpha(0.3) == 1)
        #expect(ReactionPresence.copyAlpha(0) == 0 && abs(ReactionPresence.copyAlpha(0.15) - 0.5) < 0.001)
        #expect(ReactionPresence.backdrop(0.4) == 0.4)
        #expect(ReactionPresence.railAlpha(1) == 1 && ReactionPresence.railAlpha(0.05) == 0)
        #expect(ReactionPresence.railOffset(1) == 0 && ReactionPresence.railOffset(0) == ReactionPresence.railDrop)
    }

    // MARK: - The swipe down's model

    private let swipe = ReactionBackSwipe(panelTravel: 200, dimension: 956)

    /// The finger drives the way home 1:1 in shares, both ways; with the
    /// panel up it closes the panel first, then carries on home.
    @Test func theFingerClosesThePanelFirstThenGoesHome() {
        let up = ReactionBackSwipe.Shares(panel: 0, presence: 1)
        let travel = swipe.postTravel
        #expect(abs(travel - 239) < 0.001)
        #expect(swipe.shares(from: up, translation: travel / 4) == .init(panel: 0, presence: 0.75))
        #expect(swipe.shares(from: up, translation: -40) == up, "a finger back up went past the rest")
        let panel = ReactionBackSwipe.Shares(panel: 1, presence: 1)
        #expect(swipe.shares(from: panel, translation: 50) == .init(panel: 0.75, presence: 1))
        #expect(swipe.shares(from: panel, translation: 200 + travel / 2) == .init(panel: 0, presence: 0.5))
        let caught = ReactionBackSwipe.Shares(panel: 0, presence: 0.4)
        #expect(swipe.shares(from: caught, translation: -travel) == up, "a close caught did not go back up")
    }

    /// Let go past halfway, or flicked down, it finishes; short of it, or
    /// flicked up, it springs back; a wobble's speed decides nothing.
    @Test func theReleaseFinishesPastHalfwayOrOnAFlick() {
        let near = ReactionBackSwipe.Shares(panel: 0, presence: 0.6)
        let far = ReactionBackSwipe.Shares(panel: 0, presence: 0.4)
        #expect(swipe.release(near, travel: 90, velocity: 0).presence == 1)
        #expect(swipe.release(far, travel: 140, velocity: 0).presence == 0)
        #expect(swipe.release(near, travel: 90, velocity: 900).presence == 0, "a flick down did not finish")
        #expect(swipe.release(far, travel: 140, velocity: -900).presence == 1, "a flick up did not spring back")
        #expect(swipe.release(near, travel: 4, velocity: 3_000).presence == 1, "a wobble finished it")
        let panel = ReactionBackSwipe.Shares(panel: 0.3, presence: 1)
        #expect(swipe.release(panel, travel: 140, velocity: 0) == .init(panel: 0, presence: 1))
        #expect(swipe.release(.init(panel: 0.8, presence: 1), travel: 40, velocity: 0).panel == 1)
        #expect(swipe.shareVelocity(239, panel: false) == -1, "the finger's speed is not the share's")
    }
}
