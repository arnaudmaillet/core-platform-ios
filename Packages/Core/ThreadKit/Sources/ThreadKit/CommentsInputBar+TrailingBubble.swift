import CoreNavigation
import DesignSystem
import UIKit

// THE ROW'S LAST BUBBLE (#3160, the owner 2026-12-24: « sortir la fleche
// d'envoi et la mettre dans une bulle liquid glass a droite du input »):
//
//     an empty field        [ Message…              ☺ ]  (🎙)
//     the first character   [ On my way|            ☺ ]  (➤)
//     no voice to record    [ Message…              ☺ ]  (➤) dimmed
//     a take locked, paused [ ● 0:07  ▁▂▅▇▅▃▂   ❚❚ ]  (➤)
//
// - ONE BUBBLE, one place, one size: only its glyph and its colour change, so
//   the field keeps its width while the reader writes.
// - The microphone: HOLD it to record, as the field; TAP it to record
//   hands-free, already locked. The keys up or down (reverses #3014).
// - While writing, it is in the field's glass (`ComposerBlockEnd`), with the
//   same faces and the same two gestures.
// - Never a microphone that records nothing: where the host has no voice, the
//   bubble is the send, dimmed and off while the field is empty.
//
// ⚠️ ONE BUTTON THAT CHANGES, AS A BAR'S DOES (the owner on the device,
// 2026-12-26: « utiliser le morphing natif »): the bubble is a bar's item
// (`TrailingBubbleBar`), and its next face is another item in its place. Never
// a second face laid over the first, nor a change drawn by hand.
extension CommentsInputBar {
    /// What the bubble is now.
    enum TrailingFace: Equatable {
        case microphone
        case send
        /// The send with nothing to send, where the field records no voice.
        case emptySend
        /// A send on its way.
        case sending
    }

    var trailingFace: TrailingFace {
        if isSending { return .sending }
        if keepsTake || hasDraft { return .send }
        return promisesVoice ? .microphone : .emptySend
    }

    /// Whether a voice take may start: something listens, nothing is written
    /// or on its way. A guest records nothing (#2309): their row is the
    /// sign-up button.
    var recordsNow: Bool {
        promisesVoice && !hasDraft && !isSending && voiceOverlay == nil && !MemberGates.isGuest(self)
    }

    /// The microphone a held disc brings home (`holdGlyph`), at the item's size
    /// as drawn. COLOUR BAKED IN, as the field's glyphs.
    static let microphoneImage = AppSymbol.mic.image(role: .control, rowGlyphConfiguration)?
        .withTintColor(bubbleTint, renderingMode: .alwaysOriginal)

    /// A locked take's send, brought home the same way.
    static let sendArrowImage = AppSymbol.sendArrow.image(role: .primary, rowGlyphConfiguration)?
        .withTintColor(.white, renderingMode: .alwaysOriginal)

    func trailingBubbleTapped() {
        switch trailingFace {
        case .send where keepsTake: sendKeptTake?()
        case .send: sendTapped()
        case .microphone: if recordsNow { onVoiceHold?(.handsFree) }
        case .emptySend, .sending: break
        }
    }

    /// Whether the bubble stands at its place, at rest: no hold's disc there,
    /// nor gone with the row.
    var showsTrailingBubble: Bool {
        !wearsHoldFace && !field.isHidden && docking.shown.contains(.ownBubble)
    }

    /// The bubble as the field stands.
    func updateTrailingBubble(animated: Bool = true) {
        let face = trailingFace
        let send = keepsTake
            ? "Send voice message"
            : sendAccessibilityLabel ?? (configuration.namesSpeaker ? "Send comment" : "Send message")
        let worn = TrailingBubbleBar.Worn(
            face: face, label: face == .microphone ? configuration.voice.recordActionName : send
        )
        wearTrailing(
            showsTrailingBubble ? worn : nil, animated: animated && hasLaidOutOnce && !MotionPreference.reducesMotion
        )
    }

    /// On the row's bubble, or in the block's glass: one shows, never both.
    func wearTrailing(_ worn: TrailingBubbleBar.Worn?, animated: Bool) {
        bubbleBar.wear(writesInBlock ? nil : worn, animated: animated && !writesInBlock)
        block.end.wear(writesInBlock ? worn : nil, animated: animated)
    }

    var trailingWorn: TrailingBubbleBar.Worn? { writesInBlock ? block.end.worn : bubbleBar.worn }

    /// The bar on the bubble's place, under the hold's disc.
    func installBubbleBar() {
        bubbleBar.translatesAutoresizingMaskIntoConstraints = false
        bubbleBar.maximumContentSizeCategory = .large
        bubbleBar.onTap = { [weak self] in self?.trailingBubbleTapped() }
        // A hold cancels the item's touch, so it never also counts as the tap.
        bubbleBar.addGestureRecognizer(microphoneHold)
        addSubview(bubbleBar)
        NSLayoutConstraint.activate([
            bubbleBar.centerXAnchor.constraint(equalTo: ownBubbleSlot.centerXAnchor),
            bubbleBar.centerYAnchor.constraint(equalTo: ownBubbleSlot.centerYAnchor),
            bubbleBar.widthAnchor.constraint(equalToConstant: TrailingBubbleBar.itemSide),
            bubbleBar.heightAnchor.constraint(equalToConstant: TrailingBubbleBar.itemSide),
        ])
    }
}
