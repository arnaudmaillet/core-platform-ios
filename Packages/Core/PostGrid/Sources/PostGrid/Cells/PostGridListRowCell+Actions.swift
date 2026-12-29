import CoreModels
import CoreStorage
import DesignSystem
import EmoteKit
import MediaCore
import MediaPlayback
import MediaUI
import UIKit
import VoiceKitUI

// The author band, the row's actions, the stake and the counts
extension PostGridListRowCell {
    /// Fired when the viewer taps the band's identity. The HOST navigates —
    /// a cell cannot reach a navigation controller and should not try.
    public var onAuthorTapped: (() -> Void)? {
        get { authorBand.onAuthorTapped }
        set { authorBand.onAuthorTapped = newValue }
    }

    /// Fired when the band's Follow or Follow back is tapped (#2419): the
    /// HOST follows. The cell cannot see the follow.
    public var onAuthorFollowTapped: (() -> Void)? {
        get { authorBand.onFollowTapped }
        set { authorBand.onFollowTapped = newValue }
    }

    /// Fired when the viewer cancels a pending request from the band's
    /// Requested (#2419): the host withdraws it.
    public var onAuthorCancelFollowRequest: (() -> Void)? {
        get { authorBand.onCancelFollowRequest }
        set { authorBand.onCancelFollowRequest = newValue }
    }

    /// Forgets the previous post's Follow and its handlers: a recycled row.
    func resetAuthorFollow() {
        onAuthorFollowTapped = nil
        onAuthorCancelFollowRequest = nil
        authorBand.setFollowOffer(.none, animated: false)
    }

    /// What the band offers beside its "..." (#2419).
    public var authorFollowOffer: AuthorFollowOffer { authorBand.followOffer }

    /// Offers `offer` beside the band's "..." (#2419): what the host's
    /// binding answers for the post's author. A bare band offers nothing.
    public func setAuthorFollowOffer(_ offer: AuthorFollowOffer, animated: Bool) {
        authorBand.setFollowOffer(offer, animated: animated)
    }

    /// The line under the band's name (#3036).
    public var authorContextLine: AuthorContextLine { authorBand.contextLine }

    /// Says who the author is to the viewer under the band's name (#3036,
    /// #3035's mapping): what the host's binding answers for the post's
    /// author. A bare band says nothing.
    public func setAuthorContextLine(_ line: AuthorContextLine, animated: Bool) {
        authorBand.setContextLine(line, animated: animated)
    }

    /// What moderation imposes on the viewer's own post, on the band (#3112).
    public func showStanding(_ standing: PostStanding?, of post: PostID) {
        authorBand.setStanding(standing, of: post)
    }

    /// The rows the band's "..." offers, asked for when it is pressed. Nil
    /// hides the control — see `PostAuthorBandView.menuActions`.
    public var authorMenuActions: (() -> [PostCardMenuAction])? {
        get { authorBand.menuActions }
        set { authorBand.menuActions = newValue }
    }

    /// What a popover-shaped sheet raised from the menu should point at.
    public var authorMenuAnchor: UIView { authorBand.menuAnchor }

    /// Asks `authorMenuActions` again whether the "..." has rows: the
    /// provider's answer can change after the row was configured.
    public func refreshAuthorMenu() {
        authorBand.refreshMenuVisibility()
    }

    #if DEBUG
    /// Whether the band's "..." is drawn.
    public var debugShowsAuthorMenu: Bool { authorBand.debugShowsMenu }
    /// The band's name label, plain since #3036. Tests.
    public var debugAuthorNameLabel: FriendsNameLabel { authorBand.debugNameLabel }
    /// The line under the band's name (#3036). Tests.
    public var debugAuthorContextLine: AuthorContextLineView { authorBand.debugContextLine }
    /// Whether anything is drawn on the band's face: never (#2603). Tests.
    public var debugAuthorFaceIsMarked: Bool { authorBand.debugFaceIsMarked }
    /// The band's Follow (#2419). Tests.
    public var debugAuthorFollowButton: AuthorFollowButton { authorBand.debugFollowButton }
    /// A tap on the band's identity, as a finger's would land (#2145). Tests.
    public func debugTapAuthor() { authorBand.debugOpening.debugTap() }
    #endif

    /// What the VIEWER has staked on this post: the heart turns the points'
    /// red once there is any.
    ///
    /// ⚠️ **THE COUNT STAYS THE POST'S.** Adding the viewer's stake to it was
    /// the first version, and it put two numbers on one post: the card said
    /// 301 while the post page it opens — and the flight card between them —
    /// said 271, because the feed shows the viewer's stake on its own anchor
    /// (the rail's red count) rather than inside the likes. The card follows
    /// the feed instead: the receipt is the red heart and a "+N" rising off
    /// the chip, the rail's own receipt.
    ///
    /// Since #896 the post's count is the app's live one, where the stake is
    /// counted once (`PostCardStaking`, `WalletStakeLikes`): the card, its
    /// flight card, the post page and the feed draw one number.
    public func setViewerStake(_ total: Int) {
        guard total != viewerStake else { return }
        viewerStake = total
        applyReactionCount(animated: true)
    }

    /// The stake landed: "+N" rises off the chip in the points' red and the
    /// heart pops — the rail's confirmation, on a card.
    public func playStakeConfirmation(amount: Int) {
        stakeReceipt.spend(amount)
        popLike()
    }

    /// The heart's pop, unless its own animation answers the tap (#3179).
    func popLike() {
        guard !likesAction.iconAnswersTap else { return }
        StakeReceipt.pop(likesAction.imageView ?? likesAction)
    }

    /// The comments open over this very card (the text page's composer, the
    /// comments sheet's field): 💬 stays on screen and plays its animation
    /// (#3179). In a list the tap opens the post, and the icon leaves. A
    /// recycled row forgets it.
    public func animatesCommentsIcon(_ animates: Bool) {
        commentsAction.animate(animates ? .comment : nil)
    }

    /// The previous post's comments, and their icon's answer.
    func resetComments() {
        onCommentsTapped = nil
        animatesCommentsIcon(false)
    }

    /// An undo's receipt: "−N" sinking, in grey — an undo is not a payout.
    public func playStakeRefund(amount: Int) {
        stakeReceipt.refund(amount)
    }

    /// The wallet refused (balance, or the post's cap): the chip shakes its
    /// head.
    public func playStakeDenied() {
        stakeReceipt.refuse()
    }

    /// The chip's receipts, DesignSystem's (#2529), floating in the cell's
    /// content view rather than in the chip, which clips to its capsule.
    private var stakeReceipt: StakeReceipt {
        StakeReceipt(anchor: likesAction, host: contentView, style: .compact, ground: .page)
    }

    public var postLikeCount: Int64? { configuredReactionCount }

    public func showLikeCount(_ count: Int64) {
        guard baseReactionCount != nil, baseReactionCount != count else { return }
        baseReactionCount = count
        applyReactionCount(animated: true)
    }

    #if DEBUG
    /// The like count the card draws — nil while it draws none.
    public var debugReactionCount: Int64? { baseReactionCount }
    #endif

    /// The like chip's long press (#3077: the text page's reaction rail),
    /// nil for none: the chip's own hold (`AppControl.onHold`) — `held`, the
    /// finger taken, no like on the lift — and VoiceOver's "React". Only on
    /// a chip that stakes; a recycled row drops it with its stake.
    public var onLikeHold: (() -> Void)? {
        get { likesAction.onHold }
        set {
            likesAction.onHold = newValue
            likesAction.accessibilityCustomActions = newValue.map { hold in
                [UIAccessibilityCustomAction(name: "React") { _ in
                    hold()
                    return true
                }]
            }
        }
    }

    /// The like chip's tap, as a finger's: its haptic and its stake — the
    /// reaction rail's ❤️ (#3077, the owner: the same heart as the chip).
    public func like() {
        likesAction.sendActions(for: .primaryActionTriggered)
    }

    /// What the reaction rail opens on (#3077): the like chip, and its glyph,
    /// in the chip's own space.
    public var likeHoldSource: (view: UIView, anchor: CGRect) {
        let glyph = likesAction.imageView
            .map { $0.convert($0.bounds, to: likesAction) }
            .flatMap { $0.isEmpty ? nil : $0 }
        return (likesAction, glyph ?? likesAction.bounds)
    }

    /// The row of actions, the like chip's: the reaction rail stands over it
    /// (#3215).
    public var actionRow: UIView { metaRow }

    /// The post's text, over that row: the rail covers its last lines.
    public var textAboveActions: UIView { captionLabel }

    /// The like chip. Staked, the button's own filled heart in the Points
    /// pink — no `LikesHeartView` laid over it (#1186): that overlay showed the
    /// like twice and left a mark during the hero flight home, and the hearts
    /// are solid since #1178.
    static func makeLikesAction() -> AppIconButton {
        PostCardAction.make(symbol: ActionSymbol.like, label: "Likes", selectedTint: LikesSymbol.tint)
    }

    /// A second like chip, for the reaction library to carry down (#3215):
    /// its symbol, count and like are the row's, set with them
    /// (`applyReactionCount`) for as long as the caller holds it.
    public func makeLikeTwin() -> AppIconButton {
        let twin = Self.makeLikesAction()
        twin.animate(onStake == nil ? nil : .heart)
        twin.accessibilityLabel = likesAction.accessibilityLabel
        likeTwin = twin
        applyReactionCount(animated: false)
        return twin
    }

    /// How much of the row's own like chip shows, its double out: 0 or 1, or
    /// between under Reduce Motion.
    public var likeOpacity: CGFloat {
        get { likesAction.alpha }
        set { likesAction.alpha = newValue }
    }

    /// The like chip's hold recogniser: its finger, still down once the
    /// rail opened, drags the full panel open (#3078).
    public var likeHoldFinger: UIGestureRecognizer? { likesAction.holdRecognizer }

    func applyStakeWiring() {
        let stakes = onStake != nil
        likesKeepsGlyph = stakes
        likesAction.animate(stakes ? .heart : nil)
        if !stakes, onLikeHold != nil { onLikeHold = nil }
        // A counter until the host stakes through it: with no stake the
        // touch is the card's, and opens the post.
        likesAction.isUserInteractionEnabled = stakes
        likesAction.holdFreezesScrolling = stakes
        // One like per viewer (#3084): "Like", selected when liked (`AppControl`).
        let label = ReactionToggle.isOn ? "Like" : "Like, stakes \(StakeMenu.likes(stakeTapAmount))"
        likesAction.accessibilityLabel = stakes ? label : "Likes"
        applyReactionCount(animated: false)
        // A count-less post's heart may have just appeared at the line's end,
        // and the end hangs by what is there.
        syncClosingLine()
    }

    /// The post's own count, and the heart inked by whether the viewer has a
    /// stake on it.
    /// Takes `post`'s counters and nothing else — for a refresh whose only
    /// news is a number. A `configure` (or a collection view's reconfigure)
    /// re-dresses the whole card, media included, and re-measures it; a count
    /// is a capsule's text.
    public func updateCounts(from post: GalleryPost) {
        baseReactionCount = post.reactionCount
        applyReactionCount(animated: true)
        applyCommentCount(post.commentCount, animated: true)
    }

    /// The likes: the post's count, and the heart turned to the points' red
    /// glyph once the viewer has a stake — a symbol replace and the state
    /// tint, the count rolling (#934). Animated only for news on the post the
    /// row is already showing, never for a row bound to a new one.
    func applyReactionCount(animated: Bool) {
        let staked = viewerStake > 0
        let content = AppIconButton.Content(
            symbol: staked ? LikesSymbol.glyph : ActionSymbol.like,
            count: Self.drawnCount(baseReactionCount)
        )
        for button in [likesAction, likeTwin].compactMap({ $0 }) {
            let animates = animated && actionsAnimate && button.window != nil && !button.isHidden
            button.iconSubject = boundPostID
            button.setContent(content, animated: animates)
            button.setSelected(staked, animated: animates)
        }
        likesAction.isHidden = baseReactionCount == nil && !likesKeepsGlyph
    }

    /// The comment count, the same way; none hides the action.
    func applyCommentCount(_ count: Int64?, animated: Bool) {
        let animates = animated && actionsAnimate && commentsAction.window != nil && !commentsAction.isHidden
        commentsAction.setContent(
            .init(symbol: ActionSymbol.comments, count: Self.drawnCount(count)), animated: animates
        )
        commentsAction.isHidden = count == nil
    }

    /// The number a count's slot writes: none at zero, the glyph alone in its
    /// slot (#2441).
    static func drawnCount(_ count: Int64?) -> Int? {
        guard let count, count > 0 else { return nil }
        return Int(clamping: count)
    }


    /// The previous post's star, and its motion.
    func resetBookmark() {
        isBookmarked = false
        bookmarkAction.stopIcon()
    }

    func applyBookmarkGlyph() {
        let animates = actionsAnimate && bookmarkAction.window != nil && !bookmarkAction.isHidden
        bookmarkAction.iconSubject = boundPostID
        bookmarkAction.setContent(.symbol(isBookmarked ? ActionSymbol.saved : ActionSymbol.save), animated: animates)
        bookmarkAction.setSelected(isBookmarked, animated: animates)
        bookmarkAction.accessibilityLabel = isBookmarked ? "Saved" : "Save"
    }

    /// Draws the band's "..." without wiring it — for a transition's stand-in
    /// card, which must look like the row it stands in for. See
    /// `PostAuthorBandView.showMenuControlAsScenery`.
    public func showAuthorMenuControlAsScenery() {
        authorBand.showMenuControlAsScenery()
    }

    /// Draws the band's repost, save and share controls without wiring them, for the
    /// same reason and with the same care as the "..." above: a stand-in must
    /// show what the ROW shows, and both ways of being wrong end the transition
    /// with a control appearing or disappearing in the last frame.
    ///
    /// The capability existed on the band and nothing in the app called it, so
    /// every text dismissal flew a card whose header was missing its trailing
    /// pill — the one visible difference between the window and the row it
    /// lands on.
    public func showRowActionsAsScenery(repost: Bool, bookmark: Bool, share: Bool, saved: Bool) {
        repostAction.isHidden = !repost
        bookmarkAction.isHidden = !bookmark
        shareAction.isHidden = !share
        isBookmarked = saved
        syncClosingLine()
    }

    /// Draws the like as a STAKING row draws it, without wiring it: the heart
    /// kept when the post has no count yet, and red when the viewer has
    /// staked. For a stand-in, on the same terms as `showRowActionsAsScenery`
    /// — the landing frame swaps the stand-in for the row, and a heart
    /// changing colour in it is the pop.
    public func showStakeAsScenery(viewerStake: Int) {
        likesKeepsGlyph = true
        setViewerStake(viewerStake)
        applyReactionCount(animated: false)
        syncClosingLine()
    }

    /// The band this row is drawing — the date included — read from the row's
    /// own drawing rather than from a second look at the post: the relation
    /// marks bind to whom it names.
    public var authorBandModel: PostAuthorBandView.Model? {
        // A collapsed band draws nothing — see `PostAuthorBandView.isCollapsed`.
        authorBand.isCollapsed ? nil : authorBand.model
    }

    /// What the row's closing line is actually drawing, so a test can compare
    /// against a row rather than against a literal.
    public var visibleRowActions: (repost: Bool, bookmark: Bool, share: Bool, saved: Bool) {
        (!repostAction.isHidden, !bookmarkAction.isHidden, !shareAction.isHidden, isBookmarked)
    }
}

extension PostGridListRowCell: PostStandingShowing {}
