import UIKit

// ONE CAPSULE FOR THE ATTACHMENTS AND THE OWN BUBBLE (#2677, the owner,
// 2026-12-02): `[avatar][field][🖼 ☺]`. The glass column (`SnapGlassColumn`)
// draws a single capsule holding every entry's glyph AND the own bubble's
// place, so the two read as one container; while the reader writes, the
// entries fold into the own bubble — which turns to Send in place and never
// moves — and the field widens into the room. Was #2344's capsule `sm`
// before a bubble of its own.
//
// The column draws the own bubble's glass while it shows (`ownBubble
// WearsColumnGlass`): the composer's own bubble then wears a plain face over
// it — two glasses on one spot would read as a doubled bubble. A voice hold
// (the grown, prominent bubble) and an own bubble stepped aside take the
// glass back: the column's anchor retracts to a point under it, as before.
extension CommentsInputBar {
    /// The column's shapes for a state, in its bounds (`width` wide, `side`
    /// tall): the own bubble's place at the trailing end and, while the
    /// entries show, the entries right before it in the row's order — ONE
    /// run, so one capsule covers them all. Pure, for tests.
    static func attachmentShapes(
        ids: [String], shows: Bool, width: CGFloat, side: CGFloat, rightToLeft: Bool
    ) -> [[SnapGlassColumn.Slot]] {
        let anchor = SnapGlassColumn.Slot(
            id: ownBubbleAnchorID, frame: CGRect(x: rightToLeft ? 0 : width - side, y: 0, width: side, height: side)
        )
        guard shows, !ids.isEmpty else { return [[anchor]] }
        let count = CGFloat(ids.count)
        let entries = ids.enumerated().map { index, id in
            let i = CGFloat(index)
            let x = rightToLeft ? side + (count - 1 - i) * side : width - side - (count - i) * side
            return SnapGlassColumn.Slot(id: id, frame: CGRect(x: x, y: 0, width: side, height: side))
        }
        return [entries + [anchor]]
    }

    /// Whether the column draws the own bubble's glass: a host with entries,
    /// the bubble neither held for a voice nor stepped aside.
    var ownBubbleWearsColumnGlass: Bool {
        attachmentColumn != nil && !voiceHolding && !rowActionStepsAside
    }

    /// The own bubble's face before its glyph: plain over the column's glass,
    /// the prominent glass while held, its own glass otherwise.
    func ownBubbleBaseFace() -> UIButton.Configuration {
        // On the tray (#2783) no glass: a plain glyph, and the held mic on a
        // solid disc of the button's tint, as the prominent glass wore it.
        if material == .tray { return voiceHolding ? .filled() : .plain() }
        if voiceHolding { return .prominentGlass() }
        return ownBubbleWearsColumnGlass ? .plain() : .glass()
    }

    /// The column's anchor: drawn (the capsule's end) while the column wears
    /// the own bubble's glass, retracted to a point under the bubble's own
    /// glass otherwise.
    func applyOwnBubbleCover() {
        attachmentColumn?.setCover(Self.ownBubbleAnchorID, amount: ownBubbleWearsColumnGlass ? 0 : 1)
    }
}
