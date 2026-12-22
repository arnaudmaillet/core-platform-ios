import UIKit

/// The preview's flight (#3086): the post's picture lifts off the page into
/// the preview over the rail, and goes back onto it at the close — the
/// owner: « transitionner de façon cohérente entre le média du post et la
/// copie du preview ».
///
/// - **Opening**: the copy starts pixel for pixel over the page's picture —
///   the window it shows through, the corner it has there — and flies to its
///   rest as the blur and the dim come in.
/// - **Closing**: the reverse; the blur and the dim hold a moment, so the
///   page's own picture, uncovered as the copy leaves its rest, is seen
///   blurred, then leave as the copy comes home, and the copy lands on a
///   page that is sharp again.
/// - **The page's chrome over its picture** (the strip, the caption, the
///   author line): the copy is the bare picture, so it fades in over the
///   page's first frames — the chrome going with the blur — and out once
///   home, the chrome coming back, over the same pixels: no pop.
/// - **Interruptible**: every leg is one spring written as a pose
///   (`ReactionPreviewView.pose`), with no `beginFromCurrentState`: UIKit's
///   additive animations carry the running one on, so a close caught
///   mid-lift — or the panel caught mid-lift — turns round from where the
///   copy stands, at the speed it had.
/// - **Reduce Motion**: no flight; the preview fades in at its rest and out
///   where it stands.
extension ReactionRailOverlay {
    /// The lift's spring: a little longer than the rail's unfurl, so the
    /// copy settles as the rail does (~0.4 s after the press).
    public static let liftResponse: TimeInterval = 0.36
    /// The way back, Telegram's close a little stretched (its message is
    /// home ~0.25 s after the tap).
    public static let landResponse: TimeInterval = 0.3
    /// The copy's fade in at the lift, over the page's own picture.
    static let liftFade: TimeInterval = 0.08
    /// The close: the blur and the dim hold, then leave as the copy comes
    /// home (90 % of the way at 0.17 s)…
    static let landBackdropDelay: TimeInterval = 0.1
    static let landBackdropDuration: TimeInterval = 0.17
    /// …and the copy fades into the page's picture once home (95 % of the
    /// way at 0.22 s), the page's chrome coming back.
    static let handOverDelay: TimeInterval = 0.22
    static let handOverFade: TimeInterval = 0.1

    /// Lifts `content` from the page to `rest` (the overlay's space).
    func lift(_ content: ReactionPreviewContent?, to rest: CGRect?, reducesMotion: Bool) {
        preview.layer.removeAllAnimations()
        preview.picture.layer.removeAllAnimations()
        guard let content, let rest else {
            releasePreview()
            return
        }
        previewContent = content
        previewRest = rest
        preview.hold(content.view, restSize: rest.size)
        preview.alpha = 1
        if reducesMotion {
            poseAtRest(rest)
            preview.alpha = 0
            UIView.animate(withDuration: ReactionRailUnfurl.fadeDuration, delay: 0, options: [.curveEaseOut]) {
                self.preview.alpha = 1
            }
            return
        }
        UIView.performWithoutAnimation {
            poseOnPage(content)
            preview.alpha = 0
        }
        UIView.animate(withDuration: Self.liftFade, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.preview.alpha = 1
        }
        UIView.animate(
            springDuration: Self.liftResponse, bounce: 0, initialSpringVelocity: 0, delay: 0,
            options: [.allowUserInteraction]
        ) {
            self.poseAtRest(rest)
        }
    }

    /// The preview where the page shows its picture.
    func poseOnPage(_ content: ReactionPreviewContent) {
        preview.pose(
            visible: host.convert(content.visibleFrame, from: nil as UIView?),
            whole: host.convert(content.pictureFrame, from: nil as UIView?),
            corner: content.cornerRadius
        )
    }

    /// The preview at `frame`, the whole picture in it, the rest's corner.
    func poseAtRest(_ frame: CGRect) {
        preview.pose(visible: frame, whole: frame, corner: previewContent?.restCornerRadius ?? 0)
    }

    /// The preview with the full panel up at `card` (#3078): out of its way.
    func previewFrame(abovePanel card: CGRect) -> CGRect? {
        guard let rest = previewRest, let window = host.window else { return nil }
        return ReactionPreviewLayout.abovePanel(
            rest: rest, card: card, in: host.bounds, safeTop: window.safeAreaInsets.top
        )
    }

    /// The close's backdrop and flight, `completion` once the copy is home
    /// (at once when not `animated`).
    func land(animated: Bool, completion: @escaping () -> Void) {
        guard animated else {
            preview.layer.removeAllAnimations()
            preview.picture.layer.removeAllAnimations()
            blur.setStrength(0)
            dim.alpha = 0
            completion()
            return
        }
        guard let content = previewContent, preview.holdsCopy, !reducesMotion() else {
            let fade = ReactionRailUnfurl.closeDuration
            blur.tween(to: 0, duration: fade)
            UIView.animate(withDuration: fade, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
                self.dim.alpha = 0
                self.preview.alpha = 0
            } completion: { _ in
                completion()
            }
            return
        }
        // The backdrop holds, then leaves as the copy comes home: never over
        // a page still blurred when it is taken away.
        blur.tween(to: 0, duration: Self.landBackdropDuration, delay: Self.landBackdropDelay)
        UIView.animate(
            withDuration: Self.landBackdropDuration, delay: Self.landBackdropDelay,
            options: [.curveEaseOut, .beginFromCurrentState]
        ) {
            self.dim.alpha = 0
        }
        // Home once both the flight and the hand-over have ended.
        let home = Countdown(2, then: completion)
        UIView.animate(
            withDuration: Self.handOverFade, delay: Self.handOverDelay,
            options: [.curveEaseIn, .beginFromCurrentState, .allowUserInteraction]
        ) {
            self.preview.alpha = 0
        } completion: { _ in
            home.tick()
        }
        UIView.animate(
            springDuration: Self.landResponse, bounce: 0, initialSpringVelocity: 0, delay: 0,
            options: [.allowUserInteraction]
        ) {
            self.poseOnPage(content)
        } completion: { _ in
            home.tick()
        }
    }

    /// The copy given back: the host ends what it draws (`onDismiss`).
    func releasePreview() {
        preview.layer.removeAllAnimations()
        preview.picture.layer.removeAllAnimations()
        preview.release()
        previewContent = nil
        previewRest = nil
        preview.alpha = 1
    }

    #if DEBUG
    /// The preview's window and the whole picture in it, in the window's
    /// space, as the model has them (an animation's end). Tests.
    public var debugPreviewFrame: CGRect? { previewContent == nil ? nil : preview.frame }
    public var debugPreviewPictureFrame: CGRect? {
        guard previewContent != nil else { return nil }
        return preview.convert(preview.picture.frame, to: host)
    }
    /// The preview's corner now. Tests.
    public var debugPreviewCorner: CGFloat { preview.layer.cornerRadius }
    /// The copy the preview holds. Tests.
    public var debugPreviewCopy: UIView? { preview.picture.subviews.first }
    /// Where the preview rests over the rail. Tests.
    public var debugPreviewRest: CGRect? { previewRest }
    /// The poses written since the copy was held, in the overlay's space —
    /// the window's, which it covers — the lift's start first, then each
    /// leg's target. Tests.
    public var debugPreviewPoses: [(visible: CGRect, whole: CGRect, corner: CGFloat)] {
        preview.debugPoses.map { ($0.visible, $0.whole, $0.corner) }
    }
    #endif
}

/// Runs its work once it has been ticked as many times as it was told.
@MainActor
private final class Countdown {
    private var left: Int
    private var work: (() -> Void)?

    init(_ count: Int, then work: @escaping () -> Void) {
        left = count
        self.work = work
    }

    func tick() {
        left -= 1
        guard left <= 0, let work else { return }
        self.work = nil
        work()
    }
}
