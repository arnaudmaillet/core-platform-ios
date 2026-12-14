import CoreNavigation
import DesignSystem
import UIKit

// THE SEND IS IN THE FIELD (#2913, the owner 2026-12-13, iMessage's model):
//
//     [avatar][Message…  ↑][🖼 ☺]
//
// - It appears on the first character — a fade with a small swell, in the
//   brand's colour — and goes when the field is emptied.
// - The text stops before it; on a draft of several lines it stays pinned
//   bottom-trailing, on the last line's station.
// - NOTHING OUTSIDE THE FIELD MOVES: the own bubble stays the emote button
//   and the attachments stay in its capsule. #2308's own bubble (the emote
//   over an empty field, the send over a draft) is gone, and so is the
//   field's own emote button that stood here with a draft: the emote never
//   enters the field.
extension CommentsInputBar {
    /// How small the send starts as it swells in, and ends as it goes.
    static let fieldSendSmall: CGFloat = 0.6

    /// THE DISC FILLS THE FIELD'S CAP (the owner on the device, 2026-12-13:
    /// "un peu plus gros, que les marges avec les bords du container soient
    /// moindres"): concentric with the field's trailing cap, `sendInset` from
    /// its trailing and bottom edges — and from its top on one line.
    static let sendInset: CGFloat = Spacing.xs

    /// The disc's diameter: the one-line field's height less the inset each
    /// side (37 pt on the 45 pt line).
    static var sendDiameter: CGFloat { Metrics.controlSize - 2 * sendInset }

    /// The send's face on `ground`, `sendDiameter` wide: the arrow scales
    /// with the disc. On a page, the brand's disc with its arrow cut out.
    /// Over media the cut-out arrow shows the tinted glass, which read at
    /// 2.3:1 (dark look) and 2.7:1 (light) on the disc over a white frame
    /// (#2913's measure): there the arrow is white, on a white ground laid
    /// under the disc — 3.2:1 on the brand's pink, whatever the picture.
    static func sendImage(on ground: ComposerConfiguration.Ground) -> UIImage? {
        let diameter = sendDiameter
        if let made = sendFaces[diameter] { return ground == .media ? made.media : made.page }
        let page = sendSymbol(diameter: diameter)
        let media = page.map(whiteBacked)
        sendFaces[diameter] = (page, media)
        return ground == .media ? media : page
    }

    /// The faces made, per diameter: the face is set on every keystroke.
    private static var sendFaces: [CGFloat: (page: UIImage?, media: UIImage?)] = [:]

    /// The send symbol drawn into a `diameter`-wide square, its weight kept
    /// (drawn large, then fitted). A bitmap, not a symbol: a button scales
    /// the symbols it is handed a step up (the large scale), and the disc
    /// came out 47 pt for 37 (measured in a test).
    private static func sendSymbol(diameter: CGFloat) -> UIImage? {
        let large = UIImage.symbol(named: sendSymbol, configuration: UIImage.SymbolConfiguration(pointSize: diameter * 2, weight: .semibold))
        guard let glyph = large?.withTintColor(sendTint, renderingMode: .alwaysOriginal),
              glyph.size.width > 0, glyph.size.height > 0 else { return nil }
        let side = CGSize(width: diameter, height: diameter)
        let scale = min(diameter / glyph.size.width, diameter / glyph.size.height)
        let drawn = CGSize(width: glyph.size.width * scale, height: glyph.size.height * scale)
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        return UIGraphicsImageRenderer(size: side, format: format).image { _ in
            glyph.draw(in: CGRect(
                x: (diameter - drawn.width) / 2, y: (diameter - drawn.height) / 2, width: drawn.width, height: drawn.height
            ))
        }
    }

    /// `disc` on a white ground laid under it, inside its edge.
    private static func whiteBacked(_ disc: UIImage) -> UIImage {
        let size = disc.size
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let inset = min(size.width, size.height) * mediaSendBackingInset
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)).fill()
            disc.draw(at: .zero)
        }
    }

    /// How far the white ground stands in from the disc's edge: inside the
    /// disc, under the whole arrow.
    static let mediaSendBackingInset: CGFloat = 0.14

    /// The send in the field's trailing end, the text short of it.
    func installFieldSend() {
        let send = fieldSendButton
        send.translatesAutoresizingMaskIntoConstraints = false
        textView.translatesAutoresizingMaskIntoConstraints = false
        field.contentView.addSubview(textView)
        field.contentView.addSubview(send)
        sendSlotWidth = send.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            textView.leadingAnchor.constraint(equalTo: field.contentView.leadingAnchor),
            textView.topAnchor.constraint(equalTo: field.contentView.topAnchor),
            textView.bottomAnchor.constraint(equalTo: field.contentView.bottomAnchor),
            textView.trailingAnchor.constraint(equalTo: send.leadingAnchor),
            send.trailingAnchor.constraint(equalTo: field.contentView.trailingAnchor),
            send.bottomAnchor.constraint(equalTo: field.contentView.bottomAnchor),
            sendSlotWidth,
            send.heightAnchor.constraint(equalToConstant: Metrics.controlSize),
        ])
        // One size at every text size, as a bar's buttons: the field grows
        // with the text, its send stays the line's. ⚠️ AND THE SPINNER: the
        // in-flight face is the configuration's activity indicator, sized by
        // the button's text size — 63×71 pt at XXXL on iOS 26.2 (CI), out of
        // the line. Capping the size category holds it at its default size.
        send.maximumContentSizeCategory = .large
        send.showsLargeContentViewer = true
        send.scalesLargeContentImage = true
        send.isHidden = true
        sendShown = false
        send.addAction(UIAction { [weak self] _ in self?.sendTapped() }, for: .primaryActionTriggered)
        applyFieldSendFace()
    }

    /// The send's face: the brand's arrow, the spinner while one is in
    /// flight. One configuration write per change.
    func applyFieldSendFace() {
        var face = fieldSendButton.configuration ?? .plain()
        face.image = Self.sendImage(on: configuration.ground)
        face.contentInsets = .zero
        // The spinner's ink (the glyph carries its own).
        face.baseForegroundColor = Self.sendTint
        face.showsActivityIndicator = isSending
        if face != fieldSendButton.configuration { fieldSendButton.configuration = face }
        fieldSendButton.accessibilityLabel = sendAccessibilityLabel ?? "Send comment"
        fieldSendButton.isEnabled = !isSending
    }

    /// The send in or out of the field: over a draft (or a send in flight),
    /// never under a take, which covers the field. It comes and goes in
    /// sight (a fade and a swell, `animateFieldSend`); at once under a take
    /// or with Reduce Motion.
    func updateFieldSend() {
        guard sendSlotWidth != nil else { return }
        let hidden = voiceOverlay != nil || !(hasDraft || isSending)
        // Under a take the slot keeps its width: nothing reflows under it.
        let width = hidden && voiceOverlay == nil ? 0 : Metrics.sendSlotWidth
        let button = fieldSendButton
        let changes = sendShown != !hidden
        let animates = changes && voiceOverlay == nil && window != nil && !MotionPreference.reducesMotion
        sendShown = !hidden
        if animates {
            animateFieldSend(shown: !hidden, width: width)
        } else if !changes {
            // The same state again — the next letter of a draft: a way in or
            // out still running runs to its end (typed fast, the bounce was
            // cut at the second letter, 2026-11-09). Only the slot's width
            // follows a take leaving the field, never mid-way out.
            if !sendLeaving, sendSlotAnimator == nil, sendSlotWidth.constant != width {
                sendSlotWidth.constant = width
                UIView.performWithoutAnimation { field.contentView.layoutIfNeeded() }
            }
        } else {
            stopSendSlotAnimator()
            sendLeaving = false
            button.layer.removeAllAnimations()
            button.isHidden = hidden
            button.alpha = 1
            button.transform = .identity
            if sendSlotWidth.constant != width {
                sendSlotWidth.constant = width
                // Laid out now: a later pass inside another animation (the
                // keyboard's, a push) would slide it from where it was.
                UIView.performWithoutAnimation { field.contentView.layoutIfNeeded() }
            }
        }
        applyRecordAction()
    }

    /// VoiceOver's record action on the field, where its hold would record.
    private func applyRecordAction() {
        let offers = promisesVoice && !hasDraft && (!textView.isFirstResponder || recordsReplyWhileWriting)
            && !MemberGates.isGuest(self)
        textView.accessibilityCustomActions = offers
            ? [UIAccessibilityCustomAction(name: configuration.voice.recordActionName) { [weak self] _ in
                self?.onVoiceHold?(.accessibilityStart)
                return true
            }]
            : nil
    }

    /// The send in or out: its slot never moves under it. In, the slot
    /// opens at once and the send swells in from a little under its size
    /// where it stands, fading in; out, it shrinks and fades where it
    /// stands, and only then does the slot close for the text.
    private func animateFieldSend(shown: Bool, width: CGFloat) {
        let button = fieldSendButton
        let small = CGAffineTransform(scaleX: Self.fieldSendSmall, y: Self.fieldSendSmall)
        let options: UIView.AnimationOptions = [.beginFromCurrentState, .allowUserInteraction]
        #if DEBUG
        debugFieldSendMotions += 1
        #endif
        if shown {
            stopSendSlotAnimator()
            sendLeaving = false
            UIView.performWithoutAnimation {
                sendSlotWidth.constant = width
                field.contentView.layoutIfNeeded()
                // Its glyph too, where it stands: never laid out while it was
                // hidden at no width, it came in from the corner.
                button.layoutIfNeeded()
            }
            if button.isHidden || button.alpha < 0.01 {
                button.isHidden = false
                button.alpha = 0
                button.transform = small
            }
            UIView.animate(withDuration: 0.15, delay: 0, options: options) { button.alpha = 1 }
            UIView.animate(springDuration: 0.4, bounce: 0.35, options: options) { button.transform = .identity }
            return
        }
        sendLeaving = true
        UIView.animate(withDuration: 0.15, delay: 0, options: options) {
            button.alpha = 0
            button.transform = small
        } completion: { [weak self] _ in
            guard let self, !self.sendShown else { return }
            sendLeaving = false
            button.isHidden = true
            button.alpha = 1
            button.transform = .identity
            sendSlotWidth.constant = width
            let closing = UIViewPropertyAnimator(duration: 0.25, dampingRatio: 1) {
                self.field.contentView.layoutIfNeeded()
            }
            closing.addCompletion { [weak self, weak closing] _ in
                if self?.sendSlotAnimator === closing { self?.sendSlotAnimator = nil }
            }
            sendSlotAnimator = closing
            closing.startAnimation()
        }
    }

    /// The slot's closing, stopped where it stands: its frames go with it.
    private func stopSendSlotAnimator() {
        guard let closing = sendSlotAnimator else { return }
        sendSlotAnimator = nil
        if closing.state == .active { closing.stopAnimation(true) }
    }
}
