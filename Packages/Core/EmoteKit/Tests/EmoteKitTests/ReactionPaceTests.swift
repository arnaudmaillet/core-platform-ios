import CoreGraphics
import Foundation
import Testing
@testable import EmoteKit

/// The reaction rail's one pace (#3088), iOS's own menu's since the owner chose
/// it (#3216): a touch past its place as it opens, none as it closes, the page back
/// as the bubble reaches the ♥. The growth into the library (#3215), read off one
/// share. And the drag's model: the bubble's edge under the finger, finished or given
/// back at the release.
@Suite(.sharesMainThread)
struct ReactionPaceTests {
    // MARK: - The pace

    /// It leaves sooner than it comes, and folds in between. The end of iOS's
    /// closing in its order: the glass clears, the ♥ shows, the drop goes, the page
    /// whole before it.
    @Test func itLeavesSoonerThanItComes() {
        #expect(ReactionPace.close < ReactionPace.fold && ReactionPace.fold < ReactionPace.open)
        let clears = ReactionPace.glassClears
        #expect(clears.after + clears.over < ReactionPace.heartComes && clears.to > 0, "no drop left to see")
        #expect(ReactionPace.close <= ReactionPace.heartComes && ReactionPace.heartComes < ReactionPace.lands)
    }

    /// Opening, it goes a touch past its place — a few points on a phone's
    /// width — and is back to rest at its duration. Its speed is its slope.
    @Test func anOpeningGoesATouchPastItsPlace() {
        let response = ReactionPace.response(for: ReactionPace.open, bounce: ReactionPace.bounce)
        let spring = ReactionSpringCurve(from: 0, to: 1, velocity: 0, response: response, bounce: ReactionPace.bounce)
        let values = (0...120).map { spring.value(at: Double($0) / 240) }
        let top = values.max() ?? 0
        #expect(top > 1.005 && top < 1.03, "\(top)")
        for time in stride(from: ReactionPace.open, to: 1, by: 0.02) {
            #expect(abs(spring.value(at: time) - 1) < 0.0105, "still moving at \(time) s")
        }
        for time in stride(from: 0.01, to: 0.4, by: 0.03) {
            let slope = (spring.value(at: time + 0.0005) - spring.value(at: time - 0.0005)) / 0.001
            #expect(abs(slope - spring.velocity(at: time)) < 0.01, "\(time) s")
        }
        #expect(spring.isSettled(at: 1) && spring.velocity(at: 0) == 0)
    }

    /// A close has no bounce: 99 % of the way at its duration, never past it,
    /// more than four fifths at half.
    @Test func eachCloseIsNinetyNinePercentThereAtItsDuration() {
        for duration in [ReactionPace.fold, ReactionPace.close] {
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
        let lift = ReactionSpringCurve(from: 0, to: 1, velocity: 0, response: ReactionPace.response(for: ReactionPace.open))
        let turn = 0.03
        let home = ReactionSpringCurve(
            from: lift.value(at: turn), to: 0, velocity: lift.velocity(at: turn),
            response: ReactionPace.response(for: ReactionPace.close)
        )
        #expect(abs(home.value(at: 0) - lift.value(at: turn)) < 0.0001)
        #expect(abs(home.velocity(at: 0) - lift.velocity(at: turn)) < 0.0001)
        #expect(home.value(at: 0.004) > home.value(at: 0), "the turn lost the lift's speed")
        #expect(home.isSettled(at: 1) && abs(home.value(at: 1)) < 0.001)
    }

    // MARK: - The page

    /// What the rail covers is whole at home and gone while the rail is up; what is
    /// round it dims to 35 %, never away.
    @Test func thePageFollowsTheShare() {
        #expect(ReactionPresence.interface(0) == 1 && ReactionPresence.interface(ReactionPace.interfaceSpan) == 0)
        #expect(abs(ReactionPresence.interface(ReactionPace.interfaceSpan / 2) - 0.5) < 0.001)
        #expect(ReactionPresence.surroundings(0) == 1)
        #expect(abs(ReactionPresence.surroundings(1) - ReactionPresence.dimmed) < 0.001)
        let dims = (0...20).map { ReactionPresence.surroundings(CGFloat($0) / 20) }
        #expect(zip(dims, dims.dropFirst()).allSatisfy { $0 >= $1 })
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

    /// 1:1 both ways, no further than the library nor the rail, from wherever it
    /// was caught.
    @Test func theFingerMovesTheEdge() {
        let rail = ReactionDrag(panelTravel: 200, start: 0), library = ReactionDrag(panelTravel: 200, start: 1)
        #expect(rail.share(at: 50) == 0.25 && rail.share(at: 900) == 1 && rail.share(at: -20) == 0)
        #expect(library.share(at: -50) == 0.75 && library.share(at: -900) == 0 && library.share(at: 20) == 1)
        #expect(abs(ReactionDrag(panelTravel: 200, start: 0.4).share(at: 40) - 0.6) < 0.001)
        #expect(ReactionDrag(panelTravel: 0, start: 0).share(at: 100) == 0, "a library opened with none offered")
    }

    /// From the rail a quarter of the way opens the library; from the
    /// library, half. A flick decides either; a wobble's speed nothing.
    @Test func theReleaseFinishesPastItsShareOrOnAFlick() {
        let rail = ReactionDrag(panelTravel: 200, start: 0), library = ReactionDrag(panelTravel: 200, start: 1)
        #expect(!rail.opens(at: 40, velocity: 0) && rail.opens(at: 60, velocity: 0))
        #expect(library.opens(at: -80, velocity: 0) && !library.opens(at: -120, velocity: 0))
        #expect(rail.opens(at: 20, velocity: 900), "a flick did not open it")
        #expect(!library.opens(at: -20, velocity: -900), "a flick did not close it")
        #expect(!rail.opens(at: 4, velocity: 3_000), "a wobble opened it")
        #expect(rail.shareVelocity(100) == 0.5)
    }

    /// iOS's own closing 32 pt past the rail, wherever the drag began.
    @Test func pastTheRailItCloses() {
        let rail = ReactionDrag(panelTravel: 200, start: 0), library = ReactionDrag(panelTravel: 200, start: 1)
        #expect(!rail.closes(at: -31) && rail.closes(at: -32) && !rail.closes(at: 300))
        #expect(!library.closes(at: -231) && library.closes(at: -232))
    }
}
