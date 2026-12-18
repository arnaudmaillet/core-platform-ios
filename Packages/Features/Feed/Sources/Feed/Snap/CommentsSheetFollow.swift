import CoreGraphics
import DesignSystem
import QuartzCore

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

/// THE SHEET'S TOP WHEN THE FRAME IS SHOWN (measured on a device,
/// 2026-11-03): read at the display link's call, the presentation layer is
/// the sheet NOW, and the frame being built is shown a frame later — the
/// media a frame behind the sheet, the gap between them breathing with its
/// speed. While the sheet animates, its top is carried on to the moment the
/// frame is shown, never past where it is going.
///
/// - ⚠️ THE READING'S OWN TIME, NOT THE LINK'S (#3017, traced on the
///   simulator, 2026-12-18): the link's timestamp is its frame's, stale by as
///   long as the main thread was held. A 59 ms stall after the opening's
///   first frame read a speed ten times the sheet's, carried the top to the
///   rest and held it there: the media landed with the sheet half-way.
/// - ⚠️ ON THE APP'S PACE, ON ITS CURVE, NOT A STRAIGHT LINE (#3017, the
///   simulator, 2026-12-18): the contract's cubic (`SheetPace`) is 57 % of
///   the way by its second frame and slows hard after it — carried on at
///   that speed, the top was shown at 361 pt with the sheet at 609, and
///   held there (never back, below) for six frames: the media at its rest,
///   the sheet 250 pt under it. A leg on the pace (`Pace`) is carried on
///   along its own curve, from where the reading puts it on it.
/// - ⚠️ NEVER BACK ON THE WAY (measured, 2026-11-04): frames come at uneven
///   times, and the speed read from them with them — a top carried far
///   ahead one frame, less the next, went back (254, 276, 260 pt) and the
///   preview riding it shook. On the way to one end the shown top only goes
///   on towards it.
struct CommentsSheetTopPrediction {
    /// A leg on the app's pace: where the sheet's top started, and how long
    /// the leg takes.
    typealias Pace = (from: CGFloat, duration: TimeInterval)

    private var lastReading: (top: CGFloat, at: CFTimeInterval)?
    private var lastShown: (top: CGFloat, towards: CGFloat)?

    /// The top to draw for a sheet `drawn` where it is, on its way to
    /// `model`, read at `readAt`, the frame shown at `shownAt` (nil off the
    /// display link: the top as it is).
    mutating func shownTop(
        drawn: CGFloat, model: CGFloat, readAt: CFTimeInterval, shownAt: CFTimeInterval?, pace: Pace?
    ) -> CGFloat {
        defer { if shownAt != nil { lastReading = (drawn, readAt) } }
        guard let shownAt, abs(drawn - model) > 0.5 else {
            if abs(drawn - model) <= 0.5 { lastShown = nil }
            return drawn
        }
        let ahead: TimeInterval = max(0, shownAt - readAt)
        var shown: CGFloat
        let paceAhead: CGFloat = pace.map { CGFloat(ahead / max($0.duration, 0.001)) } ?? 0
        if let pace, pace.duration > 0,
           let onCurve = CommentsSheetFollow.paceTop(drawn: drawn, from: pace.from, to: model, ahead: paceAhead) {
            shown = onCurve
        } else {
            guard let last = lastReading, readAt > last.at else { return drawn }
            let speed: CGFloat = (drawn - last.top) / CGFloat(readAt - last.at)
            shown = drawn + speed * CGFloat(ahead)
        }
        shown = min(max(shown, min(drawn, model)), max(drawn, model))
        if let previous = lastShown, abs(previous.towards - model) < 0.5 {
            shown = model > drawn ? max(shown, min(previous.top, model)) : min(shown, max(previous.top, model))
        }
        lastShown = (shown, model)
        return shown
    }
}

extension CommentsSheetFollow {
    /// Where a sheet on the app's pace, `drawn` on its leg from `from` to
    /// `to`, stands `ahead` later (a share of the leg's duration), along the
    /// contract's curve. Nil before it has moved or once it has arrived.
    static func paceTop(drawn: CGFloat, from: CGFloat, to: CGFloat, ahead: CGFloat) -> CGFloat? {
        let travel: CGFloat = to - from
        guard abs(travel) > 1 else { return nil }
        let share: CGFloat = (drawn - from) / travel
        guard share > 0.001, share < 0.999 else { return nil }
        // The leg's time at that share: the curve only goes on, so halve.
        var low: CGFloat = 0
        var high: CGFloat = 1
        for _ in 0..<30 {
            let mid: CGFloat = (low + high) / 2
            if SheetPace.progress(atTime: mid) < share { low = mid } else { high = mid }
        }
        let time: CGFloat = min(1, (low + high) / 2 + max(0, ahead))
        return from + travel * SheetPace.progress(atTime: time)
    }
}
