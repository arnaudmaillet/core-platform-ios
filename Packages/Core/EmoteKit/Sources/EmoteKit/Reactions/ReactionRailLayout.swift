import CoreGraphics
import Foundation

/// The reaction rail's numbers (#3077), measured frame by frame on the
/// owner's Telegram recording (2026-12-21, a 440 pt wide phone at 3×), and
/// its geometry — pure, so the tests read it without a view.
///
/// ```
///                ○   the tail (#3086: on top, toward the preview above)
///   ╭───────────╯●╰────────────────────────────────────╮
///   │ ❤️    👍    👎    🔥    🥰    👏    😁   …│ (⌄) │ 45 pt: 30 pt emotes every ~44 pt,
///   │ 1.2K  340   12    …                     │     │ (ours: the counts, +13 pt)
///   ╰──────────────────────────────────────────────────╯ the chevron's 30 pt disc, fixed at the end
///   ←────────── the screen's width less its 16 pt margins ──────────→
/// ```
///
/// - **The capsule**: 45 pt tall, the whole width between the screen's
///   margins (#3086, the owner: « Le rail et la card des emotes doivent
///   prendre toute la largeur disponible »), cut into columns of about
///   Telegram's 44 pt — 2 pt, then a column per slot, 2 pt — the last the
///   chevron's.
/// - **One row that scrolls sideways** (#3086, the owner's answer): every
///   emote the host hands, however many; the columns before the chevron are
///   the row's window (`emoteViewport`), and the row runs on past it
///   (`contentWidth`). The full panel's first row is the same row, its
///   columns the same (`EmotePanelEmbedding`).
/// - **The tail** ("thought bubble"): a 16 pt circle centred ON the edge,
///   joined to it by 3 pt fillets, and an 8.5 pt circle 9.3 pt aside and
///   14 pt beyond its centre — above the capsule since #3086, toward the
///   preview the rail stands under.
/// - **Our difference** (the issue): a count under each emote, compact, in a
///   small caption; the capsule grows by just the count's line, nothing else
///   moves — the emotes keep Telegram's line, the chevron the end's centre.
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
    /// From one slot's centre to the next, Telegram's: the columns are cut
    /// as near it as the width allows.
    public static let pitch: CGFloat = 44
    public static let minimumPitch: CGFloat = 38
    /// From the capsule's end to the first slot.
    public static let endPadding: CGFloat = 2
    /// The chevron's grey disc.
    public static let expandSide: CGFloat = 30
    public static let largeTailDiameter: CGFloat = 16
    public static let smallTailDiameter: CGFloat = 8.5
    /// The small circle's centre from the large one's: aside, and away from
    /// the capsule.
    public static let smallTailOffset = CGSize(width: 9.3, height: 14)
    public static let filletRadius: CGFloat = 3
    /// The screen's margins the rail stays inside.
    public static let screenMargin: CGFloat = 16
    /// The count's line: 1 pt under the emote, tucked 2 pt into the
    /// capsule's bottom padding.
    public static let countGap: CGFloat = 1
    public static let countTuck: CGFloat = 2

    /// How far past the capsule the tail reaches: the small circle's edge.
    public static var tailDepth: CGFloat { smallTailOffset.height + smallTailDiameter / 2 }

    /// The columns `availableWidth` is cut into: as near Telegram's pitch as
    /// a whole number of them allows, never under `minimumPitch`.
    public static func columns(availableWidth: CGFloat) -> Int {
        let inner = availableWidth - 2 * endPadding
        guard inner > minimumPitch else { return 1 }
        var columns = max(1, Int((inner / pitch).rounded()))
        while columns > 1, inner / CGFloat(columns) < minimumPitch { columns -= 1 }
        return columns
    }

    /// How many emotes the row holds: as many as the host hands.
    public let emoteCount: Int
    public let showsExpand: Bool
    /// The count line's height; nil when no slot shows a count.
    public let countLineHeight: CGFloat?
    /// The capsule's width: the screen's inside its margins.
    public let width: CGFloat
    /// The columns, the chevron's included: the slots on show at once.
    public let slotCount: Int
    /// From one slot's centre to the next.
    public let pitch: CGFloat

    /// `availableWidth`: the screen's width inside its margins.
    public init(emoteCount: Int, showsExpand: Bool, countLineHeight: CGFloat?, availableWidth: CGFloat) {
        self.emoteCount = max(0, emoteCount)
        self.showsExpand = showsExpand
        self.countLineHeight = countLineHeight
        let columns = Self.columns(availableWidth: availableWidth)
        let inner = availableWidth - 2 * Self.endPadding
        slotCount = columns
        pitch = inner > Self.minimumPitch ? inner / CGFloat(columns) : Self.pitch
        width = 2 * Self.endPadding + pitch * CGFloat(columns)
    }

    /// The emote slots on show at once, the chevron's column left out.
    public var visibleEmoteSlots: Int { max(1, slotCount - (showsExpand ? 1 : 0)) }

    /// Whether the row runs past its window, so it scrolls.
    public var scrolls: Bool { emoteCount > visibleEmoteSlots }

    /// The capsule's size: the width between the margins, Telegram's height
    /// plus the count's line.
    public var size: CGSize {
        let counts = countLineHeight.map { Self.countGap + $0 - Self.countTuck } ?? 0
        return CGSize(width: width, height: Self.height + counts)
    }

    /// The row's window in the capsule: from its leading end to the
    /// chevron's column (the whole capsule without one).
    public var emoteViewport: CGRect {
        let end = showsExpand ? width - Self.endPadding - pitch : width
        return CGRect(x: 0, y: 0, width: max(0, end), height: size.height)
    }

    /// The row's length: every emote's column, and the end padding.
    public var contentWidth: CGFloat {
        Self.endPadding + pitch * CGFloat(emoteCount) + (showsExpand ? 0 : Self.endPadding)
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

    /// Slot `index`'s centre along the row, scrolled to its start (the
    /// capsule's space then).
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

    /// The chevron's disc: the last column, centred in the capsule's end.
    public var expandFrame: CGRect { expandFrame(stretch: 0) }

    /// The chevron's disc under a pull's `stretch`: a pill that tall more,
    /// its top kept.
    public func expandFrame(stretch: CGFloat) -> CGRect {
        let side = Self.expandSide
        let centre = CGPoint(x: slotCentreX(slotCount - 1), y: size.height / 2)
        return CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side + max(0, stretch))
    }

    /// The chevron's glyph: the pill's bottom square (Telegram's arrow
    /// follows the stretch all the way).
    public func expandGlyphFrame(stretch: CGFloat = 0) -> CGRect {
        let pill = expandFrame(stretch: stretch)
        return CGRect(x: pill.minX, y: pill.maxY - pill.width, width: pill.width, height: pill.width)
    }

    /// Whether `other` cuts its columns as this one does: the panel built
    /// for one serves the other (#3078).
    public func sharesCut(with other: ReactionRailLayout) -> Bool {
        slotCount == other.slotCount && pitch == other.pitch && size == other.size && showsExpand == other.showsExpand
    }
}

