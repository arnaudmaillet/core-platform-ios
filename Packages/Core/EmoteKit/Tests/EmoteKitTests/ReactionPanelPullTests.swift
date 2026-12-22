import CoreGraphics
import Foundation
import Testing
@testable import EmoteKit

/// The pull from the rail into the full panel and the card's growth
/// (#3078), held to the owner's Telegram recording (2026-12-21, 3×, 440 pt,
/// 60 fps) and Telegram's code, turned up (#3088): the content follows the
/// finger with a scroll view's resistance, both ways; the rail stretches
/// after it, the chevron a pill led by its glyph; past 30 pt of stretch the
/// card grows on the preview's one spring (99 % at 0.2 s) and fits the
/// screen by growing down, then up.
@Suite(.sharesMainThread)
struct ReactionPanelPullTests {
    private static let screen: CGFloat = 956
    private let pull = ReactionPanelPull(dimension: Self.screen)

    // MARK: - The finger

    /// UIScrollView's rubber band: about half the finger at first, less and
    /// less after; nothing for no travel or an upward one.
    @Test func theContentFollowsTheFingerWithAScrollViewsResistance() {
        #expect(pull.offset(forTravel: 0) == 0)
        #expect(pull.offset(forTravel: -40) == 0, "an upward drag moved the content")
        let ten = pull.offset(forTravel: 10)
        #expect(abs(ten - 10 * ReactionPanelPull.resistance) < 0.1, "not the scroll view's resistance")
        let formula = (1 - 1 / (120 * 0.55 / Self.screen + 1)) * Self.screen
        #expect(abs(pull.offset(forTravel: 120) - formula) < 0.001)
        var last: CGFloat = 0
        for travel in stride(from: CGFloat(5), through: 400, by: 5) {
            let offset = pull.offset(forTravel: travel)
            #expect(offset > last && offset < travel, "at \(travel) pt")
            last = offset
        }
        #expect(pull.offset(forTravel: 200) < 2 * pull.offset(forTravel: 100), "no resistance building up")
    }

    /// Everything is the travel's: back up the same way it came, and the
    /// inverse finds the travel a pull caught mid-spring resumes from.
    @Test func thePullIsReversible() {
        for travel: CGFloat in [3, 18, 40, 56, 90, 300] {
            let offset = pull.offset(forTravel: travel)
            #expect(abs(pull.travel(forOffset: offset) - travel) < 0.001, "at \(travel) pt")
        }
        #expect(pull.travel(forOffset: 0) == 0)
        #expect(pull.offset(forTravel: 30) == ReactionPanelPull(dimension: Self.screen).offset(forTravel: 30))
    }

    /// Telegram's card grows once the stretch reaches 29.7 pt: ~56 pt of
    /// finger on this screen, our ♥ sitting right under the tail.
    @Test func theThresholdIsTelegramsStretch() {
        #expect(ReactionPanelPull.threshold == 30)
        let travel = pull.thresholdTravel
        #expect(abs(pull.offset(forTravel: travel) - 30) < 0.001)
        #expect(travel > 55 && travel < 58, "\(travel)")
        #expect(pull.crossesThreshold(travel: travel + 0.01))
        #expect(!pull.crossesThreshold(travel: travel - 0.5))
    }

    /// Lifted short of the threshold it springs back, unless it was a quick
    /// downward flick past a wobble.
    @Test func aReleaseShortOfTheThresholdSpringsBackUnlessFlicked() {
        #expect(!pull.opensOnRelease(travel: 20, velocity: 0))
        #expect(!pull.opensOnRelease(travel: 20, velocity: 400))
        #expect(pull.opensOnRelease(travel: 20, velocity: 900), "a quick flick did not open it")
        #expect(!pull.opensOnRelease(travel: 4, velocity: 3_000), "a wobble opened it")
        #expect(!pull.opensOnRelease(travel: 30, velocity: -900), "an upward flick opened it")
        #expect(pull.opensOnRelease(travel: pull.thresholdTravel + 1, velocity: 0))
    }

    // MARK: - The rail stretched

    /// Telegram's code and frames, turned up: the capsule keeps its corners
    /// and grows by the stretch; the emotes stay centred (half of it); the
    /// chevron's disc becomes a pill, its glyph at the top, leading the
    /// finger.
    @Test func theRailStretchesTheChevronIntoAPillLedByItsGlyph() throws {
        let layout = ReactionRailLayout(
            emoteCount: 7, showsExpand: true, countLineHeight: 13, availableWidth: 408
        )
        let rest = layout.size
        let stretched = layout.capsuleSize(stretch: 24)
        #expect(stretched == CGSize(width: rest.width, height: rest.height + 24))
        #expect(layout.capsuleSize(stretch: -5) == rest)
        #expect(layout.cornerRadius == rest.height / 2, "the corners changed with the stretch")
        #expect(layout.emoteFrame(3, stretch: 24).midY == layout.emoteFrame(3).midY + 12)
        #expect(layout.emoteFrame(3, stretch: 24).size == layout.emoteFrame(3).size)
        let count = try #require(layout.countFrame(2))
        #expect(try #require(layout.countFrame(2, stretch: 24)).minY == count.minY + 12)
        let disc = layout.expandFrame
        let pill = layout.expandFrame(stretch: 24)
        #expect(pill.minY == disc.minY && pill.minX == disc.minX && pill.width == disc.width)
        #expect(pill.height == disc.height + 24)
        #expect(layout.expandGlyphFrame(stretch: 24).minY == pill.minY, "the glyph left the pill's top")
        #expect(layout.expandGlyphFrame().midY == disc.midY)
    }

    // MARK: - The card

    /// Room below: the card keeps the rail's edge and width, its first row
    /// on the rail's emotes, its top grown up over the title only.
    @Test func withRoomTheFirstRowStaysWhereTheRailsEmotesAre() {
        let row = CGRect(x: 42, y: 300, width: 356, height: 58)
        let card = ReactionPanelGrowth.cardFrame(
            row: row, rowOffset: 30, height: 336, in: CGRect(x: 0, y: 0, width: 440, height: 956),
            safeTop: 62, safeBottom: 34
        )
        #expect(card == CGRect(x: 42, y: 270, width: 356, height: 336))
    }

    /// Low on the page (our ♥): it grows down to the bottom safe area less
    /// 16 pt, then up, the first row moving up with it; never taller than
    /// the room under the top safe area.
    @Test func lowOnThePageItGrowsDownThenUpAndAlwaysFits() {
        let bounds = CGRect(x: 0, y: 0, width: 440, height: 956)
        let row = CGRect(x: 42, y: 700, width: 356, height: 58)
        let card = ReactionPanelGrowth.cardFrame(
            row: row, rowOffset: 30, height: 336, in: bounds, safeTop: 62, safeBottom: 34
        )
        #expect(card.maxY == 956 - 34 - ReactionPanelGrowth.bottomMargin)
        #expect(card.height == 336 && card.minX == 42 && card.width == 356)
        #expect(card.minY < row.minY - 30, "the first row did not move up with it")
        let tiny = ReactionPanelGrowth.cardFrame(
            row: row, rowOffset: 30, height: 336, in: CGRect(x: 0, y: 0, width: 440, height: 400),
            safeTop: 62, safeBottom: 34
        )
        #expect(tiny.minY == 62 + ReactionPanelGrowth.topMargin)
        #expect(tiny.maxY == 400 - 34 - ReactionPanelGrowth.bottomMargin)
    }

    /// One critically damped spring, the preview's pace (#3088): 99 % at
    /// 0.2 s, the opening's; the rows top to bottom, the section bar last,
    /// all of it in with the opening.
    @Test func theGrowthIsOnThePaceInTelegramsOrder() {
        let response = ReactionPanelGrowth.response
        let settled = ReactionRailUnfurl.progress(at: ReactionPace.open, response: response)
        #expect(abs(settled - 0.99) < 0.002, "\(settled) at the opening's 0.2 s")
        #expect(ReactionRailUnfurl.progress(at: 0.1, response: response) > 0.8, "not sharp")
        #expect(ReactionPanelGrowth.rowDelay(1) == ReactionPanelGrowth.firstRowDelay)
        #expect(ReactionPanelGrowth.rowDelay(3) > ReactionPanelGrowth.rowDelay(2))
        #expect(ReactionPanelGrowth.headerDelay < ReactionPanelGrowth.rowDelay(1))
        #expect(ReactionPanelGrowth.barDelay > ReactionPanelGrowth.rowDelay(2), "the bar is not last")
        #expect(ReactionPanelGrowth.barDelay + ReactionPanelGrowth.barFade <= ReactionPace.open + 0.001)
        #expect(ReactionPanelGrowth.chevronFade < ReactionPace.open)
    }
}
