import DesignSystem
import UIKit
import VoiceKitUI

// A VOICE TAKE IN THE FIELD'S PLACE (#2102): its strip, and the bin that throws
// it away in the leading bubble.
extension CommentsInputBar {
    /// Shows a recording strip or bar in the field's place (#2102): the text
    /// and the emote button go. `onSend` is given for a take that is kept, locked
    /// or paused: the row's last bubble is its send (the owner, 2026-12-26: the
    /// send always in the same place). Nil gives the field back.
    ///
    /// In the row the field's content changes as a bar's item does
    /// (`ContentMorphBar`). Where the field itself moves meanwhile — in the
    /// bar's capsule, or making room for the bin — its parts fade and slide.
    /// `restyle` puts the strip in its next state, sprung or, in a morph, at once.
    func showVoiceOverlay(
        _ overlay: UIView?, onSend: (() -> Void)? = nil, restyle: ((_ animated: Bool) -> Void)? = nil
    ) {
        let previous = voiceOverlay
        let animated = window != nil && !MotionPreference.reducesMotion
        let kept = overlay != nil && onSend != nil
        let morphs = animated && !docking.isDocked && configuration.leadingBubble != .none
            && (previous !== overlay || kept != keepsTake) && !writesInBlock
        voiceOverlay = overlay
        let showing = overlay != nil
        sendKeptTake = overlay == nil ? nil : onSend
        // Its disc still on its way home takes the face it lands with.
        if voiceHoldReturning { applyVoiceHoldFace() }
        updateFieldAction()
        onVoiceOverlayChange?(showing)
        guard morphs else {
            fieldMorph.finish()
            restyle?(true)
            placeVoiceOverlay(overlay, after: previous, animated: animated)
            // The attachments make room for a held take; a kept one's bin takes
            // their place itself.
            if showsAttachmentsApart, !keepsTake {
                if animated {
                    fadeTools(in: !showing) { self.applyAttachmentsApart() }
                } else {
                    applyAttachmentsApart()
                }
            }
            // The block folds to the take's line, or opens again.
            if writesInBlock, updateFieldHeight(animated: animated, forTake: showing ? .arriving : .leaving) {
                setNeedsLayout()
            }
            return
        }
        fieldMorph.play(in: field.contentView) {
            restyle?(false)
            self.placeVoiceOverlay(overlay, after: previous, animated: false)
            self.field.contentView.layoutIfNeeded()
            if let strip = overlay as? VoiceRecordingStrip, strip.mode == .locked { strip.drawLiveLevels() }
        } then: { [weak self] in
            (self?.voiceOverlay as? VoiceRecordingStrip)?.blinkAfresh()
        }
    }

    private func placeVoiceOverlay(_ overlay: UIView?, after previous: UIView?, animated: Bool) {
        setFieldWordsShown(overlay == nil, animated: animated)
        if let previous, previous !== overlay { retireVoiceOverlay(previous, animated: animated) }
        guard let overlay else { return }
        if previous === overlay {
            // The same strip, another bar (locked, paused): only its end moves.
            pinVoiceOverlay()
            if animated {
                MotionPace.animate(.element, .arriving, today: .spring(0.45)) {
                    self.field.contentView.layoutIfNeeded()
                }
            }
            return
        }
        // A strip still leaving (cancelled, then held again) starts over.
        overlay.layer.removeAllAnimations()
        overlay.removeFromSuperview()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        field.contentView.addSubview(overlay)
        pinVoiceOverlay()
        // ⚠️ LAID OUT AT ONCE, OUTSIDE ANY ANIMATION (the owner, 2026-11-07):
        // left to the next pass, the strip was laid out inside the bubble's
        // grow spring, and its parts flew in from the field's top-left
        // corner the first time it showed.
        UIView.performWithoutAnimation {
            field.contentView.layoutIfNeeded()
            overlay.layoutIfNeeded()
        }
        overlay.alpha = 1
        overlay.transform = .identity
        guard animated else { return }
        // In: it fades in sliding a little from the end it comes from.
        overlay.alpha = 0
        overlay.transform = CGAffineTransform(translationX: Self.voiceOverlaySlide * layoutDirectionSign, y: 0)
        MotionPace.animate(
            .element, .arriving, today: .spring(0.4, bounce: 0.1), delay: writesInBlock ? Self.toolsGo : 0,
            // Not from the current state in the block: just added, it is drawn at 1,
            // and showed at once over the tools (the owner's film, 2026-12-26).
            options: writesInBlock ? .allowUserInteraction : [.allowUserInteraction, .beginFromCurrentState]
        ) {
            overlay.alpha = 1
            overlay.transform = .identity
        }
    }

    /// The field's growth: a typed line's, or the block folding for a take
    /// (`way`) and opening again, with the take's strip and its disc (#3140).
    static func growthDuration(forTake way: MotionPace.Way?) -> TimeInterval {
        way.map { MotionPace.springDuration(of: .element, $0, today: growthSpringDuration) } ?? growthSpringDuration
    }

    /// How far a take's strip slides as it comes in or leaves.
    static let voiceOverlaySlide: CGFloat = 16

    private var layoutDirectionSign: CGFloat { effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1 }

    /// The strip in the field; in the block, on the tools' line, between the bin
    /// and the send.
    func pinVoiceOverlay() {
        NSLayoutConstraint.deactivate(voiceOverlayPins)
        voiceOverlayPins = []
        guard let overlay = voiceOverlay, overlay.isDescendant(of: field.contentView) else { return }
        let content = field.contentView
        let (start, end) = writesInBlock
            ? (showsAttachmentsApart && !keepsTake ? ComposerBlock.line : leadingInset + Metrics.controlSize,
               Metrics.controlSize + toolsInset)
            : (Spacing.md, keepsTake ? Spacing.sm : 0)
        voiceOverlayPins = [
            overlay.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: start),
            overlay.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -end),
            writesInBlock
                ? overlay.heightAnchor.constraint(equalToConstant: Metrics.controlSize)
                : overlay.topAnchor.constraint(equalTo: content.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -toolsInset),
        ]
        NSLayoutConstraint.activate(voiceOverlayPins)
    }

    /// The strip leaves — sent, cancelled: it fades out sliding toward the
    /// cancel's side, unless it is shown again meanwhile.
    private func retireVoiceOverlay(_ overlay: UIView, animated: Bool) {
        guard animated else {
            overlay.removeFromSuperview()
            return
        }
        MotionPace.animate(
            .element, .leaving, today: .ease(docking.isDocked || writesInBlock ? 0.1 : 0.22),
            options: [.beginFromCurrentState]
        ) {
            overlay.alpha = 0
            overlay.transform = CGAffineTransform(translationX: -Self.voiceOverlaySlide * self.layoutDirectionSign, y: 0)
        } completion: { _ in
            // Shown again meanwhile, or gone on in another bar (`VoiceComposer.standIn`).
            guard self.voiceOverlay !== overlay, overlay.superview === self.field.contentView else { return }
            overlay.removeFromSuperview()
            overlay.alpha = 1
            overlay.transform = .identity
        }
    }

    /// The bin in the leading bubble while a voice take can be thrown away
    /// (#2102): `onDelete` nil gives the avatar or the "+" back. One changes
    /// into the other as a bar's item does. A row with no leading bubble makes room for it.
    func showVoiceDelete(_ onDelete: (() -> Void)?) {
        onVoiceDelete = onDelete
        let showing = onDelete != nil
        guard voiceDeleteButton.isHidden == showing else { return }
        let swap = {
            self.voiceDeleteButton.isHidden = !showing
            self.applyLeadingBubble()
        }
        // In the bar the bin comes and goes with its bubble, no face before
        // or after it (#3170): it is taken off once the bubble is gone.
        if docking.isDocked { leadingMorph.finish() }
        if docking.isDocked, !showing { return }
        guard window != nil, !docking.isDocked, !MotionPreference.reducesMotion else { return swap() }
        guard configuration.leadingBubble != .none else {
            // The bubble comes, or goes, with the strip's own spring.
            MotionPace.animate(.element, showing ? .arriving : .leaving, today: .spring(0.45)) {
                swap()
                self.layoutIfNeeded()
            }
            return
        }
        let others = attachRow.alpha
        leadingMorph.play(in: leadingCell, swap)
        // The first attachment and the bin are one item; the others only fade.
        fade(attachRow, from: others)
    }
}
