import DesignSystem
import UIKit

/// The comments empty state: a static "No comments yet" row in the band's
/// slot directly above the caption, shown when a media post HAS NO COMMENTS
/// — the count itself is the whole condition (product decision 2026-08-08).
/// Groundwork for the comment system: when the composer lands, this row is
/// where the inline "add a comment" invite goes (one `interactionRoots`
/// entry away).
///
/// A post WITH comments never gets it, not even when both live surfaces
/// gate themselves away and leave the zone blank: the comment stream is the
/// only thing allowed to speak for a post that has one, and a count standing
/// in for it reads as a substitute for the stream rather than as the stream.
/// (A brief experiment put "2 comments" in that slot; it was removed.)
///
/// Still gated on `CommentStreams.isLoaded`: an unloaded stream carries a
/// zero count too, so without that seam the row would flash on every page
/// while its fetch is in flight.
///
/// # The label recedes; it never leaves
/// The words hold at full strength for a reading beat, then settle to
/// `labelRestingOpacity` and stay there. Muted, not gone: the page gets its
/// media back, while a viewer arriving late — or glancing down after the
/// beat has passed — is still told why the zone is empty instead of being
/// left a bare glyph to interpret. The row's geometry never changes through
/// any of it, so the whole slot stays one tap into the comments.
///
/// It is a media's comment like the others (`MediaCommentView`, the stream's
/// role, #3151): no ground, the outlined letters, and the comments glyph
/// where an author's initials would be, so the placeholder reads as the
/// comment system's voice and stands in a comment's own column. Static like
/// the caption (no cycling) — and
/// TAPPABLE: it is the comments engagement's entry point (`onTap`), listed
/// in the chrome's `interactionRoots` so the cell's play/pause arbitration
/// yields to it.
///
/// An overlay in the chrome's one-directional stack: presence or absence
/// never moves the caption or anything else, so the flight replica — which
/// never receives streams — keeps identical geometry by construction.
final class SnapCommentEmptyStateView: UIView {
    /// The placeholder's copy; internal so tests pin it in one place.
    static let promptText = "No comments yet"

    /// Fired on tap — the comments engagement's entry point.
    var onTap: (() -> Void)?

    private let row = MediaCommentView(role: .stream)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        row.frame = bounds
        row.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(row)

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = Self.promptText
        renderPrompt()
        // It stands still, so both are drawn again when they change: the text
        // size, and the outline Increase Contrast widens.
        registerForTraitChanges(
            [UITraitPreferredContentSizeCategory.self, UITraitAccessibilityContrast.self]
        ) { (self: SnapCommentEmptyStateView, _) in
            self.renderPrompt()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func handleTap() {
        onTap?()
    }

    /// The words whole on one line, as tall as the face or the text.
    override var intrinsicContentSize: CGSize {
        CGSize(width: row.fittingWidth, height: max(row.role.faceSide, ceil(row.role.font.lineHeight)))
    }

    /// Shows/hides the row. Idempotent —
    /// cached stream re-emissions arrive on every page activation and must
    /// not restart the entrance. Appearing while on screen (an async load
    /// landing under the user's eyes) announces itself with a short fade,
    /// echoing the other surfaces' content-arrival entrance; off-window (the
    /// dequeue pull) it appears instantly and rides the swipe like static
    /// chrome. Fade-only, so it stays on under Reduce Motion.
    ///
    /// This row owns its own alpha, and only its own: the engagement's fade
    /// lives on the CHROME's alpha now and multiplies through. A stream
    /// re-emitting mid-engagement (cached streams re-emit on every page
    /// activation) can animate this to 1 all it likes — the chrome is at 0
    /// and nothing shows.
    func setVisible(_ visible: Bool) {
        guard isHidden == visible else { return }
        layer.removeAllAnimations()
        alpha = 1
        isHidden = !visible
        // Content landing under the viewer's eyes announces itself.
        if visible, window != nil {
            alpha = 0
            UIView.animate(withDuration: 0.2) { self.alpha = 1 }
        }
        applyLabelDwell()
    }

    // MARK: - The label's dwell

    /// How long "No comments yet" is read at full strength before it settles
    /// back, and how long the settling takes. The dwell is a READING beat,
    /// not a transition — it is generous on purpose, and it is measured from
    /// the moment the words are actually in front of someone (see
    /// `setActive`), never from when their stream landed.
    static let labelDwell: TimeInterval = 4.5
    static let labelFadeDuration: TimeInterval = 0.35
    /// Where the words SETTLE — muted, not gone. They recede so the page can
    /// have its media back, and they stay legible so a viewer arriving late
    /// (or glancing back) still gets told why the zone is empty rather than
    /// being left with a bare glyph to interpret. The letters and their
    /// outline are one picture, so they dim as a unit.
    static let labelRestingOpacity: Float = 0.45
    private static let dwellKey = "empty-state-label-dwell"

    /// Mirrors the owning page's on-screen state, the same seam the subtitle
    /// zone rides (`SnapChromeView.setSubtitlesActive`). The dwell is a
    /// READING clock, so it must not start on a page nobody is looking at —
    /// armed at the dequeue pull it would burn while the cell is off-screen
    /// and the words would already be gone by the time the page arrives.
    private var isActive = false
    private var hasArmedDwell = false

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        applyLabelDwell()
    }

    /// Rewinds the beat and reads the words again from full strength.
    ///
    /// The comments engagement is the caller: coming back out of it is a
    /// RETURN to the page, and the page introduces itself the way it did
    /// the first time. Without this the viewer closes the comments onto a
    /// pre-muted label — the one moment they have most recently expressed
    /// interest in this post's comments is the moment the explanation would
    /// be at its faintest.
    ///
    /// Unconditional restart, not a resume: `cancelLabelDwell` restores full
    /// opacity even when nothing is armed, so a row that never got to speak
    /// (engaged before its beat finished) still gets a whole one.
    func restartLabelDwell() {
        cancelLabelDwell()
        applyLabelDwell()
    }

    private func applyLabelDwell() {
        if isActive, !isHidden {
            armLabelDwell()
        } else {
            cancelLabelDwell()
        }
    }

    /// One fill-forwards keyframe rather than a timer — the band's and the
    /// zone's doctrine, for the same reason: wall-clock cadence desyncs from
    /// the layer clock while a page rides a percent-driven transition, and a
    /// layer animation also stops paying for itself the moment the page
    /// leaves the screen.
    ///
    /// The model value is parked at the RESTING opacity and the animation
    /// HOLDS the label at full strength for the dwell before ramping down
    /// onto it. Ending on the model value is what keeps backgrounding —
    /// which strips CA animations — from snapping the words back to full.
    private func armLabelDwell() {
        guard !hasArmedDwell else { return }
        hasArmedDwell = true
        let total = Self.labelDwell + Self.labelFadeDuration
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [1, 1, Self.labelRestingOpacity]
        animation.keyTimes = [0, NSNumber(value: Self.labelDwell / total), 1]
        animation.duration = total
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        row.textLayer.opacity = Self.labelRestingOpacity
        row.textLayer.add(animation, forKey: Self.dwellKey)
    }

    /// Restores the words to full strength, ready to be read again the next
    /// time this row appears — a page revisited, or the scaffold recycled
    /// onto another zero-comment post.
    private func cancelLabelDwell() {
        hasArmedDwell = false
        row.textLayer.removeAnimation(forKey: Self.dwellKey)
        row.textLayer.opacity = 1
    }

    /// The words in the stream's own type, beside the comments mark
    /// (`PostActionSymbol.comments`) that says this row speaks for the comment
    /// system rather than for a commenter.
    private func renderPrompt() {
        row.role = .stream
        row.configure(
            text: Self.promptText, face: .glyph(.comment), pipeline: nil,
            outline: OutlinedText.outline(increasedContrast: traitCollection.accessibilityContrast == .high)
        )
        invalidateIntrinsicContentSize()
    }

    #if DEBUG
    var debugRow: MediaCommentView { row }
    #endif
}
