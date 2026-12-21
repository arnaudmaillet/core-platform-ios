import CoreGraphics
import Foundation

/// The reaction rail's numbers (#3077), measured frame by frame on the
/// owner's Telegram recording (2026-12-21, a 440 pt wide phone at 3×), and
/// its geometry — pure, so the tests read it without a view.
///
/// ```
///   ╭──────────────────────────────────────────────────╮
///   │ ❤️    👍    👎    🔥    🥰    👏    😁    (⌄)  │ 45 pt: 30 pt emotes every 44 pt,
///   │ 1.2K  340   12    …                            │ (ours: the counts, +13 pt)
///   ╰──────────╮●╭───────────────────────────────────────╯ the 30 pt grey disc last
///              ○   the tail: a 16 pt circle merged into the bottom edge, an 8.5 pt one under it
/// ```
///
/// - **The capsule**: 45 pt tall, the first emote's centre 24 pt in from its
///   end — 2 pt, then a 44 pt slot per emote and one for the chevron
///   (Telegram's 356 pt for seven and the chevron).
/// - **The tail** ("thought bubble"): a 16 pt circle centred ON the bottom
///   edge, joined to it by 3 pt fillets, and an 8.5 pt circle 9.3 pt aside
///   and 14 pt below its centre.
/// - **Our difference** (the issue): a count under each emote, compact, in a
///   small caption; the capsule grows by just the count's line, nothing else
///   moves — the emotes keep Telegram's line, the chevron the end's centre.
/// - **A narrow phone**: the slots tighten (never under 38 pt) so the rail
///   keeps the screen's 16 pt margins.
/// - **The pull** (#3078, Telegram's code and frames): stretched `stretch`
///   points down, the capsule keeps its top and its corner radius and grows
///   by the stretch; the emotes and their counts stay centred in it (half
///   the stretch); the chevron's disc keeps its top and becomes a pill as
///   tall as the stretch more, its glyph at its bottom.
public struct ReactionRailLayout: Equatable, Sendable {
    /// The capsule's height with no count, Telegram's.
    public static let height: CGFloat = 45
    public static let emoteSide: CGFloat = 30
    /// The square an emote's art is drawn in: Noto's art leaves about a
    /// tenth of its square empty (measured on the rail: 26.7 pt in 30), so
    /// its visible emote is Telegram's 30 pt.
    public static let artSide: CGFloat = 34
    /// From one slot's centre to the next.
    public static let pitch: CGFloat = 44
    public static let minimumPitch: CGFloat = 38
    /// From the capsule's end to the first slot.
    public static let endPadding: CGFloat = 2
    /// The chevron's grey disc.
    public static let expandSide: CGFloat = 30
    public static let largeTailDiameter: CGFloat = 16
    public static let smallTailDiameter: CGFloat = 8.5
    /// The small circle's centre from the large one's: aside, and down.
    public static let smallTailOffset = CGSize(width: 9.3, height: 14)
    public static let filletRadius: CGFloat = 3
    /// The screen's margins the rail stays inside.
    public static let screenMargin: CGFloat = 16
    /// From the small circle's bottom to the pressed ♥'s top.
    public static let anchorGap: CGFloat = 4
    /// The most emotes a rail shows, Telegram's.
    public static let maxEmotes = 7
    /// The count's line: 1 pt under the emote, tucked 2 pt into the
    /// capsule's bottom padding.
    public static let countGap: CGFloat = 1
    public static let countTuck: CGFloat = 2

    /// How far under the capsule the tail reaches: the small circle's bottom.
    public static var tailDepth: CGFloat { smallTailOffset.height + smallTailDiameter / 2 }

    public let emoteCount: Int
    public let showsExpand: Bool
    /// The count line's height; nil when no slot shows a count.
    public let countLineHeight: CGFloat?
    /// From one slot's centre to the next, tightened on a narrow phone.
    public let pitch: CGFloat

    /// `availableWidth`: the screen's width inside its margins.
    public init(emoteCount: Int, showsExpand: Bool, countLineHeight: CGFloat?, availableWidth: CGFloat) {
        self.emoteCount = max(0, emoteCount)
        self.showsExpand = showsExpand
        self.countLineHeight = countLineHeight
        let slots = CGFloat(max(1, self.emoteCount + (showsExpand ? 1 : 0)))
        let fitting = (availableWidth - 2 * Self.endPadding) / slots
        pitch = max(Self.minimumPitch, min(Self.pitch, fitting.rounded(.down)))
    }

    /// The emotes' slots, and the chevron's.
    public var slotCount: Int { emoteCount + (showsExpand ? 1 : 0) }

    /// The capsule's size: Telegram's height, plus the count's line.
    public var size: CGSize {
        let counts = countLineHeight.map { Self.countGap + $0 - Self.countTuck } ?? 0
        return CGSize(width: 2 * Self.endPadding + CGFloat(slotCount) * pitch, height: Self.height + counts)
    }

    /// The emotes' line: where Telegram's is, counts or none.
    public var emoteCentreY: CGFloat { Self.height / 2 }

    /// The capsule's corner radius: its rest height's half, kept while a
    /// pull stretches it into a taller rounded rectangle (Telegram's
    /// `min(23, height / 2)`), and by the card it grows into.
    public var cornerRadius: CGFloat { size.height / 2 }

    /// The capsule stretched `stretch` points down by a pull: its top stays.
    public func capsuleSize(stretch: CGFloat) -> CGSize {
        CGSize(width: size.width, height: size.height + max(0, stretch))
    }

    /// Slot `index`'s centre along the capsule.
    public func slotCentreX(_ index: Int) -> CGFloat {
        Self.endPadding + pitch * (CGFloat(index) + 0.5)
    }

    /// The emote's square in slot `index`: centred in the capsule, so half
    /// a pull's `stretch` lower.
    public func emoteFrame(_ index: Int, stretch: CGFloat = 0) -> CGRect {
        let side = Self.emoteSide
        let centreY = emoteCentreY + max(0, stretch) / 2
        return CGRect(x: slotCentreX(index) - side / 2, y: centreY - side / 2, width: side, height: side)
    }

    /// The count's line under slot `index`, or nil with no count line.
    public func countFrame(_ index: Int, stretch: CGFloat = 0) -> CGRect? {
        guard let line = countLineHeight else { return nil }
        let top = emoteCentreY + max(0, stretch) / 2 + Self.emoteSide / 2 + Self.countGap
        return CGRect(x: slotCentreX(index) - pitch / 2, y: top, width: pitch, height: line)
    }

    /// The chevron's disc: the last slot, centred in the capsule's end.
    public var expandFrame: CGRect { expandFrame(stretch: 0) }

    /// The chevron's disc under a pull's `stretch`: a pill that tall more,
    /// its top kept.
    public func expandFrame(stretch: CGFloat) -> CGRect {
        let side = Self.expandSide
        let centre = CGPoint(x: slotCentreX(emoteCount), y: size.height / 2)
        return CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side + max(0, stretch))
    }

    /// The chevron's glyph: the pill's bottom square (Telegram's arrow
    /// follows the stretch all the way).
    public func expandGlyphFrame(stretch: CGFloat = 0) -> CGRect {
        let pill = expandFrame(stretch: stretch)
        return CGRect(x: pill.minX, y: pill.maxY - pill.width, width: pill.width, height: pill.width)
    }
}

/// Where the rail stands (#3077): just above the pressed ♥, its tail over
/// it, inside the screen's margins.
///
/// Telegram's rule: the rail runs from the pressed content toward the side
/// with more room, then is shifted to stay inside the screen; the tail stays
/// over the content, inside the capsule's straight part. Ours points at the
/// ♥'s centre: the capsule ends `height` past it, toward the side with less
/// room, so the tail sits near that end when the screen lets it.
public struct ReactionRailPlacement: Equatable, Sendable {
    /// The capsule, in the container's space.
    public let capsule: CGRect
    /// The large tail circle's centre, on the capsule's bottom edge.
    public let tailX: CGFloat
    /// The rail runs from the anchor toward the leading side (the anchor in
    /// the trailing half): the small circle then sits on the leading side of
    /// the large one, as in the recording.
    public let extendsLeading: Bool

    public init(capsule: CGRect, tailX: CGFloat, extendsLeading: Bool) {
        self.capsule = capsule
        self.tailX = tailX
        self.extendsLeading = extendsLeading
    }

    public var largeTailCentre: CGPoint { CGPoint(x: tailX, y: capsule.maxY) }

    public var smallTailCentre: CGPoint {
        let offset = ReactionRailLayout.smallTailOffset
        return CGPoint(x: tailX + (extendsLeading ? -offset.width : offset.width), y: capsule.maxY + offset.height)
    }

    /// The rail of `size` over `anchor` (the ♥'s glyph), in `bounds` (the
    /// window's), below `safeTop`.
    public static func place(
        _ size: CGSize, pointingAt anchor: CGRect, in bounds: CGRect, safeTop: CGFloat
    ) -> ReactionRailPlacement {
        let margin = ReactionRailLayout.screenMargin
        let extendsLeading = anchor.midX > bounds.midX
        var minX = extendsLeading ? anchor.midX + size.height - size.width : anchor.midX - size.height
        let lowest = bounds.minX + margin
        let highest = bounds.maxX - margin - size.width
        minX = highest < lowest ? bounds.midX - size.width / 2 : min(max(minX, lowest), highest)
        let bottom = anchor.minY - ReactionRailLayout.anchorGap - ReactionRailLayout.tailDepth
        let minY = max(bottom - size.height, safeTop + ReactionRailLayout.anchorGap)
        let capsule = CGRect(x: minX, y: minY, width: size.width, height: size.height)
        let half = size.height / 2
        let tailX = min(max(anchor.midX, capsule.minX + half), capsule.maxX - half)
        return ReactionRailPlacement(capsule: capsule, tailX: tailX, extendsLeading: extendsLeading)
    }

    /// How far off the ♥ a slot may stand and still count as over it: the
    /// rail then keeps Telegram's place rather than moving for it.
    public static let pinTolerance: CGFloat = 4

    /// The rail of `layout` over `anchor` with one of its emote slots right
    /// over it, at the tail — ❤️'s, the page's ♥ in the rail (the owner,
    /// 2026-12-21) — and that slot: Telegram's place (`place(_:pointingAt:in:
    /// safeTop:)`), moved only as far as it takes to bring the nearest slot
    /// onto the ♥ inside the margins, the tail kept on the straight edge.
    public static func place(
        _ layout: ReactionRailLayout, pinningASlotOver anchor: CGRect, in bounds: CGRect, safeTop: CGFloat
    ) -> (placement: ReactionRailPlacement, slot: Int) {
        let size = layout.size
        let natural = place(size, pointingAt: anchor, in: bounds, safeTop: safeTop)
        let margin = ReactionRailLayout.screenMargin
        let lowest = bounds.minX + margin
        let highest = bounds.maxX - margin - size.width
        guard layout.emoteCount > 0, highest >= lowest else { return (natural, 0) }
        let half = size.height / 2
        let target = anchor.midX
        var best = natural
        var bestSlot = 0
        var bestScore = (miss: CGFloat.infinity, shift: CGFloat.infinity)
        for slot in 0..<layout.emoteCount {
            let minX = min(max(target - layout.slotCentreX(slot), lowest), highest)
            let tailX = min(max(target, minX + half), minX + size.width - half)
            let off = abs(minX + layout.slotCentreX(slot) - target) + abs(tailX - target)
            let score = (miss: off <= pinTolerance ? 0 : off, shift: abs(minX - natural.capsule.minX))
            let better = score.miss < bestScore.miss || (score.miss == bestScore.miss && score.shift < bestScore.shift)
            guard better else { continue }
            bestScore = score
            bestSlot = slot
            best = ReactionRailPlacement(
                capsule: CGRect(origin: CGPoint(x: minX, y: natural.capsule.minY), size: size),
                tailX: tailX, extendsLeading: natural.extendsLeading
            )
        }
        return (best, bestSlot)
    }
}
