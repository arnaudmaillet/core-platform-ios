import UIKit

/// How tightly the shared person row (`PersonListCell`) is packed: the two
/// named densities, each defined once, here (#2853).
///
/// ⚠️ **A HOST PICKS A DENSITY, NEVER A HEIGHT.** The per-host
/// `minimumRowHeight` deleted on 2026-08-06 does not come back: every number
/// a row is laid out to lives in this type, and a list says which of the two
/// it is.
///
/// - `standard` — every people list (#2420, the owner 2026-11-13): a 56 pt
///   face in a 72 pt row, measured on Instagram's and TikTok's people lists.
///   There the person IS the content.
/// - `compact` — Search's resting and typing lists (#2853, the owner
///   2026-12-11): shortcuts, scanned rather than read, so density wins. A
///   40 pt slot, 56 pt person rows, 48 pt one-line rows for the rest (a
///   query, a hashtag, "See more") — TikTok's search list, measured on the
///   same 440 pt iPhone.
///
/// Type is the same in both; both grow with Dynamic Type, text-bound, by
/// widening the text column's pins (`PersonListCell.configure`).
public enum PersonRowDensity: Equatable, Sendable {
    case standard
    case compact

    /// The leading slot's side: a face fills it, and every row of the list
    /// reserves it, so the text starts on one margin whatever the row holds.
    public var slot: CGFloat {
        switch self {
        case .standard: 56
        case .compact: 40
        }
    }

    /// The disc a row that is not a person wears (a query's clock, a
    /// completion's magnifier, a hashtag), centred in the slot. Compact's is
    /// smaller than the face, as on TikTok: a glyph needs less ground than a
    /// face does.
    public var glyphDisc: CGFloat {
        switch self {
        case .standard: slot
        case .compact: 32
        }
    }

    /// From the slot to the text.
    public var textGap: CGFloat {
        switch self {
        case .standard: Spacing.lg
        case .compact: Spacing.md
        }
    }

    /// The least air above and below the text column: what a row keeps once
    /// its text outgrows the slot (the larger text sizes).
    public var textMargin: CGFloat {
        switch self {
        case .standard: Spacing.md
        case .compact: Spacing.sm
        }
    }

    /// The gap between the name and the handle line.
    ///
    /// Tighter than the `Spacing` scale's smallest step on purpose: these two
    /// lines are one statement about one person, and the gap only has to keep
    /// the descenders of the name off the handle.
    public static let lineSpacing: CGFloat = 2

    /// The air above and below the slot, for a row of `lines` lines of type.
    ///
    /// `standard` lands every row on one pitch, whatever it holds (#2420): a
    /// remembered query's row is as tall as a person's. `compact` does not:
    /// one line is 48 (4 pt round the 40 pt slot), two are 56 (8 pt round it).
    /// A person's row is always laid out for two (`reservedLines`).
    func slotAir(lines: Int) -> CGFloat {
        switch self {
        case .standard: Spacing.sm
        case .compact: lines > 1 ? Spacing.sm : Spacing.xs
        }
    }

    /// The lines a row's HEIGHT is laid out for, whatever it shows now.
    ///
    /// ⚠️ **A PERSON'S ROW IS ONE HEIGHT, WITH OR WITHOUT ITS SECOND LINE**
    /// (#2853, the owner 2026-12-12). The handle or the context ("Following",
    /// "N followers") often lands a beat after the row, and a compact row that
    /// grew from 48 to 56 when it did moved the face and pushed every row
    /// below down 8 pt. So a person reserves the second line from the first
    /// frame (56 pt), its name centred until the line arrives
    /// (`PersonListCell`). A row that is not a person never gets a second
    /// line, so it keeps its own one-line height (48). `standard` reserves
    /// two for every row already (#2420).
    public func reservedLines(_ lines: Int, for subject: PersonRowContent.Subject) -> Int {
        self == .standard || subject == .person ? 2 : min(max(lines, 1), 2)
    }

    /// The row's height for `lines` lines of type (one or two) at `traits`'
    /// text size (nil: the app's): the slot and its air, or the text and its
    /// margins if that is taller — a row grows, it never crops its text.
    ///
    /// `standard` measures two lines for every row, so a one-line row grows
    /// with the person rows beside it and the list keeps one pitch.
    @MainActor
    public func rowHeight(lines: Int, compatibleWith traits: UITraitCollection? = nil) -> CGFloat {
        let measured = self == .standard ? 2 : min(max(lines, 1), 2)
        return max(
            slot + slotAir(lines: lines) * 2,
            ceil(Self.textHeight(lines: measured, compatibleWith: traits) + textMargin * 2)
        )
    }

    /// What to inset above and below `contentHeight` to land a row of
    /// `lines` lines on `rowHeight(lines:)` — for a row of this list that is
    /// not a `PersonListCell` ("See more").
    @MainActor
    public func verticalInset(forContentHeight contentHeight: CGFloat, lines: Int = 1) -> CGFloat {
        max(textMargin, (rowHeight(lines: lines) - contentHeight) / 2)
    }

    /// The text column's height: the name, and the handle line under it.
    @MainActor
    static func textHeight(lines: Int, compatibleWith traits: UITraitCollection? = nil) -> CGFloat {
        let name = UIFont.appFont(forTextStyle: .headline, compatibleWith: traits).lineHeight
        guard lines > 1 else { return name }
        return name + lineSpacing + UIFont.appFont(forTextStyle: .subheadline, compatibleWith: traits).lineHeight
    }
}
