import CoreGraphics
import Testing
@testable import EmoteKit

/// The reaction rail's numbers and timeline (#3077), held to the owner's
/// Telegram recording (2026-12-21, measured at 3× on a 440 pt phone): 45 pt
/// capsule, 30 pt emotes about every 44 pt, a 30 pt chevron; a tail of 16
/// and 8.5 pt circles; a critically damped unfurl from the tail, the emotes
/// popping as its edge reaches them, the chevron last. Since #3086 the rail
/// is the screen's width, one row that scrolls sideways, its tail on top.
@Suite(.sharesMainThread)
struct ReactionRailLayoutTests {
    private static let wide: CGFloat = 440 - 2 * ReactionRailLayout.screenMargin

    private static func layout(_ emotes: Int, chevron: Bool, countLine: CGFloat? = nil) -> ReactionRailLayout {
        ReactionRailLayout(emoteCount: emotes, showsExpand: chevron, countLineHeight: countLine, availableWidth: wide)
    }

    /// The whole width between the margins, cut into columns as near
    /// Telegram's 44 pt as a whole number allows, 2 pt ends; the chevron in
    /// the last column.
    @Test func theRailIsTheScreensWidthInColumnsOfTelegramsPitch() {
        let layout = Self.layout(7, chevron: true)
        #expect(layout.size == CGSize(width: Self.wide, height: 45))
        #expect(layout.slotCount == 9 && abs(layout.pitch - 404.0 / 9) < 0.001)
        #expect(abs(layout.slotCentreX(0) - (2 + layout.pitch / 2)) < 0.001)
        #expect(abs(layout.slotCentreX(1) - layout.slotCentreX(0) - layout.pitch) < 0.001)
        #expect(layout.emoteFrame(3).size == CGSize(width: 30, height: 30))
        #expect(layout.emoteFrame(3).midY == 22.5)
        #expect(abs(layout.expandFrame.midX - (Self.wide - 2 - layout.pitch / 2)) < 0.001, "the chevron left the end")
        #expect(layout.visibleEmoteSlots == 8 && !layout.scrolls)
        #expect(layout.countFrame(0) == nil, "no count line, no count")
        for width: CGFloat in [343, 370, 408] {
            let cut = ReactionRailLayout(emoteCount: 3, showsExpand: true, countLineHeight: nil, availableWidth: width)
            #expect(abs(cut.size.width - width) < 0.001, "the rail is not \(width) pt wide")
            #expect(cut.pitch >= ReactionRailLayout.minimumPitch && abs(cut.pitch - 44) < 4)
        }
    }

    /// Every emote handed is in the row, however many (#3086: the seven
    /// slots went); past the columns before the chevron the row scrolls, its
    /// window ending at the chevron's column.
    @Test func theRowHoldsEveryEmoteAndScrollsPastItsWindow() {
        let layout = Self.layout(20, chevron: true)
        #expect(layout.emoteCount == 20 && layout.scrolls)
        #expect(abs(layout.emoteViewport.maxX - (layout.expandFrame.midX - layout.pitch / 2)) < 0.001)
        #expect(abs(layout.contentWidth - (2 + 20 * layout.pitch)) < 0.001)
        #expect(layout.contentWidth > layout.emoteViewport.width)
        let bare = Self.layout(20, chevron: false)
        #expect(bare.emoteViewport.width == bare.size.width, "no chevron, the window is the whole capsule")
        #expect(!Self.layout(9, chevron: false).scrolls && Self.layout(10, chevron: false).scrolls)
    }

    @Test func theCountsGrowTheCapsuleByTheirLineAndMoveNothingElse() throws {
        let bare = Self.layout(7, chevron: false)
        let counted = Self.layout(7, chevron: false, countLine: 14)
        #expect(counted.size.width == bare.size.width)
        // 1 pt under the emote, the 14 pt line, 2 pt tucked into the padding.
        #expect(counted.size.height == ReactionRailLayout.height + CGFloat(13))
        #expect(counted.emoteFrame(2) == bare.emoteFrame(2), "the emotes left Telegram's line")
        let count = try #require(counted.countFrame(2))
        #expect(count.minY == CGFloat(38.5))
        #expect(count.midX == counted.slotCentreX(2))
        #expect(counted.expandFrame.midY == counted.size.height / 2, "the chevron left the end's centre")
    }

    /// A narrow phone keeps the margins: fewer columns, never under the
    /// minimum pitch.
    @Test func aNarrowPhoneKeepsTheMargins() {
        let narrow: CGFloat = 320 - 2 * ReactionRailLayout.screenMargin
        let layout = ReactionRailLayout(emoteCount: 7, showsExpand: true, countLineHeight: nil, availableWidth: narrow)
        #expect(abs(layout.size.width - narrow) < 0.001)
        #expect(layout.pitch >= ReactionRailLayout.minimumPitch)
        #expect(ReactionRailLayout.columns(availableWidth: narrow) == layout.slotCount)
    }

    /// The panel built for one rail serves another of the same cut, whatever
    /// its number of emotes.
    @Test func twoRailsOfOneCutShareThePanel() {
        #expect(Self.layout(7, chevron: true).sharesCut(with: Self.layout(19, chevron: true)))
        #expect(!Self.layout(7, chevron: true).sharesCut(with: Self.layout(7, chevron: true, countLine: 14)))
    }

    /// The capsule's spring fits the recording's widths (normalised: 0.33 at
    /// 33 ms, 0.47 at 50 ms, 0.78 at 100 ms, 0.95 at 150 ms) within 0.06.
    @Test func theUnfurlFollowsTheRecordedWidths() {
        let response = ReactionRailUnfurl.capsuleResponse
        for (time, measured) in [(0.033, 0.33), (0.05, 0.47), (0.1, 0.78), (0.15, 0.95)] {
            let progress = ReactionRailUnfurl.progress(at: time, response: response)
            #expect(abs(progress - measured) < 0.06, "\(time) s: \(progress), filmed \(measured)")
        }
        let half = ReactionRailUnfurl.time(toReach: 0.5, response: response)
        #expect(abs(ReactionRailUnfurl.progress(at: half, response: response) - 0.5) < 0.001)
    }

    /// The emotes pop as the widening edge reaches them: nearest the tail
    /// first, outward on each side, the chevron last — the recording's order
    /// on our full-width geometry (the tail near the leading end: the 1st
    /// emote first, then outward to the 8th, then the chevron).
    @Test func theEmotesPopFromTheTailOutwardAndTheChevronLast() {
        let layout = Self.layout(7, chevron: true)
        let delays = ReactionRailUnfurl.popDelays(layout: layout, tailX: 121.3)
        #expect(delays.count == layout.slotCount)
        #expect(delays[2] == 0, "the emote over the tail circle is not there at once")
        #expect(delays[3] > 0 && delays[3] < delays[4] && delays[4] < delays[5] && delays[5] < delays[6])
        #expect(delays[1] < delays[0])
        let chevron = layout.slotCount - 1
        #expect(delays[chevron] > delays.dropLast().max() ?? 0, "the chevron is not last")
        #expect(delays[chevron] < 0.25, "the chevron came later than the recording's")
    }

    /// The tail's web is Telegram's turned up (#3086): the large circle on
    /// the capsule's TOP edge, its fillets meeting it, reaching 1 pt inside.
    @Test func theTailWebIsTheLargeCircleOnTheTopEdgeWithItsFillets() {
        let web = ReactionRailShape.tailWeb(centreX: 100, edgeY: 45).boundingBoxOfPath
        let half = ReactionRailShape.tailWebHalfWidth
        #expect(abs(web.minX - (100 - half)) < 0.01 && abs(web.maxX - (100 + half)) < 0.01)
        #expect(abs(web.minY - (45 - ReactionRailLayout.largeTailDiameter / 2)) < 0.01)
        #expect(web.maxY > 45, "the web does not overlap the capsule")
    }
}
