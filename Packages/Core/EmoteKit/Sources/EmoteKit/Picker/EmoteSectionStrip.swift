import DesignSystem
import UIKit

/// The section icons outside the keyboard (#3215): at their own size and
/// spacing, in a row that scrolls sideways when they do not all fit, fading
/// where it is cut. The section on show is always brought into view.
@MainActor
final class EmoteSectionStrip: UIScrollView {
    /// From one icon's centre to the next: the bar's own spacing before the
    /// arrow stood beside it (11 icons across 364 pt).
    static let pitch: CGFloat = 35
    /// From the bar's ends to the first and the last icon's column.
    static let endInset: CGFloat = 5

    private var buttons: [UIButton] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        alwaysBounceVertical = false
        delaysContentTouches = false
        scrollsToTop = false
        contentInsetAdjustmentBehavior = .never
        accessibilityIdentifier = "reaction-panel.sections"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ buttons: [UIButton]) {
        self.buttons.forEach { $0.removeFromSuperview() }
        self.buttons = buttons
        buttons.forEach(addSubview)
        contentOffset = .zero
        setNeedsLayout()
    }

    override func touchesShouldCancel(in view: UIView) -> Bool { true }

    /// Laid out on every scroll step too, which moves the fade.
    override func layoutSubviews() {
        super.layoutSubviews()
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(
                x: Self.endInset + CGFloat(index) * Self.pitch, y: 0, width: Self.pitch, height: bounds.height
            )
        }
        let width = 2 * Self.endInset + CGFloat(buttons.count) * Self.pitch
        if contentSize != CGSize(width: width, height: bounds.height) {
            contentSize = CGSize(width: width, height: bounds.height)
        }
        StripEdgeFade.fadeCutEdges(of: self)
    }

    /// Section `index` on show: its icon in view, clear of the fade.
    func reveal(_ index: Int, animated: Bool) {
        guard buttons.indices.contains(index), bounds.width > 0 else { return }
        layoutIfNeeded()
        let shown = buttons[index].frame.insetBy(dx: -Self.pitch, dy: 0)
        let end = max(0, contentSize.width - bounds.width)
        let target = min(max(contentOffset.x, shown.maxX - bounds.width), shown.minX)
        let offset = CGPoint(x: min(max(0, target), end), y: 0)
        guard abs(offset.x - contentOffset.x) > 0.5 else { return }
        setContentOffset(offset, animated: animated)
    }
}
