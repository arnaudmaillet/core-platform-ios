import CoreNavigation
import DesignSystem
import LaunchArguments
import UIKit

// THE PLACEHOLDER NEVER MOVES (#2913, the owner 2026-12-13): at the text's
// start in every state. #2183's centred "Hold for voice, tap to type" at
// rest, which jumped to the leading edge with other words on focus, goes.
//
//     rest, where the field records   Message… · hold for voice
//     focused                         Message…
//
// - The hint is quieter (a smaller size, a fainter grey): tapping a field to
//   type goes without saying, the hold is invisible and needs saying.
// - It goes on focus; the words stay where they were.
// - Where the words and the hint don't fit (a narrow host, a long "Comment
//   as …"), the hint drops first (`fitPlaceholder`).
extension CommentsInputBar {
    /// The hold's hint, after the words where the field records.
    static let voiceHint = "hold for voice"
    /// Between the words and the hint.
    static let voiceHintSeparator = " · "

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
    /// short of the send.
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
        renderPlaceholder(showsHint: false)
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
    /// and "hold for voice" after them, at rest, where the field records —
    /// never for a guest or a reply (a reply is armed with the keys up).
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

    /// Whether words and hint `needed` points wide fit in `available`. Pure,
    /// for tests.
    static func placeholderHintFits(needed: CGFloat, available: CGFloat) -> Bool {
        available > 0 && needed <= available
    }

    /// The hint shows only where it fits, beside the words: it drops first.
    /// Run on every layout pass, once the field's width is known.
    func fitPlaceholder() {
        guard let hint = placeholderHint else { return renderPlaceholder(showsHint: false) }
        let font = textView.font ?? .appFont(forTextStyle: .body)
        let words = (placeholderWords as NSString).size(withAttributes: [.font: font]).width
        let tail = (Self.voiceHintSeparator + hint) as NSString
        let needed = ceil(words + tail.size(withAttributes: [.font: Self.voiceHintFont]).width)
        let inset = Self.placeholderInset(padding: textView.textContainer.lineFragmentPadding)
        let available = field.bounds.width - inset - sendSlotWidth.constant - Spacing.sm
        renderPlaceholder(showsHint: Self.placeholderHintFits(needed: needed, available: available))
    }

    /// The hint's size: a step under the words'.
    static var voiceHintFont: UIFont { .appFont(forTextStyle: .subheadline) }

    private func renderPlaceholder(showsHint: Bool) {
        let font = textView.font ?? .appFont(forTextStyle: .body)
        let text = NSMutableAttributedString(
            string: placeholderWords,
            attributes: [.font: font, .foregroundColor: Self.placeholderInk(for: configuration.ground)]
        )
        if showsHint, let hint = placeholderHint {
            text.append(NSAttributedString(
                string: Self.voiceHintSeparator + hint,
                attributes: [.font: Self.voiceHintFont, .foregroundColor: Self.voiceHintInk(for: configuration.ground)]
            ))
        }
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
    /// Whether the hold's hint shows after the words now.
    var debugShowsVoiceHint: Bool {
        placeholderLabel.text?.hasSuffix(Self.voiceHintSeparator + Self.voiceHint) == true
    }
    /// The placeholder's words, without the hint.
    var debugPlaceholderWords: String { placeholderWords }
    /// The hint the field promises now, shown or dropped for room.
    var debugPlaceholderHint: String? { placeholderHint }
    #endif
}
