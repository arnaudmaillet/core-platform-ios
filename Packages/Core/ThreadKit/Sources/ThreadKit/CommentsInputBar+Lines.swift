import DesignSystem
import UIKit

// THE FIELD'S LINES (#2913): what a host's accessory row folds on — the
// quick composer's reaction rail folds into a bubble from the draft's second
// line (`ComposerAccessoryFold`) — and the field held on one line while that
// rail unfolds over a long draft (`holdsOneLine`).
extension CommentsInputBar {
    /// How many lines the draft takes at the field's width — whatever the
    /// one-line hold shows; 0 for an empty field, 1 before the field has a
    /// width.
    public var fieldLineCount: Int {
        guard textView.hasText else { return 0 }
        let width = field.bounds.width - Metrics.emoteSlotWidth
        guard width > 0 else { return 1 }
        let insets = textView.textContainerInset
        let lineHeight = textView.font?.lineHeight ?? UIFont.appFont(forTextStyle: .body).lineHeight
        let fitting = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return Self.lineCount(fitting: fitting, verticalInsets: insets.top + insets.bottom, lineHeight: lineHeight)
    }

    /// The lines a text `fitting` points tall holds, its insets aside: the
    /// nearest whole count, at least one. A text view lays a line out a
    /// little taller than the font's `lineHeight`, so the count rounds.
    /// Pure, for tests.
    static func lineCount(fitting: CGFloat, verticalInsets: CGFloat, lineHeight: CGFloat) -> Int {
        guard lineHeight > 0 else { return 1 }
        let lines = (fitting - verticalInsets) / lineHeight
        return max(1, Int(lines.rounded()))
    }

    /// The field down to one line, or back to its draft's height — in the
    /// field's growth spring, with the host's layout (`updateFieldHeight`).
    func applyHoldsOneLine() {
        if updateFieldHeight(animated: true) { setNeedsLayout() }
        showLastLineIfHeld()
        applyHeldLineMask()
    }

    /// Held on one line, the field shows its LAST line, where the caret is:
    /// nothing is lost, the text is all there, scrolled inside.
    func showLastLineIfHeld() {
        guard holdsOneLine, textView.isScrollEnabled else { return }
        textView.layoutIfNeeded()
        let bottom = max(0, textView.contentSize.height - textView.bounds.height)
        textView.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
    }

    /// Held on one line, the line above the last shows its foot in the
    /// field's top inset (filmed in the simulator, 2026-12-13): the band is
    /// cut away, a 2 pt feather above the last line's top, so the field
    /// reads as ONE line. The mask rides the text view's bounds, which move
    /// as it scrolls (`scrollViewDidScroll`).
    func applyHeldLineMask() {
        guard holdsOneLine, textView.isScrollEnabled, textView.bounds.height > 0 else {
            if textView.layer.mask is HeldLineMask { textView.layer.mask = nil }
            return
        }
        let mask = (textView.layer.mask as? HeldLineMask) ?? {
            let made = HeldLineMask()
            made.colors = [UIColor.clear.cgColor, UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor]
            textView.layer.mask = made
            return made
        }()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = textView.bounds
        let height = textView.bounds.height
        let top = min(0.5, textView.textContainerInset.top / height)
        let feather = max(0, top - Self.heldLineFeather / height)
        mask.locations = [0, NSNumber(value: Double(feather)), NSNumber(value: Double(top)), 1]
        CATransaction.commit()
    }

    /// The held field's cut: the last few points above the last line's top.
    static let heldLineFeather: CGFloat = 2

    /// The held field scrolled: its mask follows its bounds.
    @objc public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === textView else { return }
        applyHeldLineMask()
    }
}

/// The held field's fade, its own class so no other mask is ever taken.
final class HeldLineMask: CAGradientLayer {}
