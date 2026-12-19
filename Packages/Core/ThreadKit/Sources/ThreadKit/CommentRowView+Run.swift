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
        // ⚠️ NOTHING OF THE DELIVERY WITHOUT THE NAME LINE: the spinner, the
        // red mark and the time's bounce-in are the row's own views, pinned
        // to the line, not inside it. Hidden, the line kept its last frame,
        // and a message sent inside a run bounced its hour in over its words
        // (filmed by the owner, 2026-12-19). An empty mask hides them whatever
        // their animations do with alpha and transform.
        for view in [sendingSpinner, failedMark, timeReveal] as [UIView] {
            view.mask = shown ? nil : UIView()
        }
        refreshTypeDrivenGeometry()
        setNeedsLayout()
    }

    /// Whether the face and the name line show. Tests.
    public var drawsRunHeader: Bool { showsRunHeader }

    /// Whether the delivery's spinner, mark and time reveal can draw. Tests.
    public var drawsDeliveryIndicators: Bool { timeReveal.mask == nil && sendingSpinner.mask == nil }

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
