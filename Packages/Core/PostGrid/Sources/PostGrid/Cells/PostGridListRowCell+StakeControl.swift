import DesignSystem
import EmoteKit
import UIKit

/// The stake session's view of a card (#2532): a readout wears the total in
/// its heart, and the list's card is a control besides — its like chip
/// stakes, and plays the session's receipts.
extension PostCardLikeReadout {
    public func showStakeTotal(_ total: Int) { setViewerStake(total) }
}

extension PostGridListRowCell: StakeControl {
    /// What the viewer has given the card's post, and what its like count
    /// leaves out.
    struct ViewerLike {
        /// Its likes from the viewer; how many reactions, where a post takes
        /// them.
        var total = 0
        /// The reactions themselves (#3216). Nil: a like is a like.
        var given: ViewerReactions?
        /// The post's other reactions, drawn with its likes as one number.
        var besideLikes: Int64 = 0
        /// The post's likes from anyone else, as the surface read them with
        /// the count (`showOthersLikes`); nil on a card nothing binds.
        var othersLikes: Int64?
    }

    var viewerStake: Int { viewerLike.total }

    /// What ☆ and ↗ go by while the server counts neither
    /// (`PostOutwardCounts`): told with the like count, never worked out from
    /// it here, because the count and the viewer's own like reach the card one
    /// after the other.
    public func showOthersLikes(_ count: Int64) {
        guard viewerLike.othersLikes != count else { return }
        viewerLike.othersLikes = count
        applySaveCount(animated: actionsAnimate && bookmarkAction.window != nil)
        applyShareCount(animated: true)
    }

    /// The same, on a card nothing binds: from what it draws.
    var othersLikes: Int64? {
        if let told = viewerLike.othersLikes { return told }
        let own = viewerLike.given.map { $0.hasHeart ? 1 : 0 } ?? viewerLike.total
        return baseReactionCount.map { max(0, $0 - Int64(own)) }
    }

    /// In one draw: the count and what stands in the ♥'s place change together.
    public func showReactions(_ given: ViewerReactions, besideLikes: Int64, animated: Bool) {
        let like = ViewerLike(
            total: given.count, given: given, besideLikes: besideLikes, othersLikes: viewerLike.othersLikes
        )
        guard like.given != viewerLike.given || besideLikes != viewerLike.besideLikes else { return }
        let isNew = viewerLike.given == nil
        viewerLike = like
        // The ♥ says "React" from now on.
        if isNew, onStake != nil { applyStakeWiring() }
        applyReactionCount(animated: animated)
    }

    /// The viewer's emotes in the ♥'s place: anything but ❤️ given once, which is
    /// the chip's own heart (#3179).
    func applyReactions(animated: Bool) {
        guard let given = viewerLike.given else {
            likesAction.glyphStandIn = nil
            likesAction.spokenCount = nil
            return
        }
        if ViewerReactionsView.standsIn(for: given) {
            let shown = likesAction.glyphStandIn as? ViewerReactionsView
            let view = shown ?? ViewerReactionsView(layout: .card)
            view.show(given, animated: animated)
            likesAction.glyphStandIn = view
            setNeedsLayout()
        } else {
            likesAction.glyphStandIn = nil
        }
        likesAction.spokenCount = { given.spoken(total: $0) }
    }

    /// A line of emotes closer together where the count before it is long: they
    /// end at the ♥'s own count, so they grow towards the other one.
    func fitReactions() {
        guard let view = likesAction.glyphStandIn as? ViewerReactionsView, view.reactions.count > 1 else { return }
        contentView.layoutIfNeeded()
        let before = metaRow.arrangedSubviews.prefix { $0 !== likesAction }.last { !$0.isHidden && $0 is AppIconButton }
        guard let own = likesAction.titleLabel, let before = before as? AppIconButton else { return }
        let count = own.convert(own.bounds, to: self)
        let other = [before.imageView, before.titleLabel].compactMap { $0 }.filter { !$0.bounds.isEmpty }
            .map { $0.convert($0.bounds, to: self) }.reduce(CGRect.null) { $0.union($1) }
        guard !count.isEmpty, !other.isNull else { return }
        let free = other.midX < count.midX ? count.minX - other.maxX : other.minX - count.maxX
        view.room = free - Self.reactionsClearance
    }

    /// Between the emotes and the two counts, in all.
    private static let reactionsClearance: CGFloat = 6

    /// The chip draws the total in its heart; the menu it raises is built
    /// when it is pressed (`stakeMenu`), so the state is not kept.
    public func showStake(total: Int, state: StakeMenu.State, animated: Bool) {
        setViewerStake(total)
    }

    public func playStakeSpend(_ amount: Int) { playStakeConfirmation(amount: amount) }
    public func playStakeRefund(_ amount: Int) { playStakeRefund(amount: amount) }
    public func playStakeRefusal() { playStakeDenied() }
    public func playLike() { popLike() }
}
