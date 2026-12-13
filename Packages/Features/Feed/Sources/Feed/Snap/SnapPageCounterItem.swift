import CoreModels
import DesignSystem
import UIKit

/// "2/5" at the top bar's trailing end over a gallery (#2784, the owner
/// 2026-12-08): the page strip's counter left the strip, and the 2 pt strip
/// alone barely said the post had more pages. In the top bar it reads as the
/// page's information, not something laid over the photograph, so it can
/// stay. The bar draws its bubble (R5).
///
/// - A PAGE TURNED keeps the item: its words change in place, with no
///   animation (#2331: keep the instance), so the bar never re-runs its
///   items for a page change.
/// - ANOTHER POST gets a NEW item (#2878), and NO IDENTIFIER: the bar
///   matches the two by their place and runs its own transition, the old
///   value blurring out, the bubble's width morphing, the new value blurring
///   in. A word changed in place, or a new item under the same identifier,
///   swaps in one frame (measured: `BarItems.morphingContainer`).
/// - Monospaced digits, and as wide as the post's widest value ("12/12"):
///   the bubble holds its width through the post's pages.
/// - Only over a gallery of two pages or more (`SnapLayoutBars`).
@MainActor
final class SnapPageCounterItem {
    static let font = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold)

    private var label: PaddedLabel
    private(set) var item: UIBarButtonItem
    /// The post whose pages it counts.
    private(set) var postID: PostID?

    init() {
        label = PaddedLabel()
        item = BarItems.morphingContainer(view: label)
        Self.dress(label)
    }

    /// What it reads now.
    var text: String? { label.text }

    /// Its width: the post's widest value's, whatever the page.
    var width: CGFloat { label.intrinsicContentSize.width }

    /// The page the viewer is on, of `count`, on `post`.
    ///
    /// Another post than the one counted: a new item, which the next run of
    /// the bar hands over animated (`SnapLayoutBars`). The same post (a page
    /// turned): the words in place, outside any animation that may be
    /// running (a carousel's own scroll).
    func set(page: Int, of count: Int, on post: PostID?) {
        if let post, let counted = postID, counted != post { remint() }
        if let post { postID = post }
        let text = "\(page + 1)/\(count)"
        guard label.text != text else { return }
        UIView.performWithoutAnimation {
            label.text = text
            label.widest = "\(count)/\(count)"
            label.accessibilityLabel = "Page \(page + 1) of \(count)"
            item.accessibilityLabel = label.accessibilityLabel
            label.invalidateIntrinsicContentSize()
        }
    }

    /// A new item round a new label: the old one keeps its value for the
    /// bar's transition out.
    private func remint() {
        label = PaddedLabel()
        Self.dress(label)
        item = BarItems.morphingContainer(view: label)
    }

    private static func dress(_ label: PaddedLabel) {
        label.font = Self.font
        label.textColor = .white
        label.textAlignment = .center
        label.setContentHuggingPriority(.required, for: .horizontal)
        let tall = label.heightAnchor.constraint(equalToConstant: BarItems.bubbleHeight)
        tall.priority = .init(999)
        tall.isActive = true
    }

    /// The words with room around them inside the bar's bubble, as wide as
    /// the widest value the post can read.
    private final class PaddedLabel: UILabel {
        var widest = ""

        override var intrinsicContentSize: CGSize {
            let size = super.intrinsicContentSize
            let widest = (widest as NSString).size(withAttributes: [.font: SnapPageCounterItem.font]).width
            return CGSize(width: max(size.width, ceil(widest)) + 2 * Spacing.md, height: size.height)
        }
    }
}
