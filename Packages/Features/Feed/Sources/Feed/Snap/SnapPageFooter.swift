import CoreModels
import DesignSystem
import PostSurfaces
import ThreadKit
import UIKit

/// The media page's foot, drawn BY THE PAGE (#2651, the owner), over the
/// stack's toolbar (`SnapPageToolbar`): the page strip across the screen, on
/// the dark band (`SnapBarGround`), and the post's actions, ♥ ☆ ↗, bound here
/// and standing on the author line (#3044, `SnapAuthorLineActions`). No emote
/// reaction on the page (the owner, 2026-12-20).
///
/// ```
///   caption …
///   (◉) name                     ♥    ☆    ↗   [♪]
///     ══════════ page strip, 16 pt from each edge ══════════
///   ( Add a comment…                ) ( 💬→ 2 )      ← the toolbar's
/// ```
///
/// - **The comment row left the page for the toolbar** (#3090, the owner
///   2026-12-22), so it stays put while the pages scroll under it and is the
///   text page's too. A flight's replica carries the strip and the band, and
///   UIKit brings the bar in alongside.
/// - **The page strip stands 16 pt from each screen edge** on these pages,
///   Instagram's (#3012; it ran edge to edge, #2291), midway between the
///   author's row and the toolbar's glass (the owner, 2026-12-21,
///   `alignPageBar`); the band fades as the side list opens
///   (`SnapFooterReveal`).
@MainActor
enum SnapPageFooter {
    /// The footer on `chrome` (a live cell's or the flight's replica), made
    /// the first time a media page shows there under the default layout;
    /// hidden otherwise.
    ///
    /// - Parameters:
    ///   - likeCount: the post's like count, the ♥'s.
    ///   - shareCount: the post's share count when the server sends one.
    ///   - onLikeHold: the ♥'s long press (#3077), from the author line's
    ///     actions: the reaction rail.
    static func apply(
        to chrome: SnapChromeView, shows: Bool, model: FeedItemDisplayModel, likeCount: Int64?,
        shareCount: Int64? = nil, onLikeHold: ((SnapAuthorLineActions) -> Void)? = nil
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
        group.subject = model.id
        group.onAction = { [weak pill, weak column] action in
            switch action {
            case .like: pill?.sendActions(for: .primaryActionTriggered)
            case .save: column?.onSaveRequested?()
            case .share: column?.onShareRequested?()
            }
        }
        group.setCount(likeCount.map { Int(clamping: $0) }, for: .like)
        // Nobody has liked it yet: a post just out (#3108), whose numbers start
        // at 0, never a stand-in's thousands.
        let isNew = likeCount == 0
        group.setCount(isNew ? 0 : saveCountShown(on: model.id), for: .save)
        group.setCount(isNew ? Int(clamping: shareCount ?? 0) : shareCountShown(real: shareCount, on: model.id), for: .share)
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

    /// From the strip's bottom to the page's bottom; it takes no touches, the
    /// toolbar over it does.
    private static func install(in chrome: SnapChromeView) -> SnapPageFooterView {
        let footer = SnapPageFooterView()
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

/// The foot's view (`SnapPageFooter`): the strip's placement, and the
/// actions' group it lends the author line. It draws nothing itself.
final class SnapPageFooterView: UIView {
    /// ♥ ☆ ↗, bound here, standing on the author line (#3044).
    let actionGroup = SnapAuthorLineActions()
    /// Whether ♥ ☆ ↗ stand on the author line now.
    private(set) var showsActions = false

    init() {
        super.init(frame: .zero)
        accessibilityIdentifier = "feed.snap.page-footer"
        isUserInteractionEnabled = false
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
    var interactionRoots: [UIView] { [actionGroup] }

    /// The like's and the save's states, drawn by the ♥ and the ☆ (#2779).
    func setStaked(_ staked: Bool) {
        actionGroup.setLiked(staked)
    }

    func setSaved(_ saved: Bool) {
        actionGroup.setSaved(saved)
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

    override func layoutSubviews() {
        super.layoutSubviews()
        alignPageBar()
    }

    /// Whether the page strip stands midway now (`alignPageBar`).
    private var centresPageBar = false

    /// The page strip midway between the post's block and the toolbar's
    /// field (the owner, 2026-12-21: « centrer verticalement la barre
    /// de progression entre le input des commentaires du bas et le caption
    /// du haut »); back on its own line while the footer is away.
    func alignPageBar() {
        guard let chrome = superview as? SnapChromeView else { return }
        let centres = !isHidden
        guard centres || centresPageBar else { return }
        centresPageBar = centres
        chrome.centrePageBar(centres)
    }
}
