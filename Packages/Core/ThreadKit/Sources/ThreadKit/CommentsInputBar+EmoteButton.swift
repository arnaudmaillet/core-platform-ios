import CoreNavigation
import DesignSystem
import UIKit

// THE EMOTE BUTTON IS IN THE FIELD (#3160, the owner 2026-12-24: « mettre
// l'icone des emojis dans le input a droite »):
//
//     (🙂) [ Comment as …          ☺ ]  (🎙)
//
// - At the field's trailing end IN EVERY STATE: empty, focused, with a draft,
//   over the emote panel, where it wears the keyboard. It never moves while the
//   reader writes; on several lines it stays on the last one.
// - The text and the placeholder stop before it.
// - A take's strip covers it with the words (`setFieldWordsShown`); in the
//   bar's capsule (#3170) it comes and goes with what surrounds the field
//   (`showSurroundings`), since the resting field shows none.
extension CommentsInputBar {
    /// The emote button in the field's trailing end, the text short of it.
    func installEmoteButton() {
        let emote = emoteButton
        emote.translatesAutoresizingMaskIntoConstraints = false
        textView.translatesAutoresizingMaskIntoConstraints = false
        field.contentView.addSubview(textView)
        field.contentView.addSubview(emote)
        NSLayoutConstraint.activate([
            textView.leadingAnchor.constraint(equalTo: field.contentView.leadingAnchor),
            textView.topAnchor.constraint(equalTo: field.contentView.topAnchor),
            emote.bottomAnchor.constraint(equalTo: field.contentView.bottomAnchor),
            emote.widthAnchor.constraint(equalToConstant: Metrics.emoteSlotWidth),
            emote.heightAnchor.constraint(equalToConstant: Metrics.controlSize),
        ])
        let past = Metrics.emoteSlotWidth - Metrics.controlSize
        emote.configuration?.contentInsets = .init(top: 0, leading: past, bottom: 0, trailing: 0)
        emote.configuration?.symbolContentTransition = Self.fieldActionTransition
        emote.addAction(UIAction { [weak self] _ in self?.emoteButtonTapped() }, for: .primaryActionTriggered)
    }

    /// The panel or the keyboard, in every state.
    private func emoteButtonTapped() {
        emotes.toggle()
        updateFieldAction()
    }

    /// ☺, or ⌨ while the panel is up. ONE configuration write per change,
    /// applied on the spot: the face also waited for the next layout pass,
    /// which a line break runs INSIDE the field's growth spring
    /// (`updateFieldHeight`), stretching the swap to the spring's length.
    ///
    /// `inPlace`: the same face in the other ink, as the block opens or folds. No
    /// Replace: it squashed the glyph and drew it again on the way.
    func applyEmoteFace(inPlace: Bool = false) {
        let panelUp = emotes.isShowingPanel
        emoteButton.accessibilityLabel = panelUp ? "Keyboard" : "Emotes"
        let image = writesInBlock
            ? (panelUp ? Self.blockKeyboardImage : Self.blockEmoteImage)
            : (panelUp ? Self.keyboardImage : Self.emoteImage)
        guard emoteButton.configuration?.image != image else { return }
        if inPlace { emoteButton.configuration?.symbolContentTransition = nil }
        emoteButton.configuration?.image = image
        // Never on the first pass (from the corner).
        if hasLaidOutOnce {
            if inPlace {
                UIView.performWithoutAnimation { emoteButton.layoutIfNeeded() }
            } else {
                emoteButton.layoutIfNeeded()
            }
        }
        if inPlace { emoteButton.configuration?.symbolContentTransition = Self.fieldActionTransition }
    }

    /// The emote button's face, COLOUR BAKED IN, in the field's quiet ink: one
    /// image, no tint channel of its own to lag it.
    static let emoteImage = quietImage(emoteSymbol)
    static let keyboardImage = quietImage(keyboardSymbol)
    /// In the block, beside the microphone: its ink.
    static let blockEmoteImage = quietImage(emoteSymbol, ink: toolTint)
    static let blockKeyboardImage = quietImage(keyboardSymbol, ink: toolTint)

    private static func quietImage(_ symbol: String, ink: UIColor = restingTint) -> UIImage? {
        UIImage.symbol(named: symbol, configuration: toolGlyphConfiguration)?
            .withTintColor(ink, renderingMode: .alwaysOriginal)
    }

    /// VoiceOver's record action on the field, where its hold would record.
    func applyRecordAction() {
        let offers = promisesVoice && !hasDraft && (!textView.isFirstResponder || recordsReplyWhileWriting)
            && !MemberGates.isGuest(self)
        textView.accessibilityCustomActions = offers
            ? [UIAccessibilityCustomAction(name: configuration.voice.recordActionName) { [weak self] _ in
                self?.onVoiceHold?(.handsFree)
                return true
            }]
            : nil
    }
}
