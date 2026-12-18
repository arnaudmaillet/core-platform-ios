import UIKit

// The segment row, out of `PagedTabBar.swift`, which may not grow
// (`FileSizeGuardTests`), when the titles' fold gave it a second job (#3007).

/// ⚠️ **The selection lens is built entirely out of segment FRAMES, and a stack
/// view positions its arranged subviews in its OWN `layoutSubviews` — which
/// runs after its superview's.** So every place the bar derives the lens
/// (`layoutSubviews`, `setBadge`, `setProgress`) is reading frames from the
/// previous pass. That is invisible while the segments never change size, and
/// it is the whole bug the moment a badge widens one: measured on a badge
/// arriving, the row had its new width (184) while its segments still carried
/// the frames they had at the old one (77 each, against a pinned 91) — so the
/// lens framed 77pt of a 91pt segment and the "99" it was supposed to enclose
/// rendered outside its own selection pill, permanently, because nothing ever
/// asked again.
///
/// `layoutIfNeeded()` on an ancestor does NOT fix it: when nothing is flagged
/// dirty at that instant the call is a no-op, and the stack still lays its
/// children out later in the same pass. The only reliable moment is this one.
final class SegmentRow: UIStackView {
    /// Fired after every layout pass, once the arranged subviews have frames.
    var onLayout: (() -> Void)?

    /// True while `layOutNow` lays the row out for a caller that reads the
    /// frames itself: `onLayout` is not told, so the lens is not placed twice.
    private var laysOutForCaller = false

    override func layoutSubviews() {
        super.layoutSubviews()
        // Safe to drive the lens from here: it is a SIBLING of this row inside
        // the scroll content, so positioning it touches nothing this pass owns
        // and cannot re-enter.
        if !laysOutForCaller { onLayout?() }
    }

    /// Lays the segments out NOW, under `strip` (the scroll view whose
    /// content holds the row), for a caller about to read their frames.
    ///
    /// ⚠️ THE TITLES' FOLD RE-PINS THE WIDTHS IN THE MIDDLE OF A PROGRESS
    /// (#2953), and the lens read the segments' frames before the row had laid
    /// them out (#3007, the owner's 60 fps recording, 2026-12-17): a tap from
    /// Posts to Channels set the pill flying to where Channels stood while
    /// Posts still had its title — 22 pt past its rest in a bare strip, 29 in
    /// a navigation bar (`PagedTabBarFoldTargetTests`) — and the row's own
    /// pass then sent it on a second trip back. Here the row is flagged and
    /// its strip laid out at once — the width constraints just changed, so
    /// the pass has real work and the frames come out final — and the caller
    /// derives the lens from them in the same turn.
    func layOutNow(in strip: UIView) {
        laysOutForCaller = true
        defer { laysOutForCaller = false }
        setNeedsLayout()
        strip.setNeedsLayout()
        strip.layoutIfNeeded()
    }
}
