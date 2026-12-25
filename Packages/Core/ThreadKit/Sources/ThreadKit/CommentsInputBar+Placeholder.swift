import CoreNavigation
import DesignSystem
import UIKit

// THE PLACEHOLDER NEVER MOVES (#2913, the owner 2026-12-13): at the text's
// start in every state, the same words at rest and focused. No hint stands
// beside them since #3160: the microphone says it.
//
//     rest, focused                   Message…              ☺
//     a draft                         Hello wor|            ☺
//
// - The words' ink is the app's one placeholder contract (`PlaceholderInk`,
//   #3136), by the ground the composer declares.
// - They stop at the emote button, cut at their end.
extension CommentsInputBar {
    /// The placeholder in the field: on the text's first line, at its start,
    /// short of the emote button. VoiceOver reads the words off the field
    /// itself, never twice.
    func installPlaceholder() {
        placeholderLabel.adjustsFontForContentSizeCategory = true
        placeholderLabel.textAlignment = .natural
        placeholderLabel.lineBreakMode = .byTruncatingTail
        placeholderLabel.isAccessibilityElement = false
        let inset = Self.placeholderInset(padding: textView.textContainer.lineFragmentPadding)
        placeholderLabel.constrain(in: field.contentView) { parent in
            placeholderLabel.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset)
            placeholderLabel.centerYAnchor.constraint(equalTo: parent.centerYAnchor)
            // "Comment as …" runs under it otherwise.
            placeholderLabel.trailingAnchor.constraint(lessThanOrEqualTo: emoteButton.leadingAnchor)
        }
        renderPlaceholder()
    }

    /// Where the placeholder starts in the field: the text's own start.
    static func placeholderInset(padding: CGFloat) -> CGFloat { Spacing.sm + padding }

    /// The placeholder's words, resolved from every axis in one place. Pure,
    /// for tests.
    ///
    ///   a guest           → "Sign up to comment"
    ///   replying          → "Reply to Kenji…"
    ///   the host's words  → "Message…"
    ///   viewer known      → "Comment as Ava Moreau"
    ///   viewer unknown    → "Add a comment…"
    static func placeholder(isGuest: Bool, replyName: String?, hostWords: String?, viewerName: String?) -> String {
        if hostWords == nil, isGuest { return "Sign up to comment" }
        if let replyName { return "Reply to \(replyName)…" }
        if let hostWords { return hostWords }
        if let viewerName, !viewerName.isEmpty { return "Comment as \(viewerName)" }
        return "Add a comment…"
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
        placeholderWords = Self.placeholder(
            isGuest: isGuest, replyName: replyName, hostWords: defaultPlaceholder, viewerName: viewerName
        )
        renderPlaceholder()
    }

    private func renderPlaceholder() {
        textView.accessibilityLabel = placeholderWords
        let font = textView.font ?? .appFont(forTextStyle: .body)
        let text = NSAttributedString(
            string: placeholderWords,
            attributes: [.font: font, .foregroundColor: PlaceholderInk.color(on: configuration.ground)]
        )
        guard placeholderLabel.attributedText != text else { return }
        placeholderLabel.attributedText = text
    }

    /// Wears `other`'s viewer — its face and the name its placeholder says —
    /// for a composer that writes as the same viewer elsewhere on the page
    /// (a text page's quick composer, #2913: the avatar leads every host).
    public func adoptViewer(of other: CommentsInputBar) {
        setViewerIdentity(other.viewerIdentity, imagePipeline: other.viewerImagePipeline)
    }
}
