import CoreModels
import DesignSystem
import MediaCore
import MediaUI
import PostGrid
import PostSurfaces
import ThreadKit
import UIKit

/// What a text page shows where its resting comments panel will be, until
/// the panel is built (#2855, `SnapRestingPanelStaging`): a page swiped onto
/// before its panel was staged, and the first page of a feed being opened —
/// by a push or a flight, whose turn builds no panel.
///
/// ⚠️ **THE TEXT PAGE'S OWN LAYOUT (#2704, #2844)**: the post as its card,
/// capped at half the page's room as the page caps it, the hairline under
/// it, then the comments — so the panel that replaces it on the next quiet
/// turn lands on the same pixels.
///
/// ⚠️ **THE REASON IS A MEASUREMENT** (charter PR 5b, the rule since #2855).
/// A text page's caption lives INSIDE its comments panel, so the page used
/// to mount a whole `PostDetailViewController` — a collection view, a
/// composer bar, a stream — in `willDisplay`, inside the run-loop turn that
/// sets the flight up or makes the push: up to 2 s on the simulator, the
/// map frozen before the page appeared (the owner's device, 2026-12-11).
///
/// ⚠️ THE HELD COMMENTS ARE REAL ROWS (#2002): the first page the warm
/// already holds is drawn as the panel draws it (the same `CommentRowView`,
/// the same model), as many as the viewport shows, and bones stand only for
/// what is not held yet. Their likes are the load's. Their threads too, as
/// the panel folds them (`CommentThreadPresentation`): the replies it shows
/// and its "View N more replies" seam — the panel that replaces it adds
/// nothing above a row it drew, so nothing moves or rises (the owner's
/// device check, 2026-12-12).
///
/// ⚠️ IT WEARS THE PAGE'S SOFT EDGE (the owner's iPhone, 2026-12-26: "the blur
/// at the bottom appears only at the end of the transition"). The edge is a
/// scroll view's, and the stand-in had none: its comments ran sharp under the
/// toolbar for the whole push, 0.85 s, then blurred in one frame. So the stack
/// stands in an inert scroll view, under the pocket the panel puts at its own
/// foot (`PostDetailEngagedLayout.pagePocket`).
///
/// No collection view, no view controller, no data source: a stack of views
/// built once. It is removed once the real panel has been mounted over it.
final class RestingCommentsPlaceholderView: UIView {
    /// Holds the stack still, for the soft edge at its foot only.
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let edge = SoftBottomEdge()
    private let pocket = SoftBottomEdge.clearPocket()
    /// The toolbar's zone at the page's foot, which the edge covers.
    private let edgeZone: CGFloat
    /// The post's card (#2704).
    private var card: (cell: TextPageCardCell, height: NSLayoutConstraint, width: CGFloat)?
    /// The text page's room under the stream: the card's cap is half of it.
    private let streamBottom: CGFloat
    private var rows: [CommentSkeletonRowView] = []
    /// The held comments, threads folded as the panel folds them, drawn once
    /// the viewport is known.
    private let held: [CommentStreamItem]
    /// The held top-level comments: what the bones' count leaves out.
    private let heldTopLevel: Int
    private let imagePipeline: ImagePipeline
    private var heldRows: [UIView] = []
    /// The comments drawn as rows, replies included, in order.
    private var drawnIDs: [String] = []
    private var didPlaceHeld = false
    private var topInset: NSLayoutConstraint!
    /// The post's comment count when the feed knows it: no bones for none.
    private let knownComments: Int64?

    /// The text page's card (#2704): what the panel's seed carries past the
    /// words, and its stream's bottom inset in its feed
    /// (`PostDetailEngagedLayout.textPageStreamBottom`).
    struct TextCard {
        var voice: PostVoice?
        var embed: PostEmbed?
        /// The page's binding of its card (`TextPageCaptionCard.bind`).
        var bind: ((PostGridListRowCell) -> Void)?
        var streamBottom: CGFloat = 0
        /// The toolbar's zone at the page's foot
        /// (`PostDetailEngagedLayout.textPageFloor`).
        var edgeZone: CGFloat = 0
        /// The post as the source holds it, projected as the panel's card
        /// projects it (`GalleryPost(entry:)`): its handle and its
        /// date. Nil: the seed, as the panel draws it before its post lands.
        var post: GalleryPost?
        /// The count the panel's card shows: the comments its Recent holds,
        /// else the feed's.
        var commentCount: Int64?
    }

    init(
        model: FeedItemDisplayModel, imagePipeline: ImagePipeline, safeAreaTop: CGFloat,
        heldComments: [CommentEntry] = [], textCard: TextCard = TextCard()
    ) {
        knownComments = model.cardMetrics?.comments
        let now = Date()
        let models = heldComments.map { CommentDisplayModel(entry: $0, now: now) }
        held = CommentThreadPresentation.items(from: models, expanded: [])
        heldTopLevel = models.filter { !$0.isReply }.count
        self.imagePipeline = imagePipeline
        streamBottom = textCard.streamBottom
        edgeZone = textCard.edgeZone
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true

        stack.axis = .vertical
        stack.alignment = .fill
        scroll.isScrollEnabled = false
        scroll.scrollsToTop = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        addSubview(scroll)
        scroll.addSubview(stack)
        addSubview(pocket)
        stack.translatesAutoresizingMaskIntoConstraints = false
        // The stream's geometry: its content inset at the top, the section's
        // horizontal insets, and each row's own bottom gap.
        topInset = stack.topAnchor.constraint(
            equalTo: scroll.contentLayoutGuide.topAnchor,
            constant: SnapCommentsLayout.commentsTopInset(topInset: safeAreaTop)
        )
        NSLayoutConstraint.activate([
            topInset,
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: Spacing.lg),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -Spacing.lg),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * Spacing.lg),
        ])

        installCard(model: model, textCard: textCard)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // On a window, not before (`SoftBottomEdge`).
        guard window != nil, edgeZone > 0, !edge.isWorn else { return }
        scroll.topEdgeEffect.isHidden = true
        edge.wear(pocket: pocket, over: [scroll], visible: scroll)
    }

    /// The card as the panel's seed draws it (`CommentStream.captionCardPost`):
    /// the same words, face and counts.
    private func installCard(model: FeedItemDisplayModel, textCard: TextCard) {
        var post = textCard.post ?? GalleryPost(
            id: model.id, kind: .text, isRepost: false, thumbnailURL: nil, caption: model.caption ?? "",
            publishedAtMS: model.publishedAt.map { Int64($0.timeIntervalSince1970 * 1000) } ?? 0,
            authorID: model.authorID, authorName: model.authorName, authorHandle: model.authorHandle,
            authorAvatarURL: model.avatarURL
        )
        if textCard.post == nil {
            post.voice = textCard.voice
            post.embed = textCard.embed
        }
        post.reactionCount = model.cardMetrics?.reactions ?? model.likeCount
        post.commentCount = textCard.commentCount ?? 0
        #if DEBUG
        debugCardPost = post
        #endif
        let cell = TextPageCardCell(frame: CGRect(x: 0, y: 0, width: 360, height: 200))
        cell.isUserInteractionEnabled = false
        cell.configure(with: post, imagePipeline: imagePipeline, fold: TextPageCardCell.Fold(limit: 0, unfolded: false) {})
        textCard.bind?(cell.card)
        // A seed with no date says its age as given — after the binding, which
        // draws the band again.
        if post.publishedAtMS == 0 { cell.card.overrideAgeText(model.timestampText) }
        // In a plain row: a stack view would take the cell's autoresizing,
        // which UIKit refuses a collection view cell.
        let row = UIView()
        cell.frame = row.bounds
        cell.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        row.addSubview(cell)
        let height = row.heightAnchor.constraint(equalToConstant: 0)
        height.isActive = true
        stack.addArrangedSubview(row)
        card = (cell, height, 0)
    }

    /// The card's cap and height at the stack's width: half the room
    /// between the stream's insets, as `CommentStream.captionFold` decides.
    private func fitCard() {
        guard let card else { return }
        let width = bounds.width - 2 * Spacing.lg
        guard width > 0, abs(width - card.width) > 0.5 else { return }
        let room = bounds.height - topInset.constant - streamBottom
        let fold = TextPageCardCell.Fold(limit: max(0, room / 2), unfolded: false) {}
        card.cell.updateFold(fold)
        card.height.constant = card.cell.height(atWidth: width)
        self.card?.width = width
    }

    /// The comments drawn as rows: the panel's mount shows them with no
    /// arrival (`CommentStream.revealRowsPastStandIn`).
    var drawnCommentIDs: Set<String> { Set(drawnIDs) }
    /// How many of the comments held the panel will show: its own cut at the
    /// page's end (`PopularCommentsCut.threads(reaching:)`), the rows drawn
    /// going on past it, and its own count, the replies under a fold included
    /// (`CommentStream.commentsCounted(by:)`).
    var shownCommentCount: Int {
        let threads = PopularCommentsCut.threads(of: Array(zip(held, heldHeights))) { row in
            if case .comment(let model) = row.0 { return !model.isReply }
            return false
        }
        let shown = PopularCommentsCut.threads(
            reaching: bounds.height - topInset.constant - Spacing.lg, lead: card?.height.constant ?? 0,
            threadHeights: threads.map { $0.reduce(0) { $0 + $1.1.constant } }
        )
        return threads.prefix(shown).joined().reduce(0) { count, row in
            switch row.0 {
            case .comment: count + 1
            case .viewMoreReplies(_, let hidden): count + hidden
            case .collapseReplies: count
            }
        }
    }

    /// The bones standing for comments not held yet, as laid out.
    var boneRowCount: Int { rows.count }

    #if DEBUG
    /// The page's soft edge, and the view it stands on. Tests.
    var debugEdge: SoftBottomEdge { edge }
    /// The post the card draws. Tests.
    private(set) var debugCardPost: GalleryPost?
    /// The height of the card standing in for the post.
    var debugCardHeight: CGFloat? { card?.height.constant }
    /// The comment bones standing in — what a test reads.
    var debugBoneCount: Int { rows.count }
    /// The held comments drawn as rows, by id.
    var debugHeldRowIDs: [String] { drawnIDs }
    #endif

    /// Updates the stream's top inset once the cell knows its safe area.
    func setSafeAreaTop(_ safeAreaTop: CGFloat) {
        topInset.constant = SnapCommentsLayout.commentsTopInset(topInset: safeAreaTop)
        card?.width = 0
        setNeedsLayout()
    }

    override func layoutSubviews() {
        scroll.frame = bounds
        pocket.frame = CGRect(x: 0, y: bounds.maxY - edgeZone, width: bounds.width, height: edgeZone)
        // The card's height, before the stack lays out at it.
        fitCard()
        // The held rows and their heights, before the stack lays them out.
        if bounds.height > 0 {
            placeHeldRowsIfNeeded()
            fitHeldRows(width: bounds.width - 2 * Spacing.lg)
        }
        super.layoutSubviews()
        // Enough bones to reach the bottom edge, the way the panel counts
        // its placeholders against the viewport.
        guard bounds.height > 0 else { return }
        let needed = Self.boneCount(
            viewportHeight: bounds.height, knownComments: knownComments, held: heldTopLevel
        )
        guard needed != rows.count else { return }
        rows.forEach { $0.superview?.removeFromSuperview() }
        rows = (0..<needed).map { CommentSkeletonRowView(index: $0) }
        rows.forEach { stack.addArrangedSubview(Self.gapped($0)) }
    }

    /// The held comments, once: as many as the viewport's bone count, each
    /// at least a bone tall, so none is built that cannot show.
    private func placeHeldRowsIfNeeded() {
        guard !didPlaceHeld else { return }
        didPlaceHeld = true
        let fits = SnapCommentsLayout.skeletonPlaceholderCount(viewportHeight: bounds.height)
        heldRows = held.prefix(fits).map { item -> UIView in
            switch item {
            case .comment(let model):
                drawnIDs.append(model.id)
                let row = CommentRowView(installsContextMenu: false)
                row.variant = .comment
                // A voice comment (#2309) at rest: the stand-in plays nothing,
                // the panel that replaces it does.
                row.bindsVoicePlayback = false
                row.configure(with: model, imagePipeline: imagePipeline)
                return row
            case .viewMoreReplies(let parentID, let hidden):
                return CommentThreadToggleRow(kind: .expand(hidden: hidden), parentID: parentID)
            case .collapseReplies(let parentID):
                return CommentThreadToggleRow(kind: .collapse, parentID: parentID)
            }
        }
        for row in heldRows {
            let host = Self.gapped(row)
            heldHeights.append(host.heightAnchor.constraint(equalToConstant: 0))
            stack.addArrangedSubview(host)
        }
    }

    /// Each held row's height as the panel's stream lays it out
    /// (`CommentStream.rowHeight`): its fitting height rounded up to a whole
    /// point, then its gap.
    ///
    /// ⚠️ THE PANEL ROUNDS UP, SO THE STAND-IN DOES (#2855, the owner's device
    /// check: "the comments shift, mostly on the first post"). At their own
    /// heights the stand-in's rows were 0.67 pt short each (57.33 against
    /// 58.00 pt, measured at the swap), and the panel that replaced them
    /// moved every row by as much again — 5.33 pt by the ninth.
    private var heldHeights: [NSLayoutConstraint] = []
    private var fittedWidth: CGFloat = 0

    private func fitHeldRows(width: CGFloat) {
        guard width > 0, abs(width - fittedWidth) > 0.5 else { return }
        fittedWidth = width
        for (row, height) in zip(heldRows, heldHeights) {
            row.bounds.size.width = width
            let fitting = row.systemLayoutSizeFitting(
                CGSize(width: width, height: 0),
                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
            ).height
            height.constant = ceil(fitting) + Spacing.lg
            height.isActive = true
        }
    }

    #if DEBUG
    /// The held rows' heights with their gaps, as laid out. Tests.
    var debugHeldRowHeights: [CGFloat] { heldRows.compactMap { $0.superview?.frame.height } }
    #endif

    /// Bones for the comments not held yet: the panel's count (the viewport,
    /// never more than the post's known comments) less those held. With
    /// comments held and no known count, none: the held page is the stream
    /// the panel will show.
    static func boneCount(viewportHeight: CGFloat, knownComments: Int64?, held: Int) -> Int {
        guard held > 0 else {
            return SnapCommentsLayout.skeletonPlaceholderCount(viewportHeight: viewportHeight, knownComments: knownComments)
        }
        guard let knownComments else { return 0 }
        let panel = SnapCommentsLayout.skeletonPlaceholderCount(viewportHeight: viewportHeight, knownComments: knownComments)
        return max(0, panel - held)
    }

    /// A row with the cell's bottom gap under it.
    private static func gapped(_ row: UIView) -> UIView {
        let host = UIView()
        row.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: host.topAnchor),
            row.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            row.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -Spacing.lg),
        ])
        return host
    }
}
