import CoreGraphics
import Testing
@testable import EmoteKit

/// The reaction rail's numbers and timeline (#3077), held to the owner's
/// Telegram recording (2026-12-21, measured at 3× on a 440 pt phone): 45 pt
/// capsule, 30 pt emotes about every 44 pt, a chevron at the end (a 34 pt
/// glass button since #3088); a tail of 16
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
        // The row from `rowStart` (1.5 pt, the tint pill concentric with the
        // end), the chevron's column 2 pt from the other end.
        #expect(layout.rowStart == 1.5 && layout.slotCount == 9 && abs(layout.pitch - 404.5 / 9) < 0.001)
        #expect(abs(layout.slotCentreX(0) - (layout.rowStart + layout.pitch / 2)) < 0.001)
        #expect(abs(layout.slotCentreX(1) - layout.slotCentreX(0) - layout.pitch) < 0.001)
        #expect(layout.emoteFrame(3).size == CGSize(width: 30, height: 30))
        #expect(layout.emoteFrame(3).midY == 22.5)
        #expect(abs(layout.expandFrame.midX - (Self.wide - 22.5)) < 0.001, "the chevron left the end")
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
        #expect(abs(layout.emoteViewport.maxX - (layout.size.width - 2 - layout.pitch)) < 0.001)
        #expect(abs(layout.contentWidth - (layout.rowStart + 20 * layout.pitch)) < 0.001)
        #expect(layout.contentWidth > layout.emoteViewport.width)
        let bare = Self.layout(20, chevron: false)
        #expect(bare.emoteViewport.width == bare.size.width, "no chevron, the window is the whole capsule")
        #expect(!Self.layout(9, chevron: false).scrolls && Self.layout(10, chevron: false).scrolls)
    }

    /// The emotes pass behind the chevron (#3088): the row runs on under its
    /// column by exactly that column, so its scroll range is the window's;
    /// the chevron's glass button, the emote art's square, stands in that
    /// column concentric with the capsule's round end — the same gap above,
    /// below and after it, counts or none, on any phone's cut.
    @Test func theEmotesPassBehindTheChevronsGlassButtonConcentricWithTheEnd() {
        for width: CGFloat in [288, 343, 370, 408] {
            for countLine: CGFloat? in [nil, 13, 14] {
                let layout = ReactionRailLayout(
                    emoteCount: 20, showsExpand: true, countLineHeight: countLine, availableWidth: width
                )
                let range = layout.rowContentWidth - layout.size.width
                #expect(abs(range - (layout.contentWidth - layout.emoteViewport.width)) < 0.001, "the range changed")
                let button = layout.expandFrame
                #expect(button.size == CGSize(width: ReactionRailLayout.artSide, height: ReactionRailLayout.artSide))
                let gap = layout.cornerRadius - button.width / 2
                #expect(gap > 4, "\(width) pt: the button fills the end")
                #expect(abs(button.minY - gap) < 0.001 && abs(layout.size.height - button.maxY - gap) < 0.001)
                #expect(abs(layout.size.width - button.maxX - gap) < 0.001, "\(width) pt: not concentric")
                let column = layout.expandColumn()
                #expect(abs(column.minX - layout.emoteViewport.maxX) < 0.001 && column.maxX == layout.size.width)
                // A little past its column at most (the counts' columns are
                // narrower: they share what the row's start leaves).
                #expect(button.minX >= column.minX - 3, "\(width) pt: the button reaches into the emote before it")
            }
        }
        #expect(Self.layout(20, chevron: false).rowContentWidth == Self.layout(20, chevron: false).contentWidth)
    }

    /// The given tint is a vertical pill concentric with the capsule
    /// (#3088, the owner): `mineGap` from its top and bottom, its round ends
    /// the end's radius less that gap where the column is wide enough (no
    /// counts: the gap even all round, the row from 1.5 pt), its half width
    /// otherwise (the counts' line: a 29 pt end would want a 25.5 pt pill,
    /// wider than a column) — its round ends' centres on the end's centre
    /// either way, so the arc keeps the same gap from them; the row starts
    /// there, on the rail and in the panel's grid alike, the columns sharing
    /// the rest, on a 375 pt and a 440 pt phone.
    @Test func theTintIsAPillConcentricWithTheCapsulesEnd() {
        for width: CGFloat in [343, 408] {
            for countLine: CGFloat? in [nil, 13, 14] {
                let layout = ReactionRailLayout(
                    emoteCount: 20, showsExpand: true, countLineHeight: countLine, availableWidth: width
                )
                let label = "\(width) pt, \(String(describing: countLine))"
                let tint = layout.mineFrame(0)
                let radius = layout.cornerRadius
                let gap = ReactionRailLayout.mineGap
                let pill = layout.mineCornerRadius
                #expect(abs(tint.minY - gap) < 0.001 && abs(layout.size.height - tint.maxY - gap) < 0.001, "\(label)")
                #expect(pill <= tint.width / 2 + 0.001 && pill <= radius - gap + 0.001, "\(label): not a pill")
                // Its top round end's centre on the end's centre's vertical:
                // the arc, inset by the gap, touches it, never cuts it.
                #expect(abs(tint.minX + pill - radius) < 0.001, "\(label): not concentric")
                let reach = hypot(tint.minX + pill - radius, tint.minY + pill - radius) + pill
                #expect(abs(reach - (radius - gap)) < 0.001, "\(label): the gap is not the top's")
                if abs(pill - (radius - gap)) < 0.001 {
                    #expect(abs(tint.minX - gap) < 0.001, "\(label): the gap is not even")
                }
                // The tint covers the emote and its count.
                #expect(tint.contains(layout.emoteFrame(0).insetBy(dx: 2, dy: 0)))
                if let count = layout.countFrame(0) { #expect(tint.maxY >= count.maxY) }
                #expect(abs(layout.size.width - width) < 0.001, "\(label): the rail is not the screen's width")
                #expect(layout.pitch >= ReactionRailLayout.minimumPitch)
            }
        }
        #expect(Self.layout(7, chevron: true).rowStart == 1.5)
        #expect(Self.layout(7, chevron: true).mineCornerRadius == 19)
        let counted = Self.layout(7, chevron: true, countLine: 14)
        #expect(abs(counted.rowStart - (29 - counted.pitch / 2)) < 0.001, "the first emote is off the end's centre")
    }

    @Test func theCountsGrowTheCapsuleByTheirLineAndMoveNothingElse() throws {
        let bare = Self.layout(7, chevron: false)
        let counted = Self.layout(7, chevron: false, countLine: 14)
        #expect(counted.size.width == bare.size.width)
        // 1 pt under the emote, the 14 pt line, 2 pt tucked into the padding.
        #expect(counted.size.height == ReactionRailLayout.height + CGFloat(13))
        // The emotes keep Telegram's line (the counts' columns are cut from
        // their own row start, #3088).
        #expect(counted.emoteFrame(2).minY == bare.emoteFrame(2).minY, "the emotes left Telegram's line")
        #expect(counted.emoteFrame(2).size == bare.emoteFrame(2).size)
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

    /// The capsule's spring is the preview's pace (#3088), still close to
    /// the recording's widths (normalised: 0.33 at 33 ms, 0.47 at 50 ms,
    /// 0.78 at 100 ms, 0.95 at 150 ms), a little sharper; the rail settled
    /// within the opening, from the press.
    @Test func theUnfurlRunsOnThePaceNearTheRecordedWidths() {
        let response = ReactionRailUnfurl.capsuleResponse
        for (time, measured) in [(0.033, 0.33), (0.05, 0.47), (0.1, 0.78), (0.15, 0.95)] {
            let progress = ReactionRailUnfurl.progress(at: time, response: response)
            #expect(abs(progress - measured) < 0.08, "\(time) s: \(progress), filmed \(measured)")
        }
        let settled = ReactionRailUnfurl.capsuleDelay + ReactionRailUnfurl.time(toReach: 0.98, response: response)
        #expect(settled <= ReactionPace.open, "the capsule settles after the opening: \(settled) s")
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
