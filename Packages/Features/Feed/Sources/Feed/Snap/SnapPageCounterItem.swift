import DesignSystem
import UIKit

/// "2/5" at the top bar's trailing end over a gallery (#2784, the owner
/// 2026-12-08): the page strip's counter left the strip, and the 2 pt strip
/// alone barely said the post had more pages. In the top bar it reads as the
/// page's information, not something laid over the photograph, so it can
/// stay. The bar draws its bubble (R5).
///
/// - ONE item, its words updated in place at each page crossed (#2331: keep
///   the instance), so the bar never re-runs its items for a page change.
/// - Monospaced digits: its width holds from "1/5" to "5/5".
/// - Only over a gallery of two pages or more (`SnapLayoutBars`).
@MainActor
final class SnapPageCounterItem {
    static let id = "feed.snap.page-counter"
    static let font = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold)

    private let label = PaddedLabel()
    private(set) lazy var item: UIBarButtonItem = BarItems.container(id: Self.id, view: label)

    init() {
        label.font = Self.font
        label.textColor = .white
        label.textAlignment = .center
        label.setContentHuggingPriority(.required, for: .horizontal)
        let tall = label.heightAnchor.constraint(equalToConstant: BarItems.bubbleHeight)
        tall.priority = .init(999)
        tall.isActive = true
    }

    /// What it reads now.
    var text: String? { label.text }

    /// The page the viewer is on, of `count`.
    func set(page: Int, of count: Int) {
        let text = "\(page + 1)/\(count)"
        guard label.text != text else { return }
        label.text = text
        label.accessibilityLabel = "Page \(page + 1) of \(count)"
        item.accessibilityLabel = label.accessibilityLabel
        label.invalidateIntrinsicContentSize()
    }

    /// The words with room around them inside the bar's bubble.
    private final class PaddedLabel: UILabel {
        override var intrinsicContentSize: CGSize {
            let size = super.intrinsicContentSize
            return CGSize(width: size.width + 2 * Spacing.md, height: size.height)
        }
    }
}
