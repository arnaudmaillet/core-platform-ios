import CoreGraphics
import Testing
@testable import Transitions

/// The arithmetic of `-hero-split` (#3206): steps that touch, and the first
/// refresh where the card has left its mark.
struct HeroOpeningTimelineTests {
    @Test func theStepsAddUpToTheTotal() {
        var opening = HeroOpeningTimeline(lift: 10)
        opening.reach(.delivery, at: 10.004)
        opening.reach(.tap, at: 10.010)
        opening.reach(.reader, at: 10.030)
        opening.reach(.view, at: 10.050)
        // Met twice: the rest of the reader's making adds to it.
        opening.reach(.reader, at: 10.055)
        #expect(abs(opening.total - 0.055) < 1e-9)
        #expect(abs(opening.spent.values.reduce(0, +) - opening.total) < 1e-9)
        #expect(opening.steps == "delivery 4.0 + tap 6.0 + reader 25.0 + view 20.0")
    }

    /// A mark earlier than the last one takes nothing back.
    @Test func timeNeverRunsBackwards() {
        var opening = HeroOpeningTimeline(lift: 10)
        opening.reach(.commit, at: 10.1)
        opening.reach(.frame, at: 10.09)
        #expect(opening.spent[.frame] == 0)
        #expect(abs(opening.total - 0.1) < 1e-9)
    }

    private static let face = CGRect(x: 100, y: 300, width: 60, height: 80)
    private static let page = CGRect(x: 0, y: 0, width: 402, height: 874)

    /// Begun before the commit is shown, the card has moved on the very frame
    /// that shows it.
    @Test func aCardAlreadyFlyingMovesOnTheFrameThatShowsIt() {
        let moving = HeroOpeningTimeline.firstMovingFrame(
            shown: 1.016, period: 0.008, begin: 1, from: Self.face, to: Self.page, duration: 0.3
        )
        #expect(moving == 1.016)
        // …and part of its travel is already behind it.
        let gone = HeroOpeningTimeline.progress(at: 1.016, begin: 1, duration: 0.3)
        #expect(gone > 0.1 && gone < 0.3)
        #expect(HeroOpeningTimeline.progress(at: 0.9, begin: 1, duration: 0.3) < 0.001)
        #expect(HeroOpeningTimeline.progress(at: 2, begin: 1, duration: 0.3) > 0.999)
    }

    /// Shown before its animation begins, it stands still until a refresh
    /// after the beginning.
    @Test func aCardShownBeforeItsAnimationWaitsForIt() throws {
        let moving = try #require(HeroOpeningTimeline.firstMovingFrame(
            shown: 1, period: 0.008, begin: 1.020, from: Self.face, to: Self.page, duration: 0.3
        ))
        #expect(moving > 1.020 && moving <= 1.020 + 2 * 0.008)
    }

    @Test func aCardWithNoTravelNeverMoves() {
        #expect(HeroOpeningTimeline.firstMovingFrame(
            shown: 1, period: 0.008, begin: 1, from: Self.page, to: Self.page, duration: 0.3
        ) == nil)
        #expect(HeroOpeningTimeline.displacement(from: Self.face, to: Self.page) == 494)
    }
}
