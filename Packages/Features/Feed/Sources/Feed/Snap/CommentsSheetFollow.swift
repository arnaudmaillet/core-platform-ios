import CoreGraphics

/// THE MEDIA IS A PURE FUNCTION OF THE SHEET'S POSITION (#3017, the owner
/// 2026-12-18): in every frame, both ways, whatever the sheet's pace — UIKit's
/// spring or the app's (`SheetPace`, #3018) — the media under the comments
/// sheet stands where the sheet's top says, with no clock of its own.
///
/// ⚠️ WHAT IT REPLACED, measured on the owner's films (Instagram, TikTok, ours):
/// - **On the way in, the media lagged and the sheet climbed over it.** Its
///   room was read from the sheet's CURRENT top while its share of the way
///   was the sheet's too: two factors that both start near nothing, so the
///   media converged quadratically — 9 % of the sheet's travel left a 9:16
///   clip at 97 % of its size, its bottom ~47 pt under the rising sheet. It
///   now shrinks into the room above the RESTING sheet (`roomBottom`), and
///   its bottom rides the sheet's top from the first frame.
/// - **On the way out, it reached full width early and landed late.** Its
///   window grew in the card's coordinates while the card shrank, so the
///   picture's width on the screen was a product of two moves and stood near
///   full width half-way (`window(from:to:progress:)` now moves on the
///   screen, edge by edge); then a timer of its own carried it on after the
///   sheet had gone, and the page's interface waited for that timer
///   (`CommentsSheetLanding` now follows the sheet alone).
enum CommentsSheetFollow {
    /// The share of the sheet's travel over which the gap between the
    /// media's bottom and the sheet's top opens: none at the screen's bottom
    /// edge, where both start, the whole gap by a tenth of the way.
    static let gapOpensOver: CGFloat = 0.1
    /// The share of the media's way over which the page's interface fades:
    /// out over the first 30 % of an opening, back over the last 30 % of a
    /// close — the same curve, both ways.
    static let interfaceSpan: CGFloat = 0.3

    /// The media's share of its way, 0 the page at rest, 1 in its room above
    /// the resting sheet, for the sheet's top at `top`: its bottom stands
    /// `gap` above the sheet's top all the way (the gap opening over the
    /// first `gapOpensOver` of the travel), so it moves with the sheet frame
    /// for frame, from the first one.
    ///
    /// - Parameters:
    ///   - restTop: where the sheet's top rests (the collapsed detent's).
    ///   - gap: between the media's bottom and the sheet's top at rest.
    static func progress(sheetTop top: CGFloat, screenHeight: CGFloat, restTop: CGFloat, gap: CGFloat) -> CGFloat {
        let travel: CGFloat = screenHeight - restTop
        guard travel > 1 else { return top < screenHeight ? 1 : 0 }
        let sheet: CGFloat = min(1, max(0, (screenHeight - top) / travel))
        let opened: CGFloat = gap * min(1, sheet / gapOpensOver)
        return min(1, max(0, (screenHeight - top + opened) / (travel + gap)))
    }

    /// The page's interface hidden at the media's `progress`, 0 shown, 1
    /// hidden: gone by `interfaceSpan` of the way, so it is fully back by
    /// the frame the sheet leaves, with no pop.
    static func interfaceHidden(progress: CGFloat) -> CGFloat {
        let share: CGFloat = min(max(0, progress / interfaceSpan), 1)
        return share * share * (3 - 2 * share)
    }

    /// The top of the sheet the media's room is measured above: the resting
    /// sheet's while the sheet climbs to it, the sheet's own once above it
    /// (pulled up, raised by the keys), where the media shrinks on with the
    /// room left.
    static func roomBottom(sheetTop top: CGFloat, restTop: CGFloat) -> CGFloat {
        min(top, restTop)
    }

    /// The media's window ON THE SCREEN at `progress`: from where the page
    /// shows the picture (`start`) to where its cut lands (`landed`), edge by
    /// edge — its width and height change monotonically, in step with the
    /// sheet, and it is full width only when the sheet has gone.
    static func window(from start: CGRect, to landed: CGRect, progress: CGFloat) -> CGRect {
        let share: CGFloat = min(max(0, progress), 1)
        return CGRect(
            x: start.minX + (landed.minX - start.minX) * share,
            y: start.minY + (landed.minY - start.minY) * share,
            width: start.width + (landed.width - start.width) * share,
            height: start.height + (landed.height - start.height) * share
        )
    }

    /// `screen` (a rect in the card's superview) in the card's own
    /// coordinates, the card scaled by `scale` about its centre (`center`, in
    /// the superview; `mid`, its bounds' middle) and moved by `move`: what
    /// its mask draws to show `screen` on the screen.
    static func cardRect(
        of screen: CGRect, center: CGPoint, mid: CGPoint, scale: CGFloat, move: CGPoint
    ) -> CGRect {
        let safeScale: CGFloat = max(scale, 0.0001)
        let x: CGFloat = mid.x + (screen.minX - center.x - move.x) / safeScale
        let y: CGFloat = mid.y + (screen.minY - center.y - move.y) / safeScale
        return CGRect(x: x, y: y, width: screen.width / safeScale, height: screen.height / safeScale)
    }

    /// `card` (a rect in the card's coordinates) where the card scaled by
    /// `scale` about its centre and moved by `move` shows it: the inverse
    /// of `cardRect(of:center:mid:scale:move:)`.
    static func screenRect(
        of card: CGRect, center: CGPoint, mid: CGPoint, scale: CGFloat, move: CGPoint
    ) -> CGRect {
        CGRect(
            x: center.x + move.x + (card.minX - mid.x) * scale,
            y: center.y + move.y + (card.minY - mid.y) * scale,
            width: card.width * scale, height: card.height * scale
        )
    }
}
