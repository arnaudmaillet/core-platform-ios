import DesignSystem
import MediaCore
import PostGrid
import UIKit

/// How a text post's page draws its post (#2704, the owner 2026-12-04): the
/// stream's first row is the post's card from the post lists
/// (`PostGridListRowCell`, the row the profile's Posts tab draws), not a copy
/// of it, with a hairline under it. The card names the author, once: the
/// page's bars carry neither the author nor the balance. Set by the screen
/// hosting the panel, on a text page only: a media post's comments sheet
/// keeps its caption row.
@MainActor
struct TextPageCaptionCard {
    /// The screen's actions on the card: the like stakes, the star saves, the
    /// share opens the sheet, the comment count focuses the composer, the
    /// author's Follow and face (`SnapFeedViewController+TextPage`).
    let bind: (PostGridListRowCell) -> Void
}

/// The stream's row holding the post's card (#2704).
///
/// The card stands where a list's row stands: the stream keeps a 16 pt
/// margin, a list's row 4 pt (`PostGridListLayout.rowInset`) with its words
/// 12 pt further in, so the card reaches past the stream's margins by the
/// difference and its words stand on the comments' column. The hairline under
/// it spans the screen, as a list's separator does.
final class TextPageCardCell: UICollectionViewCell {
    /// How far the card reaches past the stream's margin on each side.
    static let bleed: CGFloat = Spacing.lg - PostGridListLayout.rowInset
    /// The air between the card's foot and the hairline: a list's.
    static let ruleGap: CGFloat = PostGridListRowCell.separatorOffset
    /// The air under the hairline, before the first comment's face.
    static let afterRule: CGFloat = Spacing.md

    let card = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: 360, height: 200))
    private let rule = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        contentView.clipsToBounds = false
        // A row, not a shelf's card: no ground, no corner, no edge (#2243).
        card.dress = .row
        card.rowSeparators = .none
        contentView.addSubview(card)
        rule.backgroundColor = .separator
        rule.isUserInteractionEnabled = false
        contentView.addSubview(rule)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The post, whole: a page never truncates its post (#2042).
    func configure(with post: GalleryPost, imagePipeline: ImagePipeline) {
        card.configure(with: post, imagePipeline: imagePipeline, captionExpanded: true)
        setNeedsLayout()
    }

    private var cardWidth: CGFloat { bounds.width + 2 * Self.bleed }

    /// The card's height at `width` (the card's own), as a list measures its row.
    private func cardHeight(width: CGFloat) -> CGFloat {
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0))
        attributes.frame = CGRect(x: 0, y: 0, width: width, height: 200)
        return card.preferredLayoutAttributesFitting(attributes).frame.height
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = cardHeight(width: cardWidth)
        card.frame = CGRect(x: -Self.bleed, y: 0, width: cardWidth, height: height)
        let hairline = Surface.hairline(for: traitCollection)
        rule.frame = CGRect(x: -Spacing.lg, y: height + Self.ruleGap, width: bounds.width + 2 * Spacing.lg, height: hairline)
    }

    override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        let attributes = super.preferredLayoutAttributesFitting(layoutAttributes)
        let width = layoutAttributes.size.width + 2 * Self.bleed
        attributes.size.height = cardHeight(width: width) + Self.ruleGap + Surface.hairline(for: traitCollection) + Self.afterRule
        return attributes
    }

    #if DEBUG
    /// The hairline's frame in the cell. Tests.
    var debugRuleFrame: CGRect { rule.frame }
    #endif
}
