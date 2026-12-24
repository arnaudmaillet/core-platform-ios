import DesignSystem
import ThreadKit
import UIKit

/// What the comment surfaces ask of the chrome (#2521): whether the page
/// carries media — a text page's chrome takes no comment content.
@MainActor
protocol SnapChromeCommentSurfacesHost: AnyObject {
    var hasMedia: Bool { get }
}

/// The page's comment surfaces over the media, out of `SnapChromeView`
/// (#2521): the danmaku band, the subtitle zone and the empty state —
/// their content, which reaches them only through `updateCommentStreams`,
/// and their visibility seam. The chrome lays them out and fades them.
@MainActor
final class SnapChromeCommentSurfaces {
    private unowned let host: any SnapChromeCommentSurfacesHost

    /// The danmaku band, floating over the media directly above the caption.
    /// Content reaches it only through `updateCommentStreams` — never through
    /// `configure` — so the flight replica renders an empty, invisible band
    /// by construction and the card stays pixel-identical to the landed page.
    let commentTicker = SnapCommentTickerView()

    /// The subtitle zone, directly above the band: a persistent row of
    /// semantic comments, one at a time (`MediaCommentView`, #3151).
    /// Same content contract as the band (arrives only via
    /// `updateCommentStreams`, so the flight replica's zone is empty by
    /// construction) and the same visibility-scoped activation, so the
    /// zone rides a page being dragged in.
    let subtitleView = SnapSubtitleView()

    /// The comments empty state: a static "No comments yet" row occupying
    /// the band's slot when the post is KNOWN to have zero comments — the
    /// one case where every comment surface above legitimately gates itself
    /// away and the zone would otherwise read as unexplained blank space.
    /// Same content contract as the band and the zone (visible only via
    /// `updateCommentStreams`, on a loaded stream), so the flight replica
    /// never shows it.
    let commentEmptyState = SnapCommentEmptyStateView()

    /// The danmaku rests dimmed and wakes at full under a finger (#2759).
    private(set) lazy var bandRest = SnapBandRest(band: commentTicker)

    init(host: any SnapChromeCommentSurfacesHost) {
        self.host = host
        _ = bandRest
    }

    // MARK: - Seats

    /// Classic: the zone on the caption, the band on the zone.
    private var captionSeats: [NSLayoutConstraint] = []
    /// One per page (#2759): either surface directly above the post's block,
    /// its caption or, with none, its author's row (#3157).
    private var blockSeats: [NSLayoutConstraint] = []
    private weak var seatedCaption: UIView?
    /// Where a comment's face ends against the caption's top (#3157,
    /// `SnapMediaBlock`): what is seen of the block is one gap under it.
    var faceOverCaption: CGFloat = -Spacing.md {
        didSet { if faceOverCaption != oldValue { placeBlockSeats() } }
    }
    /// The scrim's top no lower than the surface on show's, less its lead.
    private var scrimOverBand: NSLayoutConstraint?
    private var scrimOverStream: NSLayoutConstraint?
    private weak var scrim: UIView?

    /// The band's two ends (#3089): one md short of the emote rail's seat,
    /// dissolving there, or the screen's edge, as its other end.
    private var bandEndAtRail: NSLayoutConstraint?
    private var bandEndAtEdge: NSLayoutConstraint?

    func installBandEnds(railSeat: UIView, in chrome: UIView) {
        bandEndAtRail = commentTicker.trailingAnchor.constraint(equalTo: railSeat.leadingAnchor, constant: -Spacing.md)
        bandEndAtEdge = commentTicker.trailingAnchor.constraint(equalTo: chrome.trailingAnchor)
        setBandMeetsRail(true)
    }

    /// The band follows the emote rail's presence (#3089): short of it while
    /// it stands in the column (the classic layout), edge to edge without
    /// it. Its speeds are in pt/s, so a wider band only carries a reaction
    /// longer.
    func setBandMeetsRail(_ meets: Bool) {
        // Off before on: the two never stand together.
        (meets ? bandEndAtEdge : bandEndAtRail)?.isActive = false
        (meets ? bandEndAtRail : bandEndAtEdge)?.isActive = true
        commentTicker.fadesTrailingEdge = meets
    }

    /// The surfaces' seats over `caption` and the scrim's top: the caption
    /// block's, less the lead — lifted, on a one-surface page, to cover the
    /// surface on show (#2759: it starts its usual distance above it).
    func installSeats(caption: UIView, scrim: UIView) {
        self.scrim = scrim
        captionSeats = [
            subtitleView.bottomAnchor.constraint(equalTo: caption.topAnchor, constant: -Spacing.md),
            commentTicker.bottomAnchor.constraint(equalTo: subtitleView.topAnchor, constant: -Spacing.md),
        ]
        NSLayoutConstraint.activate(captionSeats)
        let onCaption = scrim.topAnchor.constraint(equalTo: caption.topAnchor, constant: -SnapPageScrim.scrimLead)
        // ⚠️ UNDER THE SURFACES' COMPRESSION RESISTANCE (750, #2759, the
        // owner's device): at an equal 750 the solver could keep the scrim
        // on the caption and squash the stream to 0 pt instead, its row
        // drawn 22 pt low until a later pass gave it its height back — a jump
        // on the page's first frames.
        onCaption.priority = .defaultHigh - 1
        onCaption.isActive = true
        scrimOverBand = scrim.topAnchor.constraint(
            lessThanOrEqualTo: commentTicker.topAnchor, constant: -SnapPageScrim.scrimLead
        )
        scrimOverStream = scrim.topAnchor.constraint(
            lessThanOrEqualTo: subtitleView.topAnchor, constant: -SnapPageScrim.scrimLead
        )
    }

    /// Seats the surfaces above the block of `caption` (one per page), or
    /// back on the caption, one over the other (nil).
    private func seat(aboveBlockOf caption: UIView?) {
        guard caption !== seatedCaption else { return }
        NSLayoutConstraint.deactivate(blockSeats)
        blockSeats = []
        seatedCaption = caption
        guard let caption else { return NSLayoutConstraint.activate(captionSeats) }
        NSLayoutConstraint.deactivate(captionSeats)
        blockSeats = [
            subtitleView.bottomAnchor.constraint(equalTo: caption.topAnchor),
            commentTicker.bottomAnchor.constraint(equalTo: caption.topAnchor),
        ]
        placeBlockSeats()
        NSLayoutConstraint.activate(blockSeats)
    }

    /// Each surface's own room under its lowest face comes off its gap. Read
    /// again when the text size changes it (`SnapMediaBlock.place`).
    func placeBlockSeats() {
        for (seat, room) in zip(blockSeats, [subtitleView.roomUnderFace, bandRoomUnderFace])
        where seat.constant != faceOverCaption + room {
            seat.constant = faceOverCaption + room
        }
    }

    /// What the band keeps under its lowest lane's faces, each at its lane's
    /// centre.
    private var bandRoomUnderFace: CGFloat {
        let lanes = CGFloat(CommentBandMetrics.laneCount)
        let lane = (commentTicker.intrinsicContentSize.height - (lanes - 1) * CommentBandMetrics.laneSpacing) / lanes
        return (lane - CommentBandMetrics.bubbleAvatarDiameter) / 2
    }

    /// The scrim follows the surface on show.
    private func coverWithScrim(_ shown: Shown?) {
        guard scrimOverBand?.isActive != (shown == .band) || scrimOverStream?.isActive != (shown == .stream) else {
            return
        }
        scrimOverBand?.isActive = shown == .band
        scrimOverStream?.isActive = shown == .stream
        // Its clip lays out with the chrome's pass (`SnapChromeView.layoutSubviews`).
        (host as? UIView)?.setNeedsLayout()
    }

    /// #2651's layout, with #2759's rule: the page draws its own footer
    /// (`SnapPageFooter`), and its comments come back above the post's block
    /// as ONE surface — the stream while a post has few comments, the
    /// danmaku once it has enough. Never both, and no empty state: the
    /// bar's field is the invitation.
    private(set) var onePerPage = false

    /// The one surface a page shows.
    enum Shown: Equatable {
        /// The danmaku: the band's queue cleared its own gate
        /// (`CommentTickerBuilder.minTickerCount`) — never the post's count.
        case band
        /// The stream: every comment, one at a time.
        case stream
    }

    /// Decided once per visit, when the page's comments load; nil until
    /// then, and again once the page leaves the screen.
    private(set) var shown: Shown?
    /// The streams last handed over: a page whose comments landed before the
    /// layout told it which mode it is in shows them once it knows.
    private var lastStreams: FeedViewModel.CommentStreams?

    /// One surface above the block `caption` opens (#2759, #3157), or
    /// classic's two on the caption.
    func setOnePerPage(_ on: Bool, over caption: UIView?) {
        seat(aboveBlockOf: on ? caption : nil)
        guard on != onePerPage else { return }
        onePerPage = on
        shown = nil
        commentTicker.setComments([])
        commentTicker.setReservesBand(false)
        subtitleView.setCues([])
        commentEmptyState.setVisible(false)
        coverWithScrim(nil)
        if let lastStreams { updateCommentStreams(lastStreams) }
    }

    /// The page left the screen, or its cell is reused: the next visit picks
    /// again.
    func endVisit() {
        shown = nil
    }

    /// Cell reuse: the next post brings its own streams, its band at rest.
    func reset() {
        shown = nil
        lastStreams = nil
        bandRest.rest(animated: false)
    }

    /// The one surface for `streams` (#2759).
    ///
    /// - **Which:** the band when its queue is non-empty (it cleared its
    ///   gate, the band setting on), else the stream (every comment, the
    ///   stream setting on), else nothing. The settings fall out of it: band
    ///   off → the stream; stream off → the band or nothing; both → nothing.
    /// - **Once:** a page keeps its surface while it is on screen; comments
    ///   landing meanwhile join it. A seed (the cache's top comments, not
    ///   loaded) decides only for the band — it can only grow — so a stream
    ///   chosen on a seed never turns into the band under the viewer's eyes.
    private func applyOne(_ streams: FeedViewModel.CommentStreams) {
        commentEmptyState.setVisible(false)
        if shown == nil {
            if !streams.reactions.isEmpty {
                shown = .band
            } else if streams.isLoaded, !streams.everyCue.isEmpty {
                shown = .stream
            }
        }
        switch shown {
        case .band:
            commentTicker.setReservesBand(true)
            commentTicker.setComments(streams.reactions, upNext: streams.upNextID)
            subtitleView.setCues([])
        case .stream:
            commentTicker.setComments([])
            commentTicker.setReservesBand(false)
            subtitleView.setCues(streams.everyCue, upNext: streams.upNextID)
        case nil:
            commentTicker.setComments([])
            commentTicker.setReservesBand(false)
            subtitleView.setCues([])
        }
        coverWithScrim(shown)
    }

    /// Replaces both comment surfaces' content (the ticker's wrap-around
    /// queue and the subtitle zone's cue list). Live cells only — the flight
    /// replica must never receive this (moving/timed content cannot be
    /// pixel-identical across two instances), which is why it is not part of
    /// `configure`. Empty streams hide their surface. Text-only posts refuse
    /// content entirely (empty shell) — gated here, not at the callers, so
    /// every arrival path (dequeue pull, async push) hits the same wall.
    func updateCommentStreams(_ streams: FeedViewModel.CommentStreams) {
        guard host.hasMedia else { return }
        lastStreams = streams
        // #2759: one surface on a page with its own footer.
        if onePerPage { return applyOne(streams) }
        commentTicker.setComments(streams.reactions)
        // Loaded, the band follows the bubbles: none, it goes. A SEED (top
        // comments from the cache, not loaded) knows nearly as well — a seed
        // with cues and no bubbles reserved the band by the card's count and
        // left the stream floating over a hole until the load collapsed it
        // (filmed on a device, 25 September 2026). Only a page with no
        // streams at all keeps the card's guess.
        if streams.isLoaded || streams.commentCount > 0 {
            commentTicker.setReservesBand(!streams.reactions.isEmpty)
        }
        subtitleView.setCues(streams.subtitles)
        // THE COUNT IS THE WHOLE CONDITION (product rule 2026-08-08): no
        // comments → the empty state; one or more → the comment stream speaks for
        // the post and the empty state stays down. The zone is never blank on
        // either side of that line, and this view is not where that is
        // enforced — `SubtitleCommentBuilder` guarantees a non-empty cue
        // list for any post the band isn't already carrying, so "has
        // comments" and "the zone renders" cannot come apart. A count pill
        // ("2 comments") was tried in this slot as a stand-in for the
        // stream and removed; the stream itself is the answer.
        //
        // `isLoaded` is the load/zero seam: an unloaded stream carries a
        // zero count too, so without it the empty state would flash on every page
        // while its fetch is in flight.
        commentEmptyState.setVisible(streams.isLoaded && streams.commentCount == 0)
    }

    /// The flight's hold, passed to the ticker: no pre-fill at a transient
    /// width (see `SnapCommentTickerView.setHeldForFlight`).
    func setTickerHeldForFlight(_ held: Bool) {
        commentTicker.setHeldForFlight(held)
    }

    /// See `SnapSubtitleView.replayEntrance`.
    func replaySubtitleEntrance() {
        subtitleView.replayEntrance()
    }

    /// Streams while the owning cell is on screen (visibility-scoped — a
    /// page dragged partway in already flows; see the cell's
    /// `setTickerStreaming`).
    func setTickerActive(_ active: Bool) {
        commentTicker.setActive(active)
        if !active { endVisit() }
    }

    /// "Don't Cover People" (#484): the band to mask — always the same view,
    /// shown or not (it appears once its comments arrive).
    var personOcclusionTicker: UIView { commentTicker }
    /// Whether that band is on screen now.
    var isPersonOcclusionBandShown: Bool { !commentTicker.isHidden && commentTicker.window != nil }

    /// Cycles while the owning cell is on screen — the band's visibility
    /// seam (plus the settle backstop for foregrounding), NOT playback's
    /// settle scope: the persistent row is static content between
    /// handoffs, so it must ride a half-dragged page like the caption
    /// does instead of popping in after settle.
    func setSubtitlesActive(_ active: Bool) {
        subtitleView.setActive(active)
        // The empty state rides the same seam — its label's dwell is a
        // READING clock, so it starts when the page is actually on screen,
        // not when the stream lands on a cell still off in the pager.
        commentEmptyState.setActive(active)
    }
}
