import CoreModels
import DesignSystem
import UIKit

// A comment's ♥: what it shows, and how it moves (#3179).
//
// - A tap plays the post's own heart, from the outline to the fill or back,
//   when the new state is shown in the same turn. A scrolled, reused or
//   refreshed row, and a state the server sends, are drawn still.
// - ⚠️ A ROW COSTS NOTHING UNTIL ITS HEART IS TAPPED: the icon is made by the
//   first tap, never by a scroll over many comments.

/// What a row's heart last showed, and its motion once it was tapped.
@MainActor
struct CommentHeart {
    fileprivate var isLiked = false
    fileprivate var comment: String?
    fileprivate(set) var icon: AnimatedButtonIcon?

    /// The row leaves its comment.
    mutating func reset() {
        icon?.stop()
        comment = nil
    }
}

extension CommentRowView {
    private static let heartConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)

    /// Renders the like control's state: the Points heart, the button's own filled glyph in its colour,
    /// when liked (#1128; no overlay since #1186); the quiet outline otherwise. The counter shows only a
    /// real number (zero renders bare — no lying "0"). One per viewer (#3084): read as a toggle.
    /// `comment`: whose heart it is, so another's state never plays.
    public func setLiked(_ liked: Bool, count: Int, readsAsToggle: Bool = false, of comment: String? = nil) {
        heart.isLiked = liked
        heart.comment = comment
        heart.icon?.show(isOn: liked, of: comment)
        var config = likeButton.configuration
        config?.image = LikesSymbol.likeImage(staked: liked, Self.heartConfiguration)
        config?.baseForegroundColor = .secondaryLabel
        if count > 0 {
            var title = AttributedString(CountFormatter.compactString(for: count))
            title.font = UIFont.appFont(forTextStyle: .caption1)
            config?.attributedTitle = title
        } else {
            config?.attributedTitle = nil
        }
        likeButton.configuration = config
        if readsAsToggle { likeButton.accessibilityTraits = liked ? [.button, .selected] : .button }
    }

    func likeTapped() {
        guard let onLikeTap else { return }
        if heart.icon == nil {
            heart.icon = AnimatedButtonIcon(
                .heart, role: .control, on: likeButton, configuration: Self.heartConfiguration,
                restInk: .secondaryLabel, onInk: LikesSymbol.tint
            )
        }
        // What it shows now, still: the tap starts from there.
        heart.icon?.show(isOn: heart.isLiked, of: heart.comment)
        heart.icon?.tapped()
        onLikeTap()
    }

    #if DEBUG
    /// Tests: the ♥ tapped, whether it was ever given a motion, and whether
    /// it moves.
    public func debugTapLike() { likeTapped() }
    public var debugHeartHasIcon: Bool { heart.icon != nil }
    public var debugHeartMoves: Bool { heart.icon?.isMoving == true }
    #endif
}
