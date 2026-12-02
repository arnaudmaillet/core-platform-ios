import CoreModels
import DesignSystem
import EmoteKit
import PostSurfaces
import ThreadKit
import LaunchArguments
import UIKit

/// The media page's footer, drawn BY THE PAGE (#2651, the owner): under the
/// page strip, on the dark band (`SnapBarGround`), where the bottom bar's
/// items stood — `[input][emotes]`: an "Add a comment…" field
/// (`SnapFooterCommentInput`) in front of a horizontal strip of reaction
/// emotes (`SnapFooterEmoteStrip`), the like among them as ❤️.
///
/// ```
///   caption …
///   ════════════ page strip, edge to edge ════════════
///   ( 💬 Add a comment…   )  ❤️  😆  🔥  👏  …      at rest
///    12K  340   …                                   counts under the emotes
///   (💬)  🔥  👏  😊  ⚡  …                          slid: the field a circle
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
/// - **The page strip runs edge to edge** on these pages; it narrows back to
///   the content's insets, and the footer fades, as the side list opens
///   (`SnapFooterReveal`).
@MainActor
enum SnapPageFooter {
    /// The footer on `chrome` (a live cell's or the flight's replica), made
    /// the first time a media page shows there under the default layout;
    /// hidden otherwise.
    ///
    /// - Parameters:
    ///   - likeCount: the post's like count, the ❤️'s.
    ///   - onEmote: a reaction emote's tap (the ❤️ is the like instead).
    ///   - onCommentTap: the field's tap, in any state: the composer.
    static func apply(
        to chrome: SnapChromeView, shows: Bool, model: FeedItemDisplayModel, likeCount: Int64?,
        onEmote: @escaping (Emote) -> Void, onCommentTap: @escaping () -> Void
    ) {
        let existing = installed(in: chrome)
        guard shows || existing != nil else { return }
        let footer = existing ?? install(in: chrome)
        footer.isHidden = !shows
        // The page strip edge to edge on these pages (#2651, the owner).
        footer.setFullWidthStrip(shows, in: chrome)
        // The ❤️ is the like: no pill in the column.
        chrome.actionColumn.likeInStrip = shows
        guard shows else { return }
        let post = model.id
        // The heart is the like: the post's real count, the others fake.
        let count: (Emote) -> Int = { emote in
            emote.id == SnapFooterEmoteStrip.heartID
                ? Int(max(0, likeCount ?? 0)) : FakeEmoteCounts.count(for: emote, on: post)
        }
        // Most counted first, ONCE per post: the replica and the landed page
        // order alike (the same model, the same count), and neither a tap's
        // +1 nor a like landing later moves the emote it hit.
        if footer.emoteStrip.countsPost != post {
            footer.emoteStrip.setEmotes(
                SnapFooterEmoteStrip.ordered(SnapShortcutRailView.payload(for: post), by: count)
            )
            footer.emoteStrip.setPost(post, counts: count)
        }
        footer.emoteStrip.onEmote = onEmote
        // The like pill's own tap and long-press menu, the pill hidden
        // (`SnapChromeActionColumn.likeInStrip`): the same stake path, the
        // same guest gate, the same receipts.
        let pill = chrome.boostButton
        footer.emoteStrip.onLike = { [weak pill] in pill?.sendActions(for: .primaryActionTriggered) }
        footer.emoteStrip.likeMenu = { [weak pill] in pill?.currentMenuActions() ?? [] }
        footer.commentInput.onTap = onCommentTap
        footer.prepare(for: post)
    }

    /// Whether a drag beginning at `point` (in `view`) starts on a view that
    /// owns its horizontal drags (`HorizontalDragOwning`: the emote strip,
    /// the field) — the full-surface back swipe leaves those alone.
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

/// The footer's view (`SnapPageFooter`): the field in front of the strip.
final class SnapPageFooterView: UIView {
    let emoteStrip = SnapFooterEmoteStrip()
    let commentInput = SnapFooterCommentInput()
    /// The page's caption, whose leading edge the field stands on.
    private weak var caption: UIView?
    /// The post it shows.
    private(set) var postID: PostID?

    init(caption: UIView) {
        self.caption = caption
        super.init(frame: .zero)
        accessibilityIdentifier = "feed.snap.page-footer"
        addSubview(emoteStrip)
        addSubview(commentInput)
        emoteStrip.onScroll = { [weak self] in self?.layoutCommentInput() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Another post: the field back at rest (the flight's replica too).
    func prepare(for post: PostID) {
        guard post != postID else { return }
        postID = post
        emoteStrip.setContentOffset(.zero, animated: false)
    }

    /// The side list's last progress this footer was posed at
    /// (`SnapFooterReveal`).
    var revealProgress: CGFloat = 0
    /// The page strip's own constraints (the caption's leading edge, the
    /// column's outer one), set aside while it runs edge to edge.
    private var contentStripConstraints: [NSLayoutConstraint] = []
    private var fullWidthStripConstraints: [NSLayoutConstraint] = []

    /// The strip's inset from both screen edges: 0 at rest, the content's
    /// 16 pt as the side list opens (`SnapFooterReveal`).
    var stripInset: CGFloat = 0 {
        didSet {
            guard stripInset != oldValue, fullWidthStripConstraints.count == 2 else { return }
            fullWidthStripConstraints[0].constant = stripInset
            fullWidthStripConstraints[1].constant = -stripInset
        }
    }

    /// The default layout's media pages run the page strip edge to edge,
    /// flush with both screen edges; any other page gets its content-wide
    /// strip back.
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

    /// Whether the strip runs edge to edge now. Tests.
    var hasFullWidthStrip: Bool { fullWidthStripConstraints.first?.isActive == true }

    /// The post's live like count, the ❤️'s (`SnapChromeActionColumn`,
    /// wherever the pill's count would move).
    func setLikeCount(_ count: Int64?) {
        emoteStrip.setHeartCount(count)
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

    /// The caption's leading edge in this view: the field's.
    private var leading: CGFloat {
        caption.map { $0.convert($0.bounds, to: self).minX } ?? Spacing.lg
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Emotes and their counts centred on the line, the field's centre.
        let stripHeight = SnapFooterEmoteStrip.height
        let stripFrame = CGRect(
            x: 0, y: (rowCenterY - stripHeight / 2).rounded(), width: bounds.width, height: stripHeight
        )
        // ⚠️ ONLY WHEN IT CHANGES (#2665, measured on the simulator): a
        // scroll view's frame setter runs `_adjustContentOffsetIfNecessary`,
        // which puts a rubber-banded offset back in range, at 0. The field
        // following the overscroll changes its own frame every frame, which
        // lays this view out every frame: the strip was sent back to 0
        // between two pan updates and the pull stopped at ~10 pt.
        if emoteStrip.frame != stripFrame { emoteStrip.frame = stripFrame }
        // The strip's content starts right of the field at rest.
        let expanded = (bounds.width * SnapFooterCommentInput.expandedShare).rounded()
        commentInput.expandedWidth = expanded
        emoteStrip.leadingInset = leading + expanded + SnapFooterEmoteStrip.iconGap
        emoteStrip.collapseDistance = expanded - SnapFooterCommentInput.height
        layoutCommentInput()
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

    /// The field as the strip's offset leaves it, sticky at the caption's
    /// leading edge, and the strip's fade just right of it — every frame the
    /// strip moves, so the two keep in lockstep.
    func layoutCommentInput() {
        let side = SnapFooterCommentInput.height
        let width = SnapFooterCommentInput.width(
            expanded: commentInput.expandedWidth, offset: emoteStrip.contentOffset.x
        )
        let origin = leading
        commentInput.frame = CGRect(x: origin, y: (rowCenterY - side / 2).rounded(), width: width, height: side)
        commentInput.layoutIfNeeded()
        emoteStrip.setLeadingFade(edge: origin + width)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // The home indicator's inset is the window's.
        setNeedsLayout()
    }

    /// Only its two views take touches; the rest falls through to the page.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}
