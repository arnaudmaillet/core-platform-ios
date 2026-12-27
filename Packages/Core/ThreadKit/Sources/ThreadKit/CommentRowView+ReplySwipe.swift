import CoreNavigation
import DesignSystem
import ObjectiveC
import UIKit
import VoiceKitUI

/// SWIPE LEFT ON A COMMENT OR A MESSAGE TO REPLY (#3043, the owner
/// 2026-12-19), ahead of every other swipe on the screen. A tap no longer
/// replies.
///
/// ```
///  (◯) Ava · 2h                        ←──── finger
///      Weekend build log…   ↩︎
/// ```
///
/// ONE gesture, here, for every host: the comments sheet and the text page
/// (`CommentCell`), the conversation (`ThreadRowCell`). No host, sheet or
/// screen writes swipe code for it; a host only says whether the row can be
/// answered, by setting `onReply` (nil: it cannot).
///
/// Who owns the drag: the row claims one that starts on it, outside the
/// trailing edge strip (`PagedScreenDismissalPolicy.edgeZone`, 28 pt), mostly
/// horizontal and leftward, on a row that can be answered. The claim reaches
/// the gesture contract as content that owns its drag (decision 0018, level
/// 2): `SwipeContentClaiming` for the screen's stages (`SwipeStageArbiter`
/// declines it), `HorizontalDragClaiming` for the comments' tabs pager (it
/// yields). Anything else passes through unchanged: a vertical drag stays the
/// list's, a drag from the edge strip opens the profile as before.
///
/// Under the finger: the row follows with resistance, its travel capped; the
/// reply arrow grows in at its trailing side; at the threshold it takes its
/// filled face and one light impact plays (again only after falling back
/// under it). Released past it, the reply is armed (`onReply`) and the row
/// springs home; short of it, or cancelled, it springs home and nothing
/// happens. Reduce Motion: no overshoot, and the arrow fades instead of
/// growing.
///
/// Never a gesture alone (#2840): "Reply" heads the comment menu
/// (`replyMenuElements`) and is a VoiceOver custom action on every row that
/// can be answered.
extension CommentRowView {
    /// Whether the row can be answered now: its host wired a reply, and it is
    /// not on its way or failed (a delivery shows).
    public var canReply: Bool { onReply != nil && delivery == nil }

    /// The reply swipe, made on first use.
    var replySwipe: CommentReplySwipe {
        if let swipe = objc_getAssociatedObject(self, &CommentReplySwipe.key) as? CommentReplySwipe { return swipe }
        let swipe = CommentReplySwipe(row: self)
        objc_setAssociatedObject(self, &CommentReplySwipe.key, swipe, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return swipe
    }

    /// Puts the swipe on `surface` (the cell's content view, where the arrow
    /// stands still) and moves `content` under the finger: the row in a
    /// comment's cell, the whole message (its photo, voice or post under the
    /// row) in a conversation's. A row no cell attaches — a caption, a peek,
    /// a preview — has no swipe.
    public func attachReplySwipe(to surface: UIView, moving content: UIView) {
        replySwipe.attach(surface: surface, moving: content)
    }

    /// A recycled row: back at rest, at once.
    func resetReplySwipe() {
        (objc_getAssociatedObject(self, &CommentReplySwipe.key) as? CommentReplySwipe)?.reset()
    }

    /// ⚠️ A TAP NO LONGER REPLIES (#3043): the row's tap begins only to send a
    /// failed comment or message again. Otherwise it stands aside, and the
    /// stream's own tap takes the touch — it puts the keys away when they
    /// are up. The avatar, the ♥, the quote and the voice keep their own.
    ///
    /// UIView's own question (one selector with the delegate's), asked of the
    /// recognisers on the row.
    override public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer.view === self, gestureRecognizer is UITapGestureRecognizer,
              gestureRecognizer.delegate === self else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        return onRetry != nil
    }

    /// "Reply", heading the comment menu when the row can be answered. The
    /// message menu takes the same action (`replyAction`).
    func replyMenuElements() -> [UIMenuElement] {
        guard canReply, let onReply else { return [] }
        return [Self.replyAction { onReply() }]
    }

    /// The Reply action, one glyph and one title for the comment menu and the
    /// message menu.
    public static func replyAction(_ handler: @escaping () -> Void) -> UIAction {
        UIAction(title: CommentReplySwipe.replyTitle, image: AppSymbol.replyArrow.image(role: .control)) { _ in
            handler()
        }
    }

    /// The VoiceOver custom action, on every row that can be answered.
    func refreshReplyAccessibility() {
        guard onReply != nil else {
            accessibilityCustomActions = nil
            return
        }
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(
                name: CommentReplySwipe.replyTitle, image: AppSymbol.replyArrow.image(role: .control)
            ) { [weak self] _ in
                guard let self, canReply else { return false }
                onReply?()
                return true
            }
        ]
    }
}

// MARK: - The claim (decision 0018, level 2)

extension CommentRowView: HorizontalDragClaiming {
    /// The comments' tabs pager yields a leftward drag that starts on a row
    /// it can answer (`HorizontalPagerScrollView.shouldYield`), but not one
    /// that started in the trailing edge strip.
    public func claimsHorizontalDrag(velocity: CGPoint) -> Bool {
        replySwipe.claims(velocity: velocity)
    }
}

/// The reply swipe's pan, which declares its claim to the gesture contract:
/// the screen's stages never see a drag the row owns (`SwipeStageArbiter`
/// asks `SwipeContent.isClaimed`, which finds it on the view under the
/// finger or one of its ancestors).
final class CommentReplyPan: UIPanGestureRecognizer, SwipeContentClaiming {
    weak var swipe: CommentReplySwipe?

    /// A leftward drag from the interior, on a row that can be answered.
    /// The edge strip is a slot of its own (the profile, even over a comment).
    func claimsSwipe(_ slot: SwipeSlot, at point: CGPoint, in space: UIView) -> Bool {
        slot == .leftward && (swipe?.takesTouch ?? false)
    }
}

/// The reply swipe's drag, arrow and feel. One per row.
@MainActor
final class CommentReplySwipe: NSObject, UIGestureRecognizerDelegate {
    static var key: UInt8 = 0
    static let replyTitle = "Reply"

    /// The row's travel at which a release replies.
    nonisolated static let threshold: CGFloat = 56
    /// The row never travels further than this.
    nonisolated static let maximumTravel: CGFloat = 80
    /// How much of the finger's travel the row follows: the resistance.
    nonisolated static let resistance: CGFloat = 0.6
    /// The arrow's side and its gap to the trailing edge.
    static let arrowSide: CGFloat = 26
    static let arrowInset: CGFloat = 20

    let pan = CommentReplyPan()
    private weak var row: CommentRowView?
    private weak var surface: UIView?
    private weak var content: UIView?
    private let arrow = UIImageView()
    /// The owner's light impact at the threshold (#3043): the role the main
    /// screens' swipe plays when a screen changes under the finger.
    private let feedback = PullThresholdFeedback(role: .step)
    /// Where the current touch started, in the window: the edge strip test.
    private var touchOrigin: CGPoint?
    /// Whether the current touch is one the row may take: on a row that can
    /// be answered, and not on what keeps its own drag (a voice's seek).
    private(set) var takesTouch = false
    /// The row's travel now, 0 at rest.
    private(set) var travel: CGFloat = 0

    init(row: CommentRowView) {
        self.row = row
        super.init()
        pan.addTarget(self, action: #selector(handlePan(_:)))
        pan.swipe = self
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        arrow.contentMode = .center
        arrow.tintColor = .secondaryLabel
        arrow.isUserInteractionEnabled = false
        arrow.isAccessibilityElement = false
        arrow.alpha = 0
    }

    /// Puts the pan on `surface` and moves `content` under the finger.
    func attach(surface: UIView, moving content: UIView) {
        pan.view?.removeGestureRecognizer(pan)
        surface.addGestureRecognizer(pan)
        self.surface = surface
        self.content = content
        surface.addSubview(arrow)
    }

    // MARK: - The decision (pure, for tests)

    /// Whether a drag the row can answer, moving at `velocity`, that started
    /// `trailingGap` points from the screen's trailing edge, is the row's.
    nonisolated static func claims(velocity: CGPoint, trailingGap: CGFloat, canReply: Bool) -> Bool {
        canReply && velocity.x < 0 && abs(velocity.x) > abs(velocity.y)
            && trailingGap > PagedScreenDismissalPolicy.edgeZone
    }

    /// The row's travel for a finger `translationX` along: leftward only,
    /// with resistance, capped.
    nonisolated static func travel(forTranslationX translationX: CGFloat) -> CGFloat {
        min(max(-translationX, 0) * resistance, maximumTravel)
    }

    /// Whether a release at `travel` replies.
    nonisolated static func replies(atTravel travel: CGFloat) -> Bool {
        travel >= threshold
    }

    /// The claim asked for the drag now, from the touch that started it.
    func claims(velocity: CGPoint) -> Bool {
        let direction = row?.effectiveUserInterfaceLayoutDirection ?? .leftToRight
        let reading = direction == .rightToLeft ? CGPoint(x: -velocity.x, y: velocity.y) : velocity
        let canReply = row?.canReply ?? false
        return takesTouch && Self.claims(velocity: reading, trailingGap: trailingGap(), canReply: canReply)
    }

    /// How far from the screen's trailing edge the touch started.
    private func trailingGap() -> CGFloat {
        guard let window = row?.window, let origin = touchOrigin else { return .greatestFiniteMagnitude }
        let isRightToLeft = row?.effectiveUserInterfaceLayoutDirection == .rightToLeft
        return isRightToLeft ? origin.x - window.bounds.minX : window.bounds.maxX - origin.x
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        touchOrigin = touch.location(in: nil)
        takesTouch = takes(touch.view, at: { touch.location(in: $0) })
        return takesTouch
    }

    /// Whether a touch on `view` may become the row's drag.
    private func takes(_ view: UIView?, at location: (UIView) -> CGPoint) -> Bool {
        guard let surface, let row, row.canReply else { return false }
        // What keeps its own drag stays its own: a voice's seek, a slider, a
        // sideways scroller with somewhere to go. Content first.
        var node = view
        while let current = node, current !== surface {
            if let voice = current as? VoiceView, voice.keepsDrag(at: location(voice)) { return false }
            if current is UISlider || current is HorizontalDragOwning { return false }
            if let scroll = current as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1 {
                return false
            }
            if current === row { break }
            node = current.superview
        }
        return true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let surface else { return false }
        return claims(velocity: pan.velocity(in: surface))
    }

    /// ⚠️ THE LIST WAITS FOR THE ROW: every scroll view's pan around it (the
    /// stream, the tabs pager) begins only once this one has failed — at
    /// once on a vertical drag — so a drag the row took holds the list still.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard let scroll = otherGestureRecognizer.view as? UIScrollView else { return false }
        return otherGestureRecognizer === scroll.panGestureRecognizer
    }

    // MARK: - The drag

    @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
        guard let surface else { return }
        let isRightToLeft = surface.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let translationX = pan.translation(in: surface).x * (isRightToLeft ? -1 : 1)
        switch pan.state {
        case .began:
            feedback.prepare()
            follow(travel: Self.travel(forTranslationX: translationX))
        case .changed:
            follow(travel: Self.travel(forTranslationX: translationX))
        case .ended:
            release(replying: Self.replies(atTravel: travel))
        case .cancelled, .failed:
            release(replying: false)
        default:
            break
        }
    }

    /// Poses the row and the arrow at `travel`.
    func follow(travel newTravel: CGFloat) {
        travel = newTravel
        let isRightToLeft = surface?.effectiveUserInterfaceLayoutDirection == .rightToLeft
        content?.transform = CGAffineTransform(translationX: isRightToLeft ? travel : -travel, y: 0)
        placeArrow()
        let reached = Self.replies(atTravel: travel)
        feedback.update(pulled: travel, threshold: Self.threshold, isTracking: true)
        arrow.image = AppSymbol.replyArrow.image(
            role: .control, isOn: reached, UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        )
        arrow.tintColor = reached ? .label : .secondaryLabel
        let share = min(travel / Self.threshold, 1)
        arrow.alpha = share
        arrow.transform = MotionPreference.reducesMotion
            ? .identity
            : CGAffineTransform(scaleX: max(share, 0.01), y: max(share, 0.01))
    }

    /// The release: replies when asked, then the row springs home.
    private func release(replying: Bool) {
        if replying, let row, row.canReply { row.onReply?() }
        let home = { [weak self] in
            guard let self else { return }
            content?.transform = .identity
            arrow.alpha = 0
            arrow.transform = MotionPreference.reducesMotion ? .identity : CGAffineTransform(scaleX: 0.01, y: 0.01)
        }
        travel = 0
        if MotionPreference.reducesMotion {
            UIView.animate(
                withDuration: 0.2, delay: 0, options: [.curveEaseOut, .beginFromCurrentState], animations: home
            )
        } else {
            MotionPace.animate(
                .element, .arriving, today: .spring(0.4, bounce: 0.3), options: [.beginFromCurrentState], animations: home
            )
        }
    }

    /// The arrow at the surface's trailing side, on the row's middle.
    private func placeArrow() {
        guard let surface, let content = content ?? row else { return }
        surface.bringSubviewToFront(arrow)
        let side = Self.arrowSide
        let isRightToLeft = surface.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let x = isRightToLeft ? Self.arrowInset : surface.bounds.width - Self.arrowInset - side
        let middle = content.convert(CGPoint(x: content.bounds.midX, y: content.bounds.midY), to: surface).y
        let center = CGPoint(x: x + side / 2, y: middle)
        arrow.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        arrow.center = center
    }

    /// Back at rest at once: a recycled row never keeps a pose.
    func reset() {
        travel = 0
        content?.transform = .identity
        arrow.alpha = 0
        touchOrigin = nil
        takesTouch = false
    }

    #if DEBUG
    /// The arrow, for tests.
    var debugArrow: UIImageView { arrow }
    /// Whether the threshold's impact is armed now. Tests.
    var debugIsArmed: Bool { feedback.isArmed }
    /// Releases as the finger would. Tests.
    func debugRelease(replying: Bool) { release(replying: replying) }
    /// Records a touch starting at `origin` (the window's) on `view`, as
    /// UIKit hands it to the pan. Tests.
    func debugTouch(at origin: CGPoint, on view: UIView) {
        touchOrigin = origin
        takesTouch = takes(view, at: { $0.convert(origin, from: nil) })
    }
    #endif
}
