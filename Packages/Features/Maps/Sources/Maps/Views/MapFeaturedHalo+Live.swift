import UIKit

/// The featured clip's surface through the grown marker's moves (#2610, the
/// owner, 2026-11-29: the clip plays as soon as the post is featured, its
/// playback independent of the animation).
///
/// ⚠️ ITS BOUNDS NEVER ANIMATE. A sample-buffer layer does not redraw its
/// video rect during an animated bounds change, so the surface is laid out
/// ONCE at the size it frames — the grown card's — centred in the card, and
/// only its TRANSFORM moves: a uniform scale that keeps it covering the
/// card, on the card's own timing. The card's animating bounds, which clip,
/// do the uncrop.
///
/// - At the 56 pt marker the scale is `max(56 / w, 56 / h)`: an aspect-fill
///   of the square, the crop the still cover shows — the swap from the
///   still to the live, whenever the clip draws, shows nothing.
/// - Through the spring the scale and the card's size move on one curve, so
///   the surface covers the card at every frame, the overshoot included.
/// - At rest it fills the card again the ordinary way (`restoreLive`).
extension MapFeaturedHalo {
    /// The uniform scale that lets a surface laid out at `framing` cover a
    /// card `card` big, centred. Pure.
    static func liveScale(card: CGSize, framing: CGSize) -> CGFloat {
        guard framing.width > 0, framing.height > 0 else { return 1 }
        return max(card.width / framing.width, card.height / framing.height)
    }

    /// Lays the surface out at `framing`, posed to cover the card as it is
    /// now — mid-move included (its presentation).
    static func layOutLive(on card: PinCardView, framing: CGSize) {
        let live = card.videoRenderView
        let now = card.layer.presentation()?.bounds.size ?? card.bounds.size
        stopPosing(live)
        live.autoresizingMask = []
        live.layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        live.transform = .identity
        live.bounds = CGRect(origin: .zero, size: framing)
        poseLive(on: card, at: now)
    }

    /// The surface's pose for a card `size` big: centred, scaled to cover
    /// it. Set inside the card's animation, it rides it.
    static func poseLive(on card: PinCardView, at size: CGSize) {
        let live = card.videoRenderView
        guard live.autoresizingMask.isEmpty else { return }
        let scale = liveScale(card: size, framing: live.bounds.size)
        live.transform = CGAffineTransform(scaleX: scale, y: scale)
        live.center = CGPoint(x: size.width / 2, y: size.height / 2)
    }

    /// Drops the surface's pose animations — never its reveal fade, which
    /// may be under way (the clip drawing late, at the settle).
    private static func stopPosing(_ live: UIView) {
        for key in ["transform", "position", "bounds", "anchorPoint"] { live.layer.removeAnimation(forKey: key) }
    }

    /// Back to the card's own layout: full-bleed, top-left anchored like its
    /// other pictures (`PinCardView`'s register rule).
    static func restoreLive(on card: PinCardView) {
        let live = card.videoRenderView
        guard live.autoresizingMask.isEmpty else { return }
        stopPosing(live)
        live.transform = .identity
        live.layer.anchorPoint = .zero
        live.frame = CGRect(origin: .zero, size: card.bounds.size)
        live.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }
}
