import CoreGraphics
import Foundation

/// The reaction rail's numbers (#3077), measured frame by frame on the
/// owner's Telegram recording (2026-12-21, a 440 pt wide phone at 3×), and
/// its geometry — pure, so the tests read it without a view.
///
/// ```
///                ○   the tail (#3086: on top, toward the preview above)
///   ╭───────────╯●╰────────────────────────────────────╮
///   │ ❤️    👍    👎    🔥    🥰    👏    😁   …│ (⌃) │ 45 pt: 30 pt emotes every ~44 pt,
///   │ 1.2K  340   12    …                     │     │ (ours: the counts, +13 pt)
///   ╰──────────────────────────────────────────────────╯ the chevron's 34 pt glass button, fixed at the end
///   ←────────── the screen's width less its 16 pt margins ──────────→
/// ```
///
/// - **The capsule**: 45 pt tall, the whole width between the screen's
///   margins (#3086, the owner: « Le rail et la card des emotes doivent
///   prendre toute la largeur disponible »), cut into columns of about
///   Telegram's 44 pt — `rowStart`, then a column per slot, 2 pt — the
///   last the chevron's.
/// - **The given tint** (#3088, the owner): a vertical pill concentric with
///   the capsule (`mineFrame`, `mineCornerRadius`); the row starts where
///   the first one sits concentric with the round end (`rowStart`), on the
///   rail and in the panel's grid alike.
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
/// - **The emotes pass behind the chevron** (#3088): the row runs on under
///   the chevron's column (`rowContentWidth`), and the chevron stands over
///   it in a Liquid Glass button (the owner, 2026-12-22: no blur), a circle
///   the emote art's square, concentric with the capsule's round end
///   (`expandFrame`): the emotes passing under it show through its glass.
/// - **The pull** (#3078, Telegram's code and frames, turned up by #3088):
///   stretched `stretch` points, the capsule keeps its corner radius and
///   grows by the stretch — its top rising, the rail's bottom kept; the
///   emotes and their counts stay centred in it (half the stretch); the
///   chevron's disc becomes a pill as tall as the stretch more, its glyph
///   (⌃) at its top, leading the finger.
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
    /// From the capsule's trailing end to the chevron's column (the row's
    /// first column starts at `rowStart`).
    public static let endPadding: CGFloat = 2
    /// The reacted tint behind a slot (`ReactionRailSlot.mine`, #3088, the
    /// owner: a vertical pill concentric with the capsule): inset this much
    /// from its column's sides, from this far above the emote, as far from
    /// the capsule's bottom as from its top (`mineGap`).
    public static let mineInset: CGFloat = 2
    public static let mineAbove: CGFloat = 4
    /// The tint's gap to the capsule's top and bottom: 3.5 pt.
    public static var mineGap: CGFloat { height / 2 - emoteSide / 2 - mineAbove }
    /// The chevron's glass button (#3088): the emote art's square
    /// (`artSide`), so it reads as one of the row's slots.
    public static let expandSide: CGFloat = artSide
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
    /// Where the row's first column starts, on the rail and in the panel's
    /// grid alike (#3088, the owner: nothing moves between them): where the
    /// first slot's tint pill sits concentric with the capsule's round end
    /// — its round ends' centres on the vertical through the end's centre
    /// (`mineCornerRadius`). The columns share the rest of the width.
    public let rowStart: CGFloat

    /// `availableWidth`: the screen's width inside its margins.
    public init(emoteCount: Int, showsExpand: Bool, countLineHeight: CGFloat?, availableWidth: CGFloat) {
        self.emoteCount = max(0, emoteCount)
        self.showsExpand = showsExpand
        self.countLineHeight = countLineHeight
        let columns = Self.columns(availableWidth: availableWidth)
        let inner = availableWidth - 2 * Self.endPadding
        slotCount = columns
        guard inner > Self.minimumPitch else {
            pitch = Self.pitch
            rowStart = Self.endPadding
            width = 2 * Self.endPadding + pitch * CGFloat(columns)
            return
        }
        let cut = Self.cut(columns: columns, availableWidth: availableWidth, radius: Self.radius(countLineHeight))
        pitch = cut.pitch
        rowStart = cut.rowStart
        width = rowStart + Self.endPadding + pitch * CGFloat(columns)
    }

    /// The capsule's round end's radius with `countLineHeight`.
    private static func radius(_ countLineHeight: CGFloat?) -> CGFloat {
        (height + (countLineHeight.map { countGap + $0 - countTuck } ?? 0)) / 2
    }

    /// The pitch and the row's start for `columns` across `availableWidth`
    /// with a round end of `radius`. The tint pill is `pitch − 2·mineInset`
    /// wide, its round ends' radius the smaller of its half width and the
    /// end's radius less `mineGap` (concentric). Its round ends' centres on
    /// the end's centre: `rowStart = radius − pillRadius − mineInset`.
    /// - Concentric (no counts): `rowStart = mineGap − mineInset`, 1.5 pt,
    ///   the gap even all round.
    /// - The pill's radius its half width (the counts' line: a 29 pt end
    ///   wants a 25.5 pt pill, wider than a column): `rowStart = radius −
    ///   pitch / 2` — the first emote centred on the end's centre, as the
    ///   chevron is on the other end's — and the columns share the rest:
    ///   `pitch = (width − radius − endPadding) / (columns − ½)`.
    static func cut(
        columns: Int, availableWidth: CGFloat, radius: CGFloat
    ) -> (pitch: CGFloat, rowStart: CGFloat) {
        let count = CGFloat(columns)
        let centredPitch = (availableWidth - radius - endPadding) / max(0.5, count - 0.5)
        if centredPitch / 2 - mineInset < radius - mineGap {
            return (centredPitch, max(0, radius - centredPitch / 2))
        }
        let start = max(0, mineGap - mineInset)
        return ((availableWidth - start - endPadding) / count, start)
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

    /// The reacted tint pill's frame in slot `index` (capsule space, the row
    /// at its start): its column less `mineInset` a side, `mineGap` from
    /// the capsule's top and bottom.
    public func mineFrame(_ index: Int) -> CGRect {
        let minX = slotCentreX(index) - pitch / 2 + Self.mineInset
        return CGRect(
            x: minX, y: Self.mineGap, width: pitch - 2 * Self.mineInset, height: size.height - 2 * Self.mineGap
        )
    }

    /// The tint pill's round ends: concentric with the capsule's (its radius
    /// less `mineGap`) when the column is wide enough, else its half width.
    public var mineCornerRadius: CGFloat {
        min(cornerRadius - Self.mineGap, (pitch - 2 * Self.mineInset) / 2)
    }

    /// The row's length: every emote's column from `rowStart`, and the end
    /// padding.
    public var contentWidth: CGFloat {
        rowStart + pitch * CGFloat(emoteCount) + (showsExpand ? 0 : Self.endPadding)
    }

    /// The row's length under the whole capsule (#3088): on past the
    /// emotes by the chevron's column, so the last one scrolls out from
    /// under the chevron to the column before it — the same scroll range as
    /// the window before the chevron.
    public var rowContentWidth: CGFloat {
        contentWidth + (showsExpand ? pitch + Self.endPadding : 0)
    }

    /// The emotes' line: where Telegram's is, counts or none.
    public var emoteCentreY: CGFloat { Self.height / 2 }

    /// The capsule's corner radius: its rest height's half, kept while a
    /// pull stretches it into a taller rounded rectangle (Telegram's
    /// `min(23, height / 2)`), and by the card it grows into.
    public var cornerRadius: CGFloat { size.height / 2 }

    /// The capsule stretched `stretch` points by a pull (its own space: its
    /// top at 0, the rail's bottom kept by the overlay).
    public func capsuleSize(stretch: CGFloat) -> CGSize {
        CGSize(width: size.width, height: size.height + max(0, stretch))
    }

    /// Slot `index`'s centre along the row, scrolled to its start (the
    /// capsule's space then).
    public func slotCentreX(_ index: Int) -> CGFloat {
        rowStart + pitch * (CGFloat(index) + 0.5)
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

    /// The chevron's column, the button's touch: from the row's window to
    /// the capsule's end, its whole height (stretched by a pull).
    public func expandColumn(stretch: CGFloat = 0) -> CGRect {
        let start = emoteViewport.maxX
        return CGRect(x: start, y: 0, width: width - start, height: capsuleSize(stretch: stretch).height)
    }

    /// The chevron's glass button: in the last column, centred on the
    /// capsule's round end — its arc's centre — so the two are concentric,
    /// the same gap above, below and after it (#3088).
    public var expandFrame: CGRect { expandFrame(stretch: 0) }

    /// The chevron's button under a pull's `stretch`: a pill that tall more,
    /// its top kept — still concentric with the stretched capsule's corners.
    public func expandFrame(stretch: CGFloat) -> CGRect {
        let side = Self.expandSide
        let centre = CGPoint(x: width - cornerRadius, y: cornerRadius)
        return CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side + max(0, stretch))
    }

    /// The chevron's glyph: the pill's top square, leading the finger up
    /// (#3088; Telegram's arrow follows its stretch all the way down).
    public func expandGlyphFrame(stretch: CGFloat = 0) -> CGRect {
        let pill = expandFrame(stretch: stretch)
        return CGRect(x: pill.minX, y: pill.minY, width: pill.width, height: pill.width)
    }

    /// Whether `other` cuts its columns as this one does: the panel built
    /// for one serves the other (#3078).
    public func sharesCut(with other: ReactionRailLayout) -> Bool {
        slotCount == other.slotCount && pitch == other.pitch && size == other.size && showsExpand == other.showsExpand
    }
}

