import UIKit

/// The preview's flight (#3086) and everything that moves with it (#3088):
/// the post's picture lifts off the page into the preview over the rail,
/// and goes back onto it at the close — the owner: « transitionner de façon
/// cohérente entre le média du post et la copie du preview ».
///
/// - **One share, one spring** (`presence`, `ReactionPace`): the copy's
///   window, its picture and its corner run from where the page shows the
///   picture (0) to its rest (1); the blur and the dim, the rail's fade and
///   drop, and the copy's own opacity are functions of the same share
///   (`ReactionPresence`), written on the same frame (`render`).
/// - **The page's interface over its picture** (the strip, the caption,
///   the author line, the comment field): the copy is the bare picture, so
///   it covers them while it is up; it fades into the page's own picture
///   over the last 30 % of the way home — the interface appearing under it
///   while it lands — and in over the first 30 % of the way up. The rail
///   leaves from 55 % to 5 % of the share: there is always the rail or the
///   interface on screen (the owner's recording: neither for a few frames,
///   then the interface popping in).
/// - **Interruptible**: the share is taken over where it stands — a close
///   caught mid-lift turns round at the speed the copy had, a finger takes
///   it at any frame (`+Back`).
/// - **Reduce Motion**: no flight; the preview fades in at its rest and out
///   where it stands, the rail with it.
extension ReactionRailOverlay {
    /// The host's `content` held for a flight to `rest` (the overlay's
    /// space); none to lift without either.
    func hold(_ content: ReactionPreviewContent?, at rest: CGRect?) {
        guard let content, let rest else {
            releasePreview()
            return
        }
        previewContent = content
        previewRest = rest
        preview.hold(content.view, restSize: rest.size)
    }

    /// Every part where the shares say: the backdrop, the rail, the panel,
    /// the copy.
    func render() {
        let share = presence.value
        let backdrop = ReactionPresence.backdrop(share)
        blur.setStrength(backdrop)
        dim.alpha = backdrop
        let shown = motionReduced ? backdrop : ReactionPresence.railAlpha(share)
        layoutRail(dropped: motionReduced ? 0 : ReactionPresence.railOffset(share))
        renderPanel(shown: shown)
        posePreview(share)
    }

    /// The rail at its rest, a pull's stretch rising from its bottom toward
    /// the preview, `dropped` lower.
    func layoutRail(dropped: CGFloat) {
        let size = rail.railSize
        rail.frame = CGRect(
            x: railRest.minX, y: railRest.maxY - size.height + dropped, width: size.width, height: size.height
        )
    }

    /// Where the preview stands up (`presence` 1): its rest, risen with a
    /// pull's stretch; out of the panel's way as it grows.
    var previewUp: CGRect? {
        guard let rest = previewRest else { return nil }
        let risen = rest.offsetBy(dx: 0, dy: -rail.stretch)
        guard let pose = panelPose else { return risen }
        let start = pose.previewFrom ?? risen
        guard let end = pose.previewTo else { return start }
        return ReactionPresence.mix(start, end, motionReduced ? 1 : panelShare.value)
    }

    /// The copy `share` of the way from the page's picture to its place up.
    private func posePreview(_ share: CGFloat) {
        guard let content = previewContent, let up = previewUp else { return }
        let corner = content.restCornerRadius
        guard !motionReduced else {
            preview.pose(visible: up, whole: up, corner: corner)
            preview.alpha = ReactionPresence.backdrop(share)
            return
        }
        let visible = host.convert(content.visibleFrame, from: nil as UIView?)
        let whole = host.convert(content.pictureFrame, from: nil as UIView?)
        preview.pose(
            visible: ReactionPresence.mix(visible, up, share), whole: ReactionPresence.mix(whole, up, share),
            corner: content.cornerRadius + (corner - content.cornerRadius) * share
        )
        preview.alpha = ReactionPresence.copyAlpha(share)
    }

    /// The preview with the full panel up at `card` (#3078): out of its way.
    func previewFrame(abovePanel card: CGRect) -> CGRect? {
        guard let rest = previewRest, let window = host.window else { return nil }
        return ReactionPreviewLayout.abovePanel(
            rest: rest, card: card, in: host.bounds, safeTop: window.safeAreaInsets.top
        )
    }

    /// The copy given back: the host ends what it draws (`onDismiss`).
    func releasePreview() {
        preview.release()
        previewContent = nil
        previewRest = nil
        preview.alpha = 1
    }

    #if DEBUG
    /// The preview's window and the whole picture in it, in the window's
    /// space, as they stand. Tests.
    public var debugPreviewFrame: CGRect? { previewContent == nil ? nil : preview.frame }
    public var debugPreviewPictureFrame: CGRect? {
        guard previewContent != nil else { return nil }
        return preview.convert(preview.picture.frame, to: host)
    }
    /// The preview's corner and opacity now. Tests.
    public var debugPreviewCorner: CGFloat { preview.layer.cornerRadius }
    public var debugPreviewAlpha: CGFloat { preview.alpha }
    /// The copy the preview holds. Tests.
    public var debugPreviewCopy: UIView? { preview.picture.subviews.first }
    /// Where the preview rests over the rail. Tests.
    public var debugPreviewRest: CGRect? { previewRest }
    /// The poses written since the copy was held, in the overlay's space —
    /// the window's, which it covers — one a frame: the lift's start first,
    /// the last where it stands. Tests.
    public var debugPreviewPoses: [(visible: CGRect, whole: CGRect, corner: CGFloat)] {
        preview.debugPoses.map { ($0.visible, $0.whole, $0.corner) }
    }
    #endif
}
