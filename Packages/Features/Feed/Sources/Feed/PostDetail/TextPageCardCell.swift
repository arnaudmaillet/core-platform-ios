import DesignSystem
import MediaCore
import PostGrid
import UIKit

/// How a post is drawn at the head of its comments (#2704, #3174, the owner
/// 2026-12-04 and 2026-12-25): the stream's first row is the post's card from
/// the post lists (`PostGridListRowCell`, the row the profile's Posts tab
/// draws), not a copy of it, with a hairline under it — on a text page, in a
/// media post's comments sheet and on a text post just published alike. No
/// variant for one of them.
///
/// The card is always drawn; this is what the screen hosting the panel makes
/// its controls do. Where things open, and which field 💬 focuses, are all
/// that differs between hosts.
@MainActor
struct TextPageCaptionCard {
    /// Whether the panel is a text post's page in its feed, whose hidden
    /// stream holds its work until it is shown (`CommentStream+Hidden`).
    var standsOnTextPage = false
    /// The screen's actions on the card: the like stakes, the star saves, the
    /// share opens the sheet, the comment count focuses the composer, the
    /// author's Follow and face (`SnapFeedViewController+TextPage`).
    let bind: (PostGridListRowCell) -> Void
}

/// The stream's row holding the post's card (#2704), wherever a post's
/// comments are listed (#3174).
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
        // UIKit scales a floating sheet (0.96 on a 17 Pro Max): a line of one
        // pixel fell between two and was not drawn at all (#3174).
        rule.layer.allowsEdgeAntialiasing = true
        contentView.addSubview(rule)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The cap on a post over its comments (#2844, `TextPagePostCap`): past
    /// `limit`, its words are cut on a whole line ending in "… See more",
    /// which unfolds them in place and calls `onUnfold`.
    struct Fold {
        /// Half the comments' room: the page's between the bar and the
        /// toolbar, the sheet's between its bar and its composer (#3174).
        var limit: CGFloat
        /// The reader unfolded the post since arriving (or since the sheet
        /// opened).
        var unfolded: Bool
        var onUnfold: () -> Void
    }

    /// The cap on the post; nil shows it whole (a text post just published).
    private var fold: Fold?
    /// The cap last decided, and what it was decided for.
    private struct DecidedCap {
        var width: CGFloat
        var caption: String
        var limit: CGFloat
        var lines: Int?
    }
    private var decidedCap: DecidedCap?
    private var caption = ""

    /// The post: whole, or capped at half the page while `fold` says so.
    func configure(with post: GalleryPost, imagePipeline: ImagePipeline, fold: Fold? = nil) {
        card.configure(with: post, imagePipeline: imagePipeline, captionExpanded: true)
        caption = post.caption
        self.fold = fold
        decidedCap = nil
        card.onRevealFullCaption = { [weak self] in
            self?.fold?.unfolded = true
            self?.decidedCap = nil
            self?.fold?.onUnfold()
        }
        setNeedsLayout()
    }

    /// A new cap on the same post, decided at the next measure: a stand-in
    /// learns the page's room after it was configured (#2855).
    func updateFold(_ fold: Fold?) {
        self.fold = fold
        decidedCap = nil
        setNeedsLayout()
    }

    /// The row's height at `width` (the row's own), its post capped as
    /// `fold` says: what the stream's cut measures.
    func height(atWidth width: CGFloat) -> CGFloat {
        let cardWidth = width + 2 * Self.bleed
        return cardHeight(width: cardWidth) + Self.ruleGap + Surface.hairline(for: traitCollection) + Self.afterRule
    }

    private var cardWidth: CGFloat { bounds.width + 2 * Self.bleed }

    /// Caps the words for a card `width` wide (`TextPagePostCap`): measured
    /// whole, then cut to the lines that keep the card within the fold's
    /// limit. Decided once per width, words and limit.
    private func applyFold(width: CGFloat) {
        guard width > 0 else { return }
        guard let fold, !fold.unfolded else {
            if decidedCap?.lines != nil { card.capCaption(atLines: nil, revealTitle: TextPagePostCap.revealTitle) }
            decidedCap = DecidedCap(width: width, caption: caption, limit: 0, lines: nil)
            return
        }
        if let decided = decidedCap, abs(decided.width - width) < 0.5, decided.caption == caption,
           abs(decided.limit - fold.limit) < 0.5 { return }
        card.capCaption(atLines: nil, revealTitle: TextPagePostCap.revealTitle)
        let whole = PostGridListRowCell.captionLineCount(caption, cardWidth: width, compatibleWith: traitCollection)
        let lines = TextPagePostCap.captionLines(
            cardHeight: measuredCardHeight(width: width), captionLines: whole,
            lineHeight: PostGridListRowCell.captionLineHeight(compatibleWith: traitCollection), limit: fold.limit
        )
        if let lines { card.capCaption(atLines: lines, revealTitle: TextPagePostCap.revealTitle) }
        decidedCap = DecidedCap(width: width, caption: caption, limit: fold.limit, lines: lines)
    }

    /// The card's height at `width` (the card's own), as a list measures its
    /// row, its words capped as the fold says.
    private func cardHeight(width: CGFloat) -> CGFloat {
        applyFold(width: width)
        return measuredCardHeight(width: width)
    }

    private func measuredCardHeight(width: CGFloat) -> CGFloat {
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
