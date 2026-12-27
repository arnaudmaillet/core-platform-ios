import DesignSystem
import UIKit

// The select mode on a notification row (#2730, the owner 2026-12-05).
extension NotificationCell {
    /// How far the face, the sentence and the dot slide for the circle: the
    /// circle's side and the row's margin after it. The circle stands on the
    /// 16 pt line, where the dot's column starts at rest (#2891), and the
    /// dot's column one margin past it: circle 16–40, dot 56–64, face at 72.
    static var selectionShift: CGFloat { RowSelectionMark.side + Spacing.lg }
    /// The fade the sentence melts into, just before the post's still (or
    /// the row's end), which stays where it is.
    static let selectionFade: CGFloat = 28

    /// How the circle comes and goes.
    enum SelectTransition: Equatable {
        /// Off screen: at once.
        case none
        /// The kit's spring, History's (`PostHistoryRowCell`).
        case spring
        /// Under Reduce Motion: a fade, no slide seen.
        case fade
    }

    /// The transition for a row `onScreen`, the viewer reducing motion or
    /// not. Pure, for tests.
    static func selectTransition(onScreen: Bool, reducesMotion: Bool) -> SelectTransition {
        guard onScreen else { return .none }
        return reducesMotion ? .fade : .spring
    }

    /// The circle on the row's 16 pt line, centred on the face — where the
    /// dot's column starts at rest (#2891).
    func buildSelectionMark() {
        selectionMark.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(selectionMark)
        NSLayoutConstraint.activate([
            selectionMark.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Spacing.lg),
            selectionMark.centerYAnchor.constraint(equalTo: avatar.centerYAnchor),
            selectionMark.widthAnchor.constraint(equalToConstant: RowSelectionMark.side),
            selectionMark.heightAnchor.constraint(equalToConstant: RowSelectionMark.side)
        ])
        applySelectPlacement()
    }

    /// The select mode is the list's editing (#2730): the face, the sentence
    /// and the unseen dot slide toward the trailing edge while the post's
    /// still stays, the sentence fading just before it — the row keeps its
    /// height, nothing re-wraps. The circle fades and grows in at the
    /// leading edge, riding in with them. A ticked row reads "Selected" to
    /// VoiceOver, an unticked one "Not selected".
    func applySelectMode(_ state: UICellConfigurationState) {
        let ticked = state.isEditing && state.isSelected
        if ticked != isTicked {
            isTicked = ticked
            selectionMark.setChecked(ticked, animated: window != nil && state.isEditing)
        }
        accessibilityValue = state.isEditing ? (ticked ? "Selected" : "Not selected") : nil
        guard state.isEditing != isSelecting else { return }
        isSelecting = state.isEditing
        // Laid out first, outside any animation: the circle is where it
        // belongs before it fades in — never grown from the corner by a pass
        // inside the list's own editing transition.
        UIView.performWithoutAnimation { contentView.layoutIfNeeded() }
        applyTextFade()
        let place = { [weak self] in self?.applySelectPlacement() ?? () }
        switch Self.selectTransition(onScreen: window != nil, reducesMotion: MotionPreference.reducesMotion) {
        case .none:
            place()
        case .spring:
            MotionPace.animate(
                .element, isSelecting ? .arriving : .leaving, today: .spring(0.4, bounce: 0.1), animations: place
            )
        case .fade:
            UIView.transition(
                with: contentView, duration: MotionPace.duration(of: .element, .arriving, today: 0.25), options: [.transitionCrossDissolve, .allowUserInteraction],
                animations: place
            )
        }
    }

    /// Where the slid parts and the circle stand for the mode.
    ///
    /// ⚠️ THE CIRCLE RIDES IN WITH THE ROW (#2891). At rest the dot's column
    /// stands where the circle lands, so a circle growing in place would sit
    /// on the dot until the slide had carried it past. Out of the mode the
    /// circle waits one slide back, off the leading edge, and comes in with
    /// the same spring as the dot: the gap between them never closes, at
    /// rest, mid-slide or selected.
    func applySelectPlacement() {
        let slide = Self.selectionShift * layoutSign
        let shift = isSelecting ? CGAffineTransform(translationX: slide, y: 0) : .identity
        for view in [avatar, textColumn, unseenDot] as [UIView] { view.transform = shift }
        selectionMark.alpha = isSelecting ? 1 : 0
        selectionMark.transform = isSelecting
            ? .identity
            : CGAffineTransform(translationX: -slide, y: 0).scaledBy(x: 0.5, y: 0.5)
    }

    private var layoutSign: CGFloat { effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1 }

    /// The sentence melts away just before the still (or the row's end) once
    /// slid: a mask in its own space; none at rest, nor when it fits.
    func applyTextFade() {
        guard isSelecting, let container = textColumn.superview, textColumn.bounds.width > 0 else {
            textColumn.layer.mask = nil
            return
        }
        let width = textColumn.bounds.width
        let flipped = layoutSign < 0
        // Its laid-out place, whatever transform it wears, measured from the
        // leading edge.
        let leading = flipped
            ? container.bounds.width - (textColumn.center.x + width / 2)
            : textColumn.center.x - width / 2
        let limit: CGFloat
        if !thumbnailView.isHidden, thumbnailView.superview === container {
            let stillLeading = flipped
                ? container.bounds.width - (thumbnailView.center.x + thumbnailView.bounds.width / 2)
                : thumbnailView.center.x - thumbnailView.bounds.width / 2
            limit = stillLeading - Spacing.xs
        } else {
            limit = container.bounds.width
        }
        let localEnd = (limit - leading - Self.selectionShift) / width
        guard localEnd < 1 else {
            textColumn.layer.mask = nil
            return
        }
        let localStart = localEnd - Self.selectionFade / width
        let start = max(0, min(1, localStart)), finish = max(0, min(1, localEnd))
        let mask = (textColumn.layer.mask as? CAGradientLayer) ?? CAGradientLayer()
        mask.startPoint = CGPoint(x: 0, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 0.5)
        let opaque = UIColor.black.cgColor, clear = UIColor.clear.cgColor
        if flipped {
            mask.colors = [clear, clear, opaque, opaque]
            mask.locations = [0, 1 - finish, 1 - start, 1].map { NSNumber(value: Double($0)) }
        } else {
            mask.colors = [opaque, opaque, clear, clear]
            mask.locations = [0, start, finish, 1].map { NSNumber(value: Double($0)) }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = textColumn.bounds
        CATransaction.commit()
        textColumn.layer.mask = mask
    }

    #if DEBUG
    /// Whether the circle shows, and checked. Tests.
    var debugSelectionMark: (shown: Bool, checked: Bool) {
        (isSelecting && selectionMark.alpha > 0, selectionMark.isChecked)
    }
    /// How far the face stands slid. Tests.
    var debugFaceSlide: CGFloat { avatar.transform.tx }
    #endif
}
