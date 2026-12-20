import CoreModels
import DesignSystem
import EmoteKit
import PostSurfaces
import ThreadKit
import LaunchArguments
import UIKit

/// The media page's footer, drawn BY THE PAGE (#2651, the owner): under the
/// page strip, on the dark band (`SnapBarGround`), where the bottom bar's
/// items stood — the post's actions, `[↗ ☆ 💬 ♥] │ emotes` (#2779, the
/// owner's default since 2026-12-07): four icons with their counts
/// (`SnapFooterActionGroup`) in front of a horizontal strip of reaction
/// emotes (`SnapFooterEmoteStrip`), folding into 💬 as the emotes scroll.
/// The "Add a comment…" field it had is gone: 💬 opens the comments sheet,
/// whose own field writes.
///
/// ```
///   caption …
///     ══════════ page strip, 16 pt from each edge ══════════
///   ↗   ☆   💬   ♥  │  😆  🔥  👏  …      at rest
///   87 1.2K 340  12K │  340 210  96
///   💬 │ 🔥  👏  😊  ⚡  …                folded
///   ↑ the caption's leading edge, centred on the bar's old line
/// ```
///
/// ⚠️ WHY NOT THE TOOLBAR: hosted as bar items, the footer was placed by the
/// bar — at x 0, then 25, 27 and 33 pt in through a map present, scaled with
/// the card — and either jumped at the landing (the owner's seventh check)
/// or, held back until the bar stopped moving it, showed ~0.5 s after it (the
/// eighth). As the page's own views, like the caption and the strip, it
/// flies inside the card from the first frame — the flight's replica carries
/// it (`SnapZoomDestination.configureFlightChrome`) — and nothing is handed
/// over at the landing.
///
/// - **Its line**: the bar's items were centred in the bar's zone, between
///   the page's bottom margin (the toolbar's top) and the home indicator's
///   inset; the footer centres its row there, from the page's own insets.
/// - **The page strip stands 16 pt from each screen edge** on these pages,
///   Instagram's (#3012; it ran edge to edge, #2291), with the side list open
///   too, as the footer fades (`SnapFooterReveal`).
/// - **Beside Follow** (#3044, `-media-actions-beside-follow`): the icons
///   leave for the author line (`SnapAuthorLineView.setActions`), the same
///   group with its bindings, ♥ ☆ ↗ without 💬 (#3056). The emote strip goes
///   too: in its place, the comment row (`SnapFooterCommentBar`), two drops
///   of glass — the field, whose tap is 💬's (the quick composer), and the
///   comments item with the count, whose tap opens the comments sheet. No
///   emote reaction on the page.
///
/// ```
///   ( Add a comment…                ) ( 💬→ 2 )     beside Follow
/// ```
@MainActor
enum SnapPageFooter {
    /// The footer on `chrome` (a live cell's or the flight's replica), made
    /// the first time a media page shows there under the default layout;
    /// hidden otherwise.
    ///
    /// - Parameters:
    ///   - likeCount: the post's like count, the ♥'s.
    ///   - onEmote: a reaction emote's tap.
    ///   - onCommentsTap: 💬's tap, and the comment field's beside Follow:
    ///     the quick composer over the post.
    ///   - onCommentsSheet: the comments item's tap beside Follow: the
    ///     comments sheet.
    ///   - shareCount: the post's share count when the server sends one.
    ///   - actionsBesideFollow: the icons on the author line (#3044).
    static func apply(
        to chrome: SnapChromeView, shows: Bool, model: FeedItemDisplayModel, likeCount: Int64?,
        onEmote: @escaping (Emote) -> Void, onCommentsTap: @escaping () -> Void = {}, shareCount: Int64? = nil,
        actionsBesideFollow: Bool = false, onCommentsSheet: @escaping () -> Void = {}
    ) {
        let existing = installed(in: chrome)
        guard shows || existing != nil else { return }
        let footer = existing ?? install(in: chrome)
        footer.isHidden = !shows
        // The page strip across the screen on these pages, 16 pt in (#3012).
        footer.setFullWidthStrip(shows, in: chrome)
        // The bar's ♥, ☆ and ↗ (#2779): the column keeps the sound alone.
        chrome.actionColumn.actionsInFooter = shows
        footer.setActionsBesideFollow(shows && actionsBesideFollow, column: chrome.actionColumn)
        footer.alignPageBar()
        guard shows else { return }
        let post = model.id
        let count: (Emote) -> Int = { emote in FakeEmoteCounts.count(for: emote, on: post) }
        // Beside Follow, the comment row in the strip's place (#3056).
        if let bar = footer.commentBar {
            bar.onCompose = onCommentsTap
            bar.onOpenComments = onCommentsSheet
            bar.setCount(model.cardMetrics?.comments.map { Int(clamping: $0) })
        }
        // Most counted first, ONCE per post: the replica and the landed page
        // order alike (the same model, the same count), and neither a tap's
        // +1 nor a like landing later moves the emote it hit. Beside Follow,
        // no emote shows: none is set.
        if !footer.actionsBesideFollow, footer.emoteStrip.countsPost != post {
            // One heart (#2779): the ♥ icon is the like, the strip has no ❤️.
            let offered = SnapShortcutRailView.payload(for: post).filter { $0.id != SnapFooterEmoteStrip.heartID }
            footer.emoteStrip.setEmotes(SnapFooterEmoteStrip.ordered(offered, by: count))
            footer.emoteStrip.setPost(post, counts: count)
        }
        footer.emoteStrip.onEmote = onEmote
        bindActions(of: footer.actionGroup, on: chrome, model: model, likeCount: likeCount,
                    shareCount: shareCount, onCommentsTap: onCommentsTap)
        footer.prepare(for: post)
    }

    /// The bottom bar's icons (#2779): each action as it was, moved over —
    /// the like pill's tap and stake menu (the pill hidden, the same stake
    /// path, guest gate and receipts), the comments sheet, the column's save
    /// and share. ♥ and 💬 count for real; ☆ and ↗ fake until the server
    /// sends them (↗ real when it does).
    private static func bindActions(
        of group: SnapFooterActionGroup, on chrome: SnapChromeView, model: FeedItemDisplayModel,
        likeCount: Int64?, shareCount: Int64?, onCommentsTap: @escaping () -> Void
    ) {
        let pill = chrome.boostButton
        let column = chrome.actionColumn
        group.onAction = { [weak pill, weak column] action in
            switch action {
            case .like: pill?.sendActions(for: .primaryActionTriggered)
            case .comments: onCommentsTap()
            case .save: column?.onSaveRequested?()
            case .share: column?.onShareRequested?()
            }
        }
        group.likeMenu = { [weak pill] in pill?.currentMenuActions() ?? [] }
        group.setCount(likeCount.map { Int(clamping: $0) }, for: .like)
        group.setCount(model.cardMetrics?.comments.map { Int(clamping: $0) }, for: .comments)
        group.setCount(saveCountShown(on: model.id), for: .save)
        group.setCount(shareCountShown(real: shareCount, on: model.id), for: .share)
    }

    /// ☆'s count: FAKE until backend#1005 sends the post's save count;
    /// stable per post.
    static func saveCountShown(on post: PostID) -> Int {
        FakeEmoteCounts.count(key: "save", on: post)
    }

    /// ↗'s count: the server's share count when it sends one, else FAKE
    /// until backend#1005 confirms what a share counts; stable per post.
    static func shareCountShown(real: Int64?, on post: PostID) -> Int {
        real.map { Int(clamping: $0) } ?? FakeEmoteCounts.count(key: "share", on: post)
    }

    /// Whether a drag beginning at `point` (in `view`) starts on a view that
    /// owns its horizontal drags (`HorizontalDragOwning`: the emote strip) —
    /// the full-surface back swipe leaves those alone.
    static func ownsDrag(at point: CGPoint, in view: UIView) -> Bool {
        guard let hit = view.hitTest(point, with: nil) else { return false }
        return sequence(first: hit, next: { $0.superview }).contains { $0 is HorizontalDragOwning }
    }

    /// The footer `chrome` carries, if any.
    static func installed(in chrome: UIView) -> SnapPageFooterView? {
        chrome.subviews.lazy.compactMap { $0 as? SnapPageFooterView }.first
    }

    /// From the strip's bottom to the page's bottom, over everything the page
    /// draws there (the dark band included), touch-transparent but for its two
    /// views.
    private static func install(in chrome: SnapChromeView) -> SnapPageFooterView {
        let footer = SnapPageFooterView(caption: chrome.captionLabel)
        footer.translatesAutoresizingMaskIntoConstraints = false
        chrome.addSubview(footer)
        NSLayoutConstraint.activate([
            footer.leadingAnchor.constraint(equalTo: chrome.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: chrome.trailingAnchor),
            footer.topAnchor.constraint(equalTo: chrome.mediaPageBar.bottomAnchor),
            footer.bottomAnchor.constraint(equalTo: chrome.bottomAnchor),
        ])
        return footer
    }
}

/// The footer's view (`SnapPageFooter`): the icons in front of the strip.
final class SnapPageFooterView: UIView {
    let emoteStrip = SnapFooterEmoteStrip()
    /// `[↗ ☆ 💬 ♥] │`, in front of the strip (#2779).
    let actionGroup = SnapFooterActionGroup()
    /// Beside Follow, the comment row in the strip's place (#3056): made the
    /// first time the icons leave, nil until then.
    private(set) var commentBar: SnapFooterCommentBar?
    /// The page's caption, whose leading edge the icons stand on.
    private weak var caption: UIView?
    /// Whether the icons stand on the author line (#3044).
    private(set) var actionsBesideFollow = false
    /// The post it shows.
    private(set) var postID: PostID?

    init(caption: UIView) {
        self.caption = caption
        super.init(frame: .zero)
        accessibilityIdentifier = "feed.snap.page-footer"
        addSubview(emoteStrip)
        addSubview(actionGroup)
        emoteStrip.onScroll = { [weak self] in self?.layoutActions() }
        // VoiceOver: ↗ ☆ 💬 ♥, as shown, folded or not, then the emotes.
        accessibilityElements = actionGroup.actionElements + [emoteStrip]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Moves the icons onto the author line, beside Follow (#3044), or back
    /// into this footer: the same group, its taps and counts bound here.
    /// While they are away, the comment row stands in the strip's place
    /// (#3056) and the strip is hidden.
    func setActionsBesideFollow(_ beside: Bool, column: SnapChromeActionColumn) {
        guard beside != actionsBesideFollow else { return }
        actionsBesideFollow = beside
        actionGroup.setFold(forOffset: 0)
        if beside {
            column.setActionsBesideFollow(actionGroup)
        } else {
            column.setActionsBesideFollow(nil)
            actionGroup.metrics = .bar
            actionGroup.translatesAutoresizingMaskIntoConstraints = true
            addSubview(actionGroup)
        }
        emoteStrip.notches = beside ? [] : SnapFooterActionGroup.notches
        emoteStrip.isHidden = beside
        let bar = beside ? installCommentBar() : commentBar
        bar?.isHidden = !beside
        // VoiceOver: the icons are read on the author line, beside Follow;
        // the comment row alone here, the field then the comments.
        if beside, let bar {
            accessibilityElements = [bar.field, bar.commentsItem]
        } else {
            accessibilityElements = actionGroup.actionElements + [emoteStrip]
        }
        setNeedsLayout()
    }

    /// The comment row, made once.
    private func installCommentBar() -> SnapFooterCommentBar {
        if let commentBar { return commentBar }
        let bar = SnapFooterCommentBar()
        addSubview(bar)
        commentBar = bar
        return bar
    }

    /// The views whose touches are the page's controls, not playback's
    /// (`SnapChromeView.interactionRoots`).
    var interactionRoots: [UIView] {
        [emoteStrip, actionGroup] + (commentBar.map { [$0.field, $0.commentsItem] } ?? [])
    }

    /// The like's and the save's states, drawn by the ♥ and the ☆ (#2779).
    func setStaked(_ staked: Bool) {
        actionGroup.setLiked(staked)
    }

    func setSaved(_ saved: Bool) {
        actionGroup.setSaved(saved)
    }

    /// The post's comment count once its comments loaded: the 💬's, and
    /// the comments item's.
    func setCommentCount(_ count: Int) {
        actionGroup.setCount(count, for: .comments)
        commentBar?.setCount(count)
    }

    /// Another post: the icons unfolded, the strip at its start (the
    /// flight's replica too).
    func prepare(for post: PostID) {
        guard post != postID else { return }
        postID = post
        emoteStrip.setContentOffset(.zero, animated: false)
    }

    /// The side list's last progress this footer was posed at
    /// (`SnapFooterReveal`).
    var revealProgress: CGFloat = 0
    /// The page strip's own constraints (the caption's leading edge, the
    /// column's outer one), set aside while it runs across the screen.
    private var contentStripConstraints: [NSLayoutConstraint] = []
    private var fullWidthStripConstraints: [NSLayoutConstraint] = []

    /// The strip's inset from both screen edges: Instagram's 16 pt (#3012),
    /// the content's too, so the side list's reveal leaves it where it is.
    var stripInset: CGFloat = SnapFooterReveal.narrowInset {
        didSet {
            guard stripInset != oldValue, fullWidthStripConstraints.count == 2 else { return }
            fullWidthStripConstraints[0].constant = stripInset
            fullWidthStripConstraints[1].constant = -stripInset
        }
    }

    /// The default layout's media pages run the page strip across the screen,
    /// `stripInset` from both screen edges; any other page gets its
    /// content-wide strip back.
    func setFullWidthStrip(_ full: Bool, in chrome: SnapChromeView) {
        let bar = chrome.mediaPageBar
        // Found once, before this footer adds its own.
        if fullWidthStripConstraints.isEmpty {
            let holders = [chrome] + (bar.superview.map { $0 === chrome ? [] : [$0] } ?? [])
            contentStripConstraints = holders.flatMap(\.constraints).filter { constraint in
                constraint.firstItem === bar && constraint.secondItem != nil
                    && (constraint.firstAttribute == .leading || constraint.firstAttribute == .trailing)
            }
            fullWidthStripConstraints = [
                bar.leadingAnchor.constraint(equalTo: chrome.leadingAnchor, constant: stripInset),
                bar.trailingAnchor.constraint(equalTo: chrome.trailingAnchor, constant: -stripInset),
            ]
        }
        guard fullWidthStripConstraints[0].isActive != full else { return }
        if full {
            NSLayoutConstraint.deactivate(contentStripConstraints)
            NSLayoutConstraint.activate(fullWidthStripConstraints)
        } else {
            NSLayoutConstraint.deactivate(fullWidthStripConstraints)
            NSLayoutConstraint.activate(contentStripConstraints)
        }
    }

    /// Whether the strip runs across the screen now. Tests.
    var hasFullWidthStrip: Bool { fullWidthStripConstraints.first?.isActive == true }

    /// The post's live like count, the ♥'s (`SnapChromeActionColumn`,
    /// wherever the pill's count would move).
    func setLikeCount(_ count: Int64?) {
        actionGroup.setCount(count.map { Int(clamping: $0) }, for: .like)
    }

    /// The row's centre line in this view: the bar's zone, between the page's
    /// bottom margin (less the column's breath, the toolbar's top) and the
    /// home indicator's inset, as the bar centred its items.
    var rowCenterY: CGFloat {
        guard let page = superview else { return bounds.midY }
        let margin = page.bounds.maxY - page.layoutMarginsGuide.layoutFrame.maxY - SnapActionColumn.bottomBreath
        let indicator = window?.safeAreaInsets.bottom ?? 0
        return bounds.height - (max(margin, indicator) + indicator) / 2
    }

    /// The caption's leading edge in this view: the first icon's.
    private var leading: CGFloat {
        caption.map { $0.convert($0.bounds, to: self).minX } ?? Spacing.lg
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Emotes and their counts centred on the line, the icons' centre.
        let stripHeight = SnapFooterEmoteStrip.height
        let stripFrame = CGRect(
            x: 0, y: (rowCenterY - stripHeight / 2).rounded(), width: bounds.width, height: stripHeight
        )
        // ⚠️ ONLY WHEN IT CHANGES (#2665, measured on the simulator): a
        // scroll view's frame setter runs `_adjustContentOffsetIfNecessary`,
        // which puts a rubber-banded offset back in range, at 0. The icons
        // following the strip change their frames every frame, which can lay
        // this view out every frame: the strip was sent back to 0
        // between two pan updates and the pull stopped at ~10 pt.
        if emoteStrip.frame != stripFrame { emoteStrip.frame = stripFrame }
        layoutActions()
        alignPageBar()
        #if DEBUG
        applyDebugStripOffset()
        #endif
    }

    #if DEBUG
    private var debugOffsetPost: PostID?

    /// `-snap-emote-strip-offset <pt>`: the strip slid once per post.
    private func applyDebugStripOffset() {
        guard debugOffsetPost != postID, emoteStrip.contentSize.width > emoteStrip.bounds.width,
              let offset = LaunchArgument.snapEmoteStripOffset.doubleValue(in: ProcessInfo.processInfo.arguments)
        else { return }
        debugOffsetPost = postID
        let maximum = emoteStrip.contentSize.width - emoteStrip.bounds.width
        emoteStrip.contentOffset = CGPoint(x: min(CGFloat(offset), maximum), y: 0)
    }
    #endif

    /// Whether the page strip stands midway now (`alignPageBar`).
    private var centresPageBar = false

    /// Beside Follow (#3056, the owner 2026-12-21: « centrer verticalement
    /// la barre de progression entre le input des commentaires du bas et le
    /// caption du haut »): the page strip midway between the caption's
    /// letters and the comment field's top; back on its own line otherwise.
    func alignPageBar() {
        guard let chrome = superview as? SnapChromeView else { return }
        let centres = actionsBesideFollow && !isHidden && commentBar != nil
        guard centres || centresPageBar else { return }
        centresPageBar = centres
        // The field's top above this view's bottom: the row's line, less half
        // a drop (`SnapFooterCommentBar` centres its drops on the row).
        let fieldTop = bounds.height - rowCenterY + SnapFooterCommentBar.Metrics.height / 2
        chrome.centrePageBar(fieldTopFromBottom: centres ? fieldTop : nil)
    }

    /// The icons as the strip's offset folds them (#2779), the separator
    /// fixed after the last one shown, the emotes hidden left of it — every
    /// frame the strip moves, so the two keep in lockstep.
    func layoutActions() {
        // Beside Follow (#3056): the comment row, from the caption's edge to
        // the author line's end, on the row's line.
        guard !actionsBesideFollow else {
            let height = SnapFooterCommentBar.frameHeight
            let frame = CGRect(
                x: leading, y: (rowCenterY - height / 2).rounded(),
                width: max(0, bounds.width - SnapActionColumn.trailingInset - leading), height: height
            )
            if let commentBar, commentBar.frame != frame { commentBar.frame = frame }
            return
        }
        if actionGroup.frame != bounds { actionGroup.frame = bounds }
        actionGroup.leading = leading
        actionGroup.centerY = rowCenterY
        actionGroup.setFold(forOffset: emoteStrip.contentOffset.x)
        // After the fold: the emotes' start follows the separator's shift.
        emoteStrip.leadingInset = actionGroup.emotesLeadingInset
        emoteStrip.setLeadingFade(edge: actionGroup.separatorX + SnapFooterActionGroup.separatorWidth)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // The home indicator's inset is the window's.
        setNeedsLayout()
    }

    /// Only the icons and the strip take touches; the rest falls through to
    /// the page.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}
