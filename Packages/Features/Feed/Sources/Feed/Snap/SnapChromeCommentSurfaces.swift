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
/// (#2521): the danmaku band and the comment stream — their content, which
/// reaches them only through `updateCommentStreams`, and their visibility
/// seam. The chrome lays them out and fades them.
///
/// ⚠️ ONE SURFACE PER PAGE (#2759), above the post's block: the stream while
/// a post has few comments, the danmaku once it has enough. Never both, and
/// nothing for a post without comments: the bar's field is the invitation.
@MainActor
final class SnapChromeCommentSurfaces {
    private unowned let host: any SnapChromeCommentSurfacesHost

    /// The danmaku band, floating over the media directly above the caption.
    /// Content reaches it only through `updateCommentStreams` — never through
    /// `configure` — so the flight replica renders an empty, invisible band
    /// by construction and the card stays pixel-identical to the landed page.
    let commentTicker = SnapCommentTickerView()

    /// The comment stream, in the band's place: a persistent row, one
    /// comment at a time (`MediaCommentView`, #3151).
    /// Same content contract as the band (arrives only via
    /// `updateCommentStreams`, so the flight replica's zone is empty by
    /// construction) and the same visibility-scoped activation, so the
    /// zone rides a page being dragged in.
    let subtitleView = SnapSubtitleView()

    /// The danmaku rests dimmed and wakes at full under a finger (#2759).
    private(set) lazy var bandRest = SnapBandRest(band: commentTicker)

    init(host: any SnapChromeCommentSurfacesHost) {
        self.host = host
        _ = bandRest
    }

    // MARK: - Seats

    /// Either surface directly above the post's block (#2759), its caption
    /// or, with none, its author's row (#3157).
    private var blockSeats: [NSLayoutConstraint] = []
    /// Where a comment's face ends against the caption's top (#3157,
    /// `SnapMediaBlock`): what is seen of the block is one gap under it.
    var faceOverCaption: CGFloat = -Spacing.md {
        didSet { if faceOverCaption != oldValue { placeBlockSeats() } }
    }
    /// The scrim's top no lower than the surface on show's, less its lead.
    private var scrimOverBand: NSLayoutConstraint?
    private var scrimOverStream: NSLayoutConstraint?
    private weak var scrim: UIView?

    /// The surfaces' seats over `caption` and the scrim's top: the caption
    /// block's, less the lead — lifted to cover the surface on show (#2759:
    /// it starts its usual distance above it).
    func installSeats(caption: UIView, scrim: UIView) {
        self.scrim = scrim
        blockSeats = [
            subtitleView.bottomAnchor.constraint(equalTo: caption.topAnchor),
            commentTicker.bottomAnchor.constraint(equalTo: caption.topAnchor),
        ]
        placeBlockSeats()
        NSLayoutConstraint.activate(blockSeats)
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

    /// The page left the screen, or its cell is reused: the next visit picks
    /// again.
    func endVisit() {
        shown = nil
    }

    /// Cell reuse: the next post brings its own streams, its band at rest.
    func reset() {
        shown = nil
        bandRest.rest(animated: false)
    }

    /// Replaces the comment surfaces' content. Live cells only — the flight
    /// replica must never receive this (moving/timed content cannot be
    /// pixel-identical across two instances), which is why it is not part of
    /// `configure`. Empty streams hide their surface. Text-only posts refuse
    /// content entirely (empty shell) — gated here, not at the callers, so
    /// every arrival path (dequeue pull, async push) hits the same wall.
    ///
    /// - **Which:** the band when its queue is non-empty (it cleared its
    ///   gate, the band setting on), else the stream (every comment, the
    ///   stream setting on), else nothing. The settings fall out of it: band
    ///   off → the stream; stream off → the band or nothing; both → nothing.
    /// - **Once:** a page keeps its surface while it is on screen; comments
    ///   landing meanwhile join it. A seed (the cache's top comments, not
    ///   loaded) decides only for the band — it can only grow — so a stream
    ///   chosen on a seed never turns into the band under the viewer's eyes.
    func updateCommentStreams(_ streams: FeedViewModel.CommentStreams) {
        guard host.hasMedia else { return }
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
    }
}
