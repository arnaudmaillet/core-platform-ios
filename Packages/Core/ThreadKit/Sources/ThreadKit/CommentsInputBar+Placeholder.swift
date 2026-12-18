import CoreNavigation
import DesignSystem
import LaunchArguments
import UIKit

// THE PLACEHOLDER NEVER MOVES (#2913, the owner 2026-12-13): at the text's
// start in every state. #2183's centred "Hold for voice, tap to type" at
// rest, which jumped to the leading edge with other words on focus, goes.
//
//     rest, where the field records   Message…         🎙 hold for voice
//     focused                         Message…
//     a draft                         Hello wor|                       ➤
//
// - THE HINT STANDS AT THE FIELD'S TRAILING EDGE (#3014, the owner
//   2026-12-18), behind the owner's microphone, in the slot the send takes
//   with a draft — the two never show together. The `·` goes. Display only:
//   the hold, the tap, VoiceOver are the field's, as before
//   (`ComposerVoiceHintView`).
// - The hint is quieter (a smaller size, a fainter grey): tapping a field to
//   type goes without saying, the hold is invisible and needs saying.
// - It goes on focus; the words stay where they were.
// - Where the words and the hint don't fit (a narrow host, a long "Comment
//   as …"), the hint's words drop first, then its microphone; the
//   placeholder's words are never cut for it (`fitPlaceholder`).
extension CommentsInputBar {
    /// The hold's hint, at the field's trailing edge where it records.
    static let voiceHint = "hold for voice"
    /// The least room between the placeholder's words and the hint.
    static let voiceHintGap: CGFloat = Spacing.sm

    /// The words' ink on `ground`: the system's placeholder grey on a page;
    /// over media, stronger — the label's ink at 70 % — on the tinted glass
    /// over a white frame, where the system's grey read at 1.8:1 (dark look)
    /// and 1.7:1 (light), and `.secondaryLabel` at 2.8–3.0:1 (#2913's
    /// measure). Still a step under the typed words.
    static func placeholderInk(for ground: ComposerConfiguration.Ground) -> UIColor {
        ground == .media && mediaPlaceholderIsStrong ? mediaPlaceholderInk : .placeholderText
    }

    /// The placeholder's ink over media.
    static let mediaPlaceholderInk = UIColor { traits in
        UIColor.label.resolvedColor(with: traits).withAlphaComponent(0.7)
    }

    /// Whether the words over media take the stronger ink (#2913's measure).
    static var mediaPlaceholderIsStrong: Bool {
        #if DEBUG
        if let ink = LaunchArgument.quickComposerPlaceholderInk.value() { return ink == "strong" }
        #endif
        return mediaPlaceholderStrong
    }
    static let mediaPlaceholderStrong = true

    /// The hint's ink: the words' grey, a step fainter.
    static func voiceHintInk(for ground: ComposerConfiguration.Ground) -> UIColor {
        let words = placeholderInk(for: ground)
        return UIColor { traits in
            let base = words.resolvedColor(with: traits)
            return base.withAlphaComponent(base.cgColor.alpha * 0.75)
        }
    }

    /// The placeholder in the field: on the text's first line, at its start,
    /// short of the send; the hint at the field's other end, as far in.
    ///
    /// ⚠️ THE HINT RIDES THE PLACEHOLDER (#3014): a subview of the words'
    /// label, laid at the field's trailing edge, so it shows, hides and fades
    /// exactly when they do — a draft, a take's strip, focus — with no second
    /// switch to keep in step. The label takes no touch, nor does the hint:
    /// a hold or a tap on the microphone is the field's.
    func installPlaceholder() {
        placeholderLabel.adjustsFontForContentSizeCategory = true
        placeholderLabel.textAlignment = .natural
        placeholderLabel.lineBreakMode = .byTruncatingTail
        let inset = Self.placeholderInset(padding: textView.textContainer.lineFragmentPadding)
        placeholderLabel.constrain(in: field.contentView) { parent in
            placeholderLabel.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset)
            placeholderLabel.centerYAnchor.constraint(equalTo: parent.centerYAnchor)
            // Short of the send: "Comment as …" runs under it otherwise.
            placeholderLabel.trailingAnchor.constraint(lessThanOrEqualTo: fieldSendButton.leadingAnchor)
        }
        voiceHintView.translatesAutoresizingMaskIntoConstraints = false
        placeholderLabel.addSubview(voiceHintView)
        NSLayoutConstraint.activate([
            voiceHintView.trailingAnchor.constraint(equalTo: field.contentView.trailingAnchor, constant: -inset),
            voiceHintView.centerYAnchor.constraint(equalTo: placeholderLabel.centerYAnchor),
        ])
        renderPlaceholder(hint: .none)
    }

    /// Where the placeholder starts in the field: the text's own start.
    static func placeholderInset(padding: CGFloat) -> CGFloat { Spacing.sm + padding }

    /// The placeholder's words and hint, resolved from every axis in one
    /// place. Pure, for tests.
    ///
    ///   a guest           → "Sign up to comment"
    ///   replying          → "Reply to Kenji…"
    ///   the host's words  → "Message…"
    ///   viewer known      → "Comment as Ava Moreau"
    ///   viewer unknown    → "Add a comment…"
    ///
    /// and "hold for voice" at the field's end, at rest, where the field
    /// records — never for a guest or a reply (a reply is armed with the
    /// keys up).
    static func placeholder(
        isGuest: Bool, replyName: String?, hostWords: String?, viewerName: String?, recordsAtRest: Bool
    ) -> (words: String, hint: String?) {
        if hostWords == nil, isGuest { return ("Sign up to comment", nil) }
        if let replyName { return ("Reply to \(replyName)…", nil) }
        let hint = recordsAtRest ? voiceHint : nil
        if let hostWords { return (hostWords, hint) }
        if let viewerName, !viewerName.isEmpty { return ("Comment as \(viewerName)", hint) }
        return ("Add a comment…", hint)
    }

    /// The placeholder as the bar stands. Naming the viewer matters most
    /// exactly where this bar lives: the avatar beside it can switch WHICH
    /// of your profiles is speaking; replying still wins the slot — the
    /// target of a reply is the more urgent fact.
    func applyPlaceholder() {
        // A guest cannot write here: the field says so before they tap it
        // (the tap opens the sign-up sheet). The gate is only reachable once
        // the bar is in a window, so this is re-run on the way in.
        let isGuest = MemberGates.gate(from: self).map { !$0.isMember } ?? false
        let resolved = Self.placeholder(
            isGuest: isGuest, replyName: replyName, hostWords: defaultPlaceholder, viewerName: viewerName,
            recordsAtRest: promisesVoice && !textView.isFirstResponder
        )
        placeholderWords = resolved.words
        placeholderHint = resolved.hint
        fitPlaceholder()
    }

    /// How much of the hint shows beside `words` points of the placeholder,
    /// in a field `available` points wide between its two insets: the whole
    /// hint, its microphone alone, or nothing — its words drop first, then
    /// its microphone; the placeholder's words never. Pure, for tests.
    static func voiceHintFit(
        words: CGFloat, hint: CGFloat, glyph: CGFloat, available: CGFloat
    ) -> ComposerVoiceHintView.Shown {
        let room = available - words - voiceHintGap
        if hint <= room { return .glyphAndWords }
        if glyph <= room { return .glyph }
        return .none
    }

    /// The hint shows only where it fits, after the words: its words drop
    /// first, then its microphone. Run on every layout pass, once the
    /// field's width is known.
    func fitPlaceholder() {
        guard placeholderHint != nil else { return renderPlaceholder(hint: .none) }
        let font = textView.font ?? .appFont(forTextStyle: .body)
        let words = ceil((placeholderWords as NSString).size(withAttributes: [.font: font]).width)
        let inset = Self.placeholderInset(padding: textView.textContainer.lineFragmentPadding)
        let available = field.bounds.width - 2 * inset
        let shown = Self.voiceHintFit(
            words: words, hint: voiceHintView.width(.glyphAndWords), glyph: voiceHintView.width(.glyph),
            available: available
        )
        renderPlaceholder(hint: shown)
    }

    /// The hint's size: a step under the words'.
    static var voiceHintFont: UIFont { .appFont(forTextStyle: .subheadline) }

    private func renderPlaceholder(hint shown: ComposerVoiceHintView.Shown) {
        let font = textView.font ?? .appFont(forTextStyle: .body)
        let text = NSAttributedString(
            string: placeholderWords,
            attributes: [.font: font, .foregroundColor: Self.placeholderInk(for: configuration.ground)]
        )
        voiceHintView.show(placeholderHint == nil ? .none : shown, ink: Self.voiceHintInk(for: configuration.ground))
        guard placeholderLabel.attributedText != text else { return }
        placeholderLabel.attributedText = text
    }

    /// Wears `other`'s viewer — its face and the name its placeholder says —
    /// for a composer that writes as the same viewer elsewhere on the page
    /// (a text page's quick composer, #2913: the avatar leads every host).
    public func adoptViewer(of other: CommentsInputBar) {
        setViewerIdentity(other.viewerIdentity, imagePipeline: other.viewerImagePipeline)
    }

    #if DEBUG
    /// Whether the hold's hint shows whole now, its microphone and words.
    var debugShowsVoiceHint: Bool { debugVoiceHintShown == .glyphAndWords }
    /// How much of the hint shows now.
    var debugVoiceHintShown: ComposerVoiceHintView.Shown { voiceHintView.shown }
    /// The hint as drawn, in the field's content: its microphone's frame and
    /// its words' (empty when dropped).
    var debugVoiceHintFrames: (glyph: CGRect, words: CGRect) {
        let space = field.contentView
        return (voiceHintView.glyph.convert(voiceHintView.glyph.bounds, to: space),
                voiceHintView.words.isHidden ? .zero : voiceHintView.words.convert(voiceHintView.words.bounds, to: space))
    }
    /// The placeholder's words, without the hint.
    var debugPlaceholderWords: String { placeholderWords }
    /// The hint the field promises now, shown or dropped for room.
    var debugPlaceholderHint: String? { placeholderHint }
    #endif
}

/// "🎙 hold for voice" (#3014): the owner's microphone in outline — a
/// control at rest (`core.mic`, #2777) — sized to the hint's text, then the
/// words, 4 pt apart, in the hint's ink. Decorative: VoiceOver reads the
/// field's label and its record action, as before.
///
/// ⚠️ NO STACK VIEW (the owner's device, 2026-12-18: after the keyboard
/// closed only the microphone came back, for good). The bar fits the hint on
/// every layout pass, and the keyboard lays it out inside its animation:
/// an arranged subview hidden again and again inside animation blocks stays
/// hidden after one `isHidden = false` (UIStackView counts the hides). The
/// words are placed by constraints, the microphone's trailing edge switched
/// between them and the view's end.
final class ComposerVoiceHintView: UIView {
    /// How much of the hint shows: it drops its words first.
    enum Shown: Equatable {
        case glyphAndWords, glyph, none
    }

    /// Between the microphone and the words.
    static let glyphGap: CGFloat = Spacing.xs
    /// The microphone, by role: a control's outline at rest.
    static let symbol = AppSymbol.mic.shape(role: .control)

    let glyph = UIImageView()
    let words = UILabel()
    private(set) var shown: Shown = .none
    /// The view's end: after the words when they show, else the microphone.
    private lazy var endsAfterWords = words.trailingAnchor.constraint(equalTo: trailingAnchor)
    private lazy var endsAfterGlyph = glyph.trailingAnchor.constraint(equalTo: trailingAnchor)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        glyph.image = Self.symbol.image(AppSymbol.textStyle(.subheadline))
        glyph.contentMode = .center
        glyph.setContentHuggingPriority(.required, for: .horizontal)
        words.text = CommentsInputBar.voiceHint
        words.font = CommentsInputBar.voiceHintFont
        words.adjustsFontForContentSizeCategory = true
        words.setContentHuggingPriority(.required, for: .horizontal)
        for part in [glyph, words] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
            NSLayoutConstraint.activate([
                part.centerYAnchor.constraint(equalTo: centerYAnchor),
                part.topAnchor.constraint(greaterThanOrEqualTo: topAnchor),
                part.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            ])
        }
        // As tall as its tallest part, no taller.
        let hugs = heightAnchor.constraint(equalToConstant: 0)
        hugs.priority = .defaultLow
        NSLayoutConstraint.activate([
            glyph.leadingAnchor.constraint(equalTo: leadingAnchor),
            words.leadingAnchor.constraint(equalTo: glyph.trailingAnchor, constant: Self.glyphGap),
            hugs,
        ])
        show(.none, ink: .placeholderText)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The width `shown` takes: the microphone, and the gap and words when
    /// they show.
    func width(_ shown: Shown) -> CGFloat {
        let glyphWidth = ceil(glyph.intrinsicContentSize.width)
        switch shown {
        case .none: return 0
        case .glyph: return glyphWidth
        case .glyphAndWords: return glyphWidth + Self.glyphGap + ceil(words.intrinsicContentSize.width)
        }
    }

    /// Shows `shown` of the hint, in `ink`.
    func show(_ shown: Shown, ink: UIColor) {
        self.shown = shown
        isHidden = shown == .none
        let withWords = shown == .glyphAndWords
        words.isHidden = !withWords
        // The old end goes before the new one comes: both at once conflict.
        let (end, other) = withWords ? (endsAfterWords, endsAfterGlyph) : (endsAfterGlyph, endsAfterWords)
        other.isActive = false
        end.isActive = true
        glyph.tintColor = ink
        words.textColor = ink
    }
}
