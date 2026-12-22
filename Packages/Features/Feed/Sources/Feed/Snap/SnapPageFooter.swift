import CoreModels
import DesignSystem
import PostSurfaces
import ThreadKit
import UIKit

/// The media page's footer, drawn BY THE PAGE (#2651, the owner): under the
/// page strip, on the dark band (`SnapBarGround`), where the bottom bar's
/// items stood — the comment row (#3056, `SnapFooterCommentBar`), two drops
/// of glass: the field "Add a comment…", whose tap opens the quick composer,
/// and the comments item with the count, whose tap opens the comments sheet.
/// It also binds the post's actions, ♥ ☆ ↗, which stand on the author line
/// (#3044, `SnapAuthorLineActions`). No emote reaction on the page: the
/// emotes move elsewhere later (the owner, 2026-12-20).
///
/// ```
///   (◉) name  ( Follow )         ♥     ☆     ↗
///   caption …                                  (♪)
///     ══════════ page strip, 16 pt from each edge ══════════
///   ( Add a comment…                ) ( 💬→ 2 )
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
///   Instagram's (#3012; it ran edge to edge, #2291), midway between the
///   caption's letters and the field's top (the owner, 2026-12-21,
///   `alignPageBar`); the footer fades as the side list opens
///   (`SnapFooterReveal`).
@MainActor
enum SnapPageFooter {
    /// The footer on `chrome` (a live cell's or the flight's replica), made
    /// the first time a media page shows there under the default layout;
    /// hidden otherwise.
    ///
    /// - Parameters:
    ///   - likeCount: the post's like count, the ♥'s.
    ///   - onCommentsTap: the field's tap: the quick composer over the post.
    ///   - onCommentsSheet: the comments item's tap: the comments sheet.
    ///   - shareCount: the post's share count when the server sends one.
    ///   - onLikeHold: the ♥'s long press (#3077), from the author line's
    ///     actions: the reaction rail.
    static func apply(
        to chrome: SnapChromeView, shows: Bool, model: FeedItemDisplayModel, likeCount: Int64?,
        onCommentsTap: @escaping () -> Void = {}, onCommentsSheet: @escaping () -> Void = {}, shareCount: Int64? = nil,
        onLikeHold: ((SnapAuthorLineActions) -> Void)? = nil
    ) {
        let existing = installed(in: chrome)
        guard shows || existing != nil else { return }
        let footer = existing ?? install(in: chrome)
        footer.isHidden = !shows
        // The page strip across the screen on these pages, 16 pt in (#3012).
        footer.setFullWidthStrip(shows, in: chrome)
        // ♥ ☆ ↗ on the author line (#3044): the column keeps the sound alone.
        footer.setShowsActions(shows, column: chrome.actionColumn)
        footer.alignPageBar()
        guard shows else { return }
        footer.commentBar.onCompose = onCommentsTap
        footer.commentBar.onOpenComments = onCommentsSheet
        footer.commentBar.setCount(model.cardMetrics?.comments.map { Int(clamping: $0) })
        bindActions(of: footer.actionGroup, on: chrome, model: model, likeCount: likeCount, shareCount: shareCount)
        let group = footer.actionGroup
        group.onLikeHold = onLikeHold.map { hold -> () -> Void in
            { [weak group] in
                if let group { hold(group) }
            }
        }
    }

    /// The post's actions (#2779, on the author line since #3044): each
    /// action as it was in the column — the like pill's tap (the pill
    /// hidden, the same stake path, guest gate and receipts; its long press
    /// no stake menu since #3076), the column's save and share. ♥ counts for
    /// real; ☆ and ↗ fake until the server sends them (↗ real when it does).
    private static func bindActions(
        of group: SnapAuthorLineActions, on chrome: SnapChromeView, model: FeedItemDisplayModel,
        likeCount: Int64?, shareCount: Int64?
    ) {
        let pill = chrome.boostButton
        let column = chrome.actionColumn
        group.onAction = { [weak pill, weak column] action in
            switch action {
            case .like: pill?.sendActions(for: .primaryActionTriggered)
            case .save: column?.onSaveRequested?()
            case .share: column?.onShareRequested?()
            }
        }
        group.setCount(likeCount.map { Int(clamping: $0) }, for: .like)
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

    /// The footer `chrome` carries, if any.
    static func installed(in chrome: UIView) -> SnapPageFooterView? {
        chrome.subviews.lazy.compactMap { $0 as? SnapPageFooterView }.first
    }

    /// From the strip's bottom to the page's bottom, over everything the page
    /// draws there (the dark band included), touch-transparent but for its
    /// comment row.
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

/// The footer's view (`SnapPageFooter`): the comment row, and the actions'
/// group it lends the author line.
final class SnapPageFooterView: UIView {
    /// ♥ ☆ ↗, bound here, standing on the author line (#3044).
    let actionGroup = SnapAuthorLineActions()
    /// The comment row (#3056).
    let commentBar = SnapFooterCommentBar()
    /// The page's caption, whose leading edge the row starts on.
    private weak var caption: UIView?
    /// Whether ♥ ☆ ↗ stand on the author line now.
    private(set) var showsActions = false

    init(caption: UIView) {
        self.caption = caption
        super.init(frame: .zero)
        accessibilityIdentifier = "feed.snap.page-footer"
        addSubview(commentBar)
        // VoiceOver: the field, then the comments (the icons are read on the
        // author line, after Follow).
        accessibilityElements = [commentBar.field, commentBar.commentsItem]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Lends the actions to the author line (#3044), or takes them back off
    /// it while the footer is away (a text page in the same cell).
    func setShowsActions(_ shows: Bool, column: SnapChromeActionColumn) {
        guard shows != showsActions else { return }
        showsActions = shows
        column.setLineActions(shows ? actionGroup : nil)
    }

    /// The views whose touches are the page's controls, not playback's
    /// (`SnapChromeView.interactionRoots`).
    var interactionRoots: [UIView] { [actionGroup, commentBar.field, commentBar.commentsItem] }

    /// The like's and the save's states, drawn by the ♥ and the ☆ (#2779).
    func setStaked(_ staked: Bool) {
        actionGroup.setLiked(staked)
    }

    func setSaved(_ saved: Bool) {
        actionGroup.setSaved(saved)
    }

    /// The post's comment count once its comments loaded: the comments
    /// item's.
    func setCommentCount(_ count: Int) {
        commentBar.setCount(count)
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

    /// The row's centre line in this view (`rowCenterFromBottom`), from the
    /// page's frozen safe-area bottom.
    var rowCenterY: CGFloat {
        guard let page = superview as? SnapChromeView else { return bounds.midY }
        return bounds.height - Self.rowCenterFromBottom(safeAreaBottom: page.marginsSafeAreaBottom)
    }

    /// The row's centre above the page's bottom: the bar's zone, between the
    /// toolbar's top (the frozen safe-area bottom) and the home indicator's
    /// inset under the zone the page holds (`SnapToolbarZone`), as the bar
    /// centred its items. From the frozen insets alone, never the window's:
    /// the midway strip (`SnapChromeGeometry.midwayPageBarCenterOffset`) and
    /// the picture area under it read the same line, a page off screen too.
    static func rowCenterFromBottom(safeAreaBottom: CGFloat) -> CGFloat {
        let toolbarTop = max(0, safeAreaBottom)
        let indicator = max(0, toolbarTop - SnapToolbarZone.height)
        return (toolbarTop + indicator) / 2
    }

    /// The caption's leading edge in this view: the row's.
    private var leading: CGFloat {
        caption.map { $0.convert($0.bounds, to: self).minX } ?? Spacing.lg
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The comment row, from the caption's edge to the author line's end,
        // on the row's line.
        let height = SnapFooterCommentBar.frameHeight
        let frame = CGRect(
            x: leading, y: (rowCenterY - height / 2).rounded(),
            width: max(0, bounds.width - SnapActionColumn.trailingInset - leading), height: height
        )
        if commentBar.frame != frame { commentBar.frame = frame }
        alignPageBar()
    }

    /// Whether the page strip stands midway now (`alignPageBar`).
    private var centresPageBar = false

    /// The page strip midway between the caption's letters and the comment
    /// field's top (the owner, 2026-12-21: « centrer verticalement la barre
    /// de progression entre le input des commentaires du bas et le caption
    /// du haut »); back on its own line while the footer is away.
    func alignPageBar() {
        guard let chrome = superview as? SnapChromeView else { return }
        let centres = !isHidden
        guard centres || centresPageBar else { return }
        centresPageBar = centres
        chrome.centrePageBar(centres)
    }

    /// Only the comment row takes touches; the rest falls through to the
    /// page.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}
