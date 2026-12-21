import CoreGraphics
import Testing
@testable import EmoteKit

/// The reaction rail's numbers, placement and timeline (#3077), held to the
/// owner's Telegram recording (2026-12-21, measured at 3× on a 440 pt phone):
/// a 45 pt capsule of seven 30 pt emotes every 44 pt and a 30 pt chevron,
/// 356 pt wide; a tail of 16 and 8.5 pt circles; a critically damped unfurl
/// from the tail, the emotes popping as its edge reaches them, the chevron
/// last.
@Suite(.sharesMainThread)
struct ReactionRailLayoutTests {
    private static let wide: CGFloat = 440 - 2 * ReactionRailLayout.screenMargin

    private static func layout(_ emotes: Int, chevron: Bool, countLine: CGFloat? = nil) -> ReactionRailLayout {
        ReactionRailLayout(emoteCount: emotes, showsExpand: chevron, countLineHeight: countLine, availableWidth: wide)
    }

    @Test func sevenEmotesAndTheChevronAreTelegramsRail() {
        let layout = Self.layout(7, chevron: true)
        #expect(layout.size == CGSize(width: 356, height: 45))
        #expect(layout.slotCentreX(0) == 24, "the first emote's centre stands 24 pt in, Telegram's")
        #expect(layout.slotCentreX(1) - layout.slotCentreX(0) == 44)
        #expect(layout.emoteFrame(3).size == CGSize(width: 30, height: 30))
        #expect(layout.emoteFrame(3).midY == 22.5)
        #expect(layout.expandFrame == CGRect(x: 317, y: 7.5, width: 30, height: 30))
        #expect(layout.countFrame(0) == nil, "no count line, no count")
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

    @Test func aNarrowPhoneTightensTheSlotsToKeepTheMargins() {
        let narrow: CGFloat = 375 - 2 * ReactionRailLayout.screenMargin
        let layout = ReactionRailLayout(emoteCount: 7, showsExpand: true, countLineHeight: nil, availableWidth: narrow)
        #expect(layout.size.width <= narrow)
        #expect(layout.pitch < ReactionRailLayout.pitch && layout.pitch >= ReactionRailLayout.minimumPitch)
        let wide = Self.layout(7, chevron: false)
        #expect(wide.pitch == 44, "a rail that fits keeps Telegram's pitch")
    }

    /// The ♥ in the screen's right half (the media page's author line): the
    /// rail runs leftward from it, inside the margins, its tail over the ♥,
    /// just above it.
    @Test func theRailStandsAboveTheHeartItsTailOverIt() {
        let bounds = CGRect(x: 0, y: 0, width: 440, height: 956)
        let heart = CGRect(x: 245, y: 760, width: 24, height: 24)
        let size = CGSize(width: 312, height: 58)
        let placement = ReactionRailPlacement.place(size, pointingAt: heart, in: bounds, safeTop: 62)
        #expect(placement.extendsLeading)
        #expect(placement.capsule.minX >= 16 && placement.capsule.maxX <= 424)
        #expect(placement.tailX == heart.midX)
        #expect(placement.capsule.maxY == heart.minY - ReactionRailLayout.anchorGap - ReactionRailLayout.tailDepth)
        #expect(placement.smallTailCentre.x < placement.largeTailCentre.x, "the small circle sits leading, as filmed")
        #expect(placement.smallTailCentre.y + ReactionRailLayout.smallTailDiameter / 2 <= heart.minY)
    }

    /// Near the trailing edge (the text page's chip), the rail is shifted
    /// inside the margin and the tail stays inside the straight part; in the
    /// leading half, the rail runs trailing.
    @Test func theRailIsShiftedInsideTheMarginsAndTheTailStaysOnTheEdge() {
        let bounds = CGRect(x: 0, y: 0, width: 440, height: 956)
        let size = CGSize(width: 312, height: 58)
        let edge = ReactionRailPlacement.place(
            size, pointingAt: CGRect(x: 410, y: 600, width: 24, height: 24), in: bounds, safeTop: 62
        )
        #expect(edge.capsule.maxX == 424)
        #expect(edge.tailX == edge.capsule.maxX - size.height / 2, "the tail left the straight edge")
        let leading = ReactionRailPlacement.place(
            size, pointingAt: CGRect(x: 40, y: 600, width: 24, height: 24), in: bounds, safeTop: 62
        )
        #expect(!leading.extendsLeading)
        #expect(leading.capsule.minX == 16)
        #expect(leading.smallTailCentre.x > leading.largeTailCentre.x)
    }

    /// ❤️, the page's ♥ in the rail (the owner, 2026-12-21), stands in the
    /// slot right over the pressed ♥, at the tail: on the media page's ♥ the
    /// nearest slot of Telegram's place is already over it (within the
    /// tolerance) and nothing moves; near the trailing edge (the text page's
    /// chip) the rail moves just enough for a slot to stand on the ♥, inside
    /// the margins, the tail on the straight edge.
    @Test func aSlotStandsRightOverTheHeartAtTheTail() {
        let bounds = CGRect(x: 0, y: 0, width: 440, height: 956)
        let layout = Self.layout(7, chevron: false, countLine: 14)
        for heart in [CGRect(x: 245, y: 760, width: 24, height: 24), CGRect(x: 365, y: 600, width: 20, height: 20)] {
            let natural = ReactionRailPlacement.place(layout.size, pointingAt: heart, in: bounds, safeTop: 62)
            let pinned = ReactionRailPlacement.place(layout, pinningASlotOver: heart, in: bounds, safeTop: 62)
            let capsule = pinned.placement.capsule
            let slotX = capsule.minX + layout.slotCentreX(pinned.slot)
            let tolerance = ReactionRailPlacement.pinTolerance
            #expect(abs(slotX - heart.midX) <= tolerance, "no slot over the ♥ at \(heart.midX)")
            #expect(abs(pinned.placement.tailX - heart.midX) <= tolerance + 1)
            #expect(capsule.minX >= 16 && capsule.maxX <= 424, "the rail left the margins")
            #expect(capsule.minY == natural.capsule.minY, "the rail left Telegram's height")
            let shift = abs(capsule.minX - natural.capsule.minX)
            #expect(shift <= layout.pitch, "the rail moved more than a slot for ❤️")
            #expect(pinned.placement.tailX >= capsule.minX + capsule.height / 2)
            #expect(pinned.placement.tailX <= capsule.maxX - capsule.height / 2, "the tail left the straight edge")
        }
        let media = CGRect(x: 245, y: 760, width: 24, height: 24)
        let kept = ReactionRailPlacement.place(layout, pinningASlotOver: media, in: bounds, safeTop: 62)
        let natural = ReactionRailPlacement.place(layout.size, pointingAt: media, in: bounds, safeTop: 62)
        #expect(kept.placement == natural, "Telegram's place moved for a slot already over the ♥")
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
    /// on its own geometry (tail 121 pt into a 356 pt rail: the 3rd emote
    /// first, then the 4th, the 1st and 7th last, then the chevron).
    @Test func theEmotesPopFromTheTailOutwardAndTheChevronLast() {
        let layout = Self.layout(7, chevron: true)
        let delays = ReactionRailUnfurl.popDelays(layout: layout, tailX: 121.3)
        #expect(delays.count == 8)
        #expect(delays[2] == 0, "the emote over the tail circle is not there at once")
        #expect(delays[3] > 0 && delays[3] < delays[4] && delays[4] < delays[5] && delays[5] < delays[6])
        #expect(delays[1] < delays[0])
        #expect(delays[7] > delays.dropLast().max() ?? 0, "the chevron is not last")
        #expect(delays[7] < 0.2, "the chevron came later than the recording's ~0.15 s")
    }

    @Test func theTailWebIsTheLargeCircleOnTheEdgeWithItsFillets() {
        let web = ReactionRailShape.tailWeb(centreX: 100, edgeY: 45).boundingBoxOfPath
        let half = ReactionRailShape.tailWebHalfWidth
        #expect(abs(web.minX - (100 - half)) < 0.01 && abs(web.maxX - (100 + half)) < 0.01)
        #expect(abs(web.maxY - (45 + ReactionRailLayout.largeTailDiameter / 2)) < 0.01)
        #expect(web.minY < 45, "the web does not overlap the capsule")
    }
}
