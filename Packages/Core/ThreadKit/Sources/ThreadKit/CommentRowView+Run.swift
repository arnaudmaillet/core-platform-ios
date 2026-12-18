import UIKit

/// A row inside a conversation's run (#3029): no face and no name line — the
/// run's first message draws them — and the text where it always is.
extension CommentRowView {
    /// Shows or hides the face and the `Name · time` line.
    ///
    /// ⚠️ THE TEXT KEEPS ITS LEADING EDGE. The face leaves the row's stack, so
    /// the row steps in by the face's column (`rowInset`): a run's messages
    /// read as one straight column under its first one's text. The face is
    /// still configured, so showing it again is only a flag.
    public func setRunHeader(shown: Bool) {
        guard shown != showsRunHeader else { return }
        showsRunHeader = shown
        avatarView.isHidden = !shown
        headerRow?.isHidden = !shown
        refreshTypeDrivenGeometry()
        setNeedsLayout()
    }

    /// Whether the face and the name line show. Tests.
    public var drawsRunHeader: Bool { showsRunHeader }

    /// Whether anything shows under the header: words, an attachment, an
    /// accessory. A run's row with none (a photo, a voice, a shared post on
    /// its own) has nothing to draw, and its cell leaves it out.
    public var drawsContentBelowHeader: Bool {
        !bodyTextLabel.isHidden || !attachmentSlot.isHidden || bodyAccessory != nil || bodyFooter != nil
    }

    /// The row's leading inset: a reply's indent, plus the face's column
    /// when the face is not drawn.
    func rowInset(for traits: UITraitCollection) -> CGFloat {
        replyInset(for: traits)
            + (showsRunHeader ? 0 : Self.avatarSize(for: traits) + Self.avatarGap)
    }

    /// A reply's indent alone — what the body's width is measured from, the
    /// face's column counted apart (`bodyWidth`).
    func replyInset(for traits: UITraitCollection) -> CGFloat {
        isReplyRow ? Self.replyIndent(for: traits) : 0
    }
}
