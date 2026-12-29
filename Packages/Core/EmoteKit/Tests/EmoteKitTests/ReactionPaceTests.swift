import CoreGraphics
import Foundation
import Testing
@testable import EmoteKit

/// The reaction rail's one pace (#3088, the owner: one homogeneous, sharp
/// spring, the app's sheet pace): open in 0.2 s, closed in 0.16 s, the page's
/// row back over the last 30 % of the way home, and never a frame with neither
/// the rail nor that row. The growth into the library (#3215), read off one
/// share. And the drag's model: one line from the post to the rail to the
/// library, finished or given back at the release.
@Suite(.sharesMainThread)
struct ReactionPaceTests {
    // MARK: - The pace

    /// The sheet pace's numbers (`SheetPace`, #3018): 0.2 s open, 0.16 s
    /// closed, the interface over 30 %.
    @Test func theNumbersAreTheSheetPaces() {
        #expect(ReactionPace.open == 0.2 && ReactionPace.close == 0.16)
        #expect(ReactionPace.interfaceSpan == 0.3)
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
    /// shows the rail or what it covers on the page, which starts coming
    /// back before 90 % of the way and over more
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

    /// The page's row is whole at home and gone while the rail is up; the
    /// rail slides from where the finger caught it, never jumping.
    @Test func thePartsFollowTheShare() {
        #expect(ReactionPresence.interface(0) == 1 && ReactionPresence.interface(0.3) == 0)
        #expect(abs(ReactionPresence.interface(0.15) - 0.5) < 0.001)
        #expect(ReactionPresence.railAlpha(1) == 1 && ReactionPresence.railAlpha(0.05) == 0)
        #expect(ReactionPresence.railSlid(0.7, from: 0.7) == 0 && ReactionPresence.railSlid(1, from: 1) == 0)
        #expect(abs(ReactionPresence.railSlid(0.2, from: 0.7) - ReactionPresence.railSlide / 2) < 0.001)
    }

    // MARK: - The growth into the library (#3215)

    private static let rail = CGRect(x: 16, y: 600, width: 408, height: 58)
    /// The library over the rail's foot, and under its top.
    private static let up = ReactionPanelGrowth(
        rail: rail, panel: CGRect(x: 16, y: 322, width: 408, height: 336), railRadius: 29, rowOffset: 34
    )
    private static let down = ReactionPanelGrowth(
        rail: rail, panel: CGRect(x: 16, y: 600, width: 408, height: 336), railRadius: 29, rowOffset: 34
    )

    /// At every share, one edge of the card stays where the rail's was, and
    /// the arrow stands concentric with the card's bottom right corner.
    @Test(arguments: [up, down]) func oneEdgeStaysAndTheArrowRidesTheCorner(_ growth: ReactionPanelGrowth) {
        #expect(growth.card(0) == growth.rail && growth.card(1) == growth.panel)
        for step in 0...20 {
            let share = CGFloat(step) / 20
            let card = growth.card(share)
            let still = growth == Self.up ? card.maxY - Self.rail.maxY : card.minY - Self.rail.minY
            #expect(abs(still) < 0.001, "\(share): the edge that does not grow moved")
            let arrow = growth.arrow(share)
            let gap = growth.cornerRadius(share) - arrow.width / 2
            #expect(abs(card.maxX - arrow.maxX - gap) < 0.001 && abs(card.maxY - arrow.maxY - gap) < 0.001)
        }
        let arrow = growth.arrow(1)
        #expect(arrow.size == CGSize(width: 44, height: 44))
        #expect(abs(growth.panel.maxX - arrow.maxX - 8) < 0.001 && abs(growth.panel.maxY - arrow.maxY - 8) < 0.001)
        #expect(growth.arrow(0).width == ReactionRailLayout.expandSide)
    }

    /// The rail's emotes are the first row from the first frame, and end
    /// where the grid has it.
    @Test(arguments: [up, down]) func theFirstRowStartsOnTheRailsEmotes(_ growth: ReactionPanelGrowth) {
        #expect(growth.panelTop(0) + growth.rowOffset == growth.rail.minY)
        #expect(growth.panelTop(1) == growth.panel.minY)
        #expect(growth.travel == 278, "the growing edge leaves the finger")
    }

    /// The arrow folds over through a flat line, steadily; the bar comes last
    /// and does not flicker round its line.
    @Test func theArrowFoldsOverAndTheBarComesLast() {
        #expect(ReactionPanelGrowth.arrowFold(0) == 1 && ReactionPanelGrowth.arrowFold(1) == -1)
        #expect(abs(ReactionPanelGrowth.arrowFold(0.5)) < 0.001, "not flat halfway")
        let folds = (0...20).map { ReactionPanelGrowth.arrowFold(CGFloat($0) / 20) }
        #expect(zip(folds, folds.dropFirst()).allSatisfy { $0 >= $1 }, "it went back on the way")
        #expect(!ReactionPanelGrowth.showsBar(0.75, shown: false) && ReactionPanelGrowth.showsBar(0.75, shown: true))
        #expect(ReactionPanelGrowth.showsBar(0.8, shown: false) && !ReactionPanelGrowth.showsBar(0.69, shown: true))
        #expect(ReactionPanelGrowth.cornerRadius == 30)
    }

    // MARK: - The drag's model

    private let drag = ReactionDrag(panelTravel: 200, dimension: 956)

    /// One line, 1:1 both ways: from the rail to the library, back through
    /// the rail, and on home.
    @Test func theFingerMovesAlongOneLine() {
        let rail = ReactionDrag.Shares(panel: 0, presence: 1)
        let home = drag.postTravel
        #expect(abs(home - 239) < 0.001)
        #expect(drag.shares(from: rail, travel: 50) == .init(panel: 0.25, presence: 1))
        #expect(drag.shares(from: rail, travel: 900) == .init(panel: 1, presence: 1), "past the library")
        #expect(drag.shares(from: rail, travel: -home / 4) == .init(panel: 0, presence: 0.75))
        let library = ReactionDrag.Shares(panel: 1, presence: 1)
        #expect(drag.shares(from: library, travel: -50) == .init(panel: 0.75, presence: 1))
        #expect(drag.shares(from: library, travel: -200 - home / 2) == .init(panel: 0, presence: 0.5))
        let caught = ReactionDrag.Shares(panel: 0, presence: 0.4)
        #expect(drag.shares(from: caught, travel: home * 0.6) == rail, "a close caught did not come back")
        let without = ReactionDrag(panelTravel: 0, dimension: 956)
        #expect(without.shares(from: rail, travel: 100) == rail, "a library opened with none offered")
    }

    /// From the rail a quarter of the way opens the library; from the
    /// library, half. Home under half way. A flick decides either; a wobble's
    /// speed nothing.
    @Test func theReleaseFinishesPastItsShareOrOnAFlick() {
        let rail = ReactionDrag.Shares(panel: 0, presence: 1)
        let library = ReactionDrag.Shares(panel: 1, presence: 1)
        func panel(
            _ share: CGFloat, from start: ReactionDrag.Shares, travel: CGFloat, velocity: CGFloat = 0
        ) -> CGFloat {
            drag.release(.init(panel: share, presence: 1), from: start, travel: travel, velocity: velocity).panel
        }
        #expect(panel(0.2, from: rail, travel: 40) == 0 && panel(0.3, from: rail, travel: 60) == 1)
        #expect(panel(0.6, from: library, travel: -80) == 1 && panel(0.4, from: library, travel: -120) == 0)
        #expect(panel(0.1, from: rail, travel: 20, velocity: 900) == 1, "a flick did not open it")
        #expect(panel(0.9, from: library, travel: -20, velocity: -900) == 0, "a flick did not close it")
        #expect(panel(0.02, from: rail, travel: 4, velocity: 3_000) == 0, "a wobble opened it")
        func presence(_ share: CGFloat, travel: CGFloat, velocity: CGFloat = 0) -> CGFloat {
            drag.release(.init(panel: 0, presence: share), from: rail, travel: travel, velocity: velocity).presence
        }
        #expect(presence(0.6, travel: -90) == 1 && presence(0.4, travel: -140) == 0)
        #expect(presence(0.6, travel: -90, velocity: -900) == 0 && presence(0.4, travel: -140, velocity: 900) == 1)
        #expect(drag.shareVelocity(-239, panel: false) == -1 && drag.shareVelocity(100, panel: true) == 0.5)
    }
}
