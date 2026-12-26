import CoreModels
import DesignSystem
import Foundation
import PostGrid
@testable import PostSurfaces
import Testing
import ThreadKit
import UIKit
@testable import Feed

/// The full-screen media page's comments back above the author line (#2759):
/// ONE surface at a time — the stream while a post has few comments, the
/// danmaku once the band's own queue clears its gate — decided once per
/// visit, never both, nothing on a post with no comments.
@MainActor
struct SnapOneCommentSurfaceTests {
    static let frame = CGRect(x: 0, y: 0, width: 390, height: 844)

    private static func model(comments: Int64 = 3) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID("p1"), authorID: ProfileID("tessa"), authorName: "Tessa Lima",
            metaText: "@tessa · 2h", avatarURL: nil, caption: "c",
            mediaURL: URL(string: "https://example.test/p1.mp4"), mediaKind: .video,
            thumbnailURL: nil, audioText: nil, likeCount: 0,
            cardMetrics: PostCardMetrics(reactions: 3, comments: comments), authorHandle: "tessa"
        )
    }

    /// A media page's chrome under #2651's layout, its one surface seated
    /// over the author line as the screen seats it.
    private static func chrome() -> SnapChromeView {
        let chrome = SnapChromeView(frame: frame)
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 83, right: 0))
        chrome.actionColumn.setLayout(.authorOnTop)
        chrome.configure(with: model())
        chrome.commentSurfaces.setOnePerPage(true, over: chrome.captionLabel)
        chrome.setActionsOnAuthorLine(true)
        chrome.layoutIfNeeded()
        return chrome
    }

    private static func entry(_ id: String, _ body: String) -> CommentEntry {
        CommentEntry(id: id, authorID: ProfileID("a\(id)"), authorName: "A \(id)", authorHandle: "a\(id)",
                     body: body, createdAt: Date(timeIntervalSince1970: 1_800_000_000))
    }

    /// The streams the view model builds for `entries`, both settings on
    /// unless switched off.
    private static func streams(
        _ entries: [CommentEntry], band: Bool = true, stream: Bool = true, loaded: Bool = true,
        upNext: String? = nil
    ) -> FeedViewModel.CommentStreams {
        let reactions = band ? CommentTickerBuilder().build(entries, postID: PostID("p1")) : []
        let subtitles = stream
            ? SubtitleCommentBuilder().build(entries, postID: PostID("p1"), tickerIsRendering: !reactions.isEmpty)
            : []
        let every = stream ? SubtitleCommentBuilder().buildEvery(entries, postID: PostID("p1")) : []
        return FeedViewModel.CommentStreams(reactions: reactions, subtitles: subtitles, commentCount: entries.count,
                                            isLoaded: loaded, everyCue: every, upNextID: upNext)
    }

    private static let dense = (0..<12).map { entry("r\($0)", ["GG 🔥", "lol", "W", "🔥🔥", "so good", "clean",
                                                               "no way 😂", "big mood", "😭😭", "again!!",
                                                               "wild", "👏👏"][$0]) }
    private static let sparse = [entry("s0", "This is the best light I have seen all year"), entry("s1", "Where is this?")]
    private static let reactionsOnly = [entry("x0", "W"), entry("x1", "🔥🔥")]

    private static func onShow(_ chrome: SnapChromeView) -> (band: Bool, stream: Bool) {
        (!chrome.commentTicker.isHidden && chrome.commentTicker.reservesBand, !chrome.subtitleView.isHidden)
    }

    // MARK: - Which

    /// Plenty of reactions: the danmaku, alone.
    @Test func plentyOfReactionsPlayTheDanmaku() {
        let chrome = Self.chrome()
        chrome.updateCommentStreams(Self.streams(Self.dense))
        #expect(chrome.commentSurfaces.shown == .band)
        #expect(Self.onShow(chrome) == (true, false))
    }

    /// A handful of comments: the stream, every one of them — reactions too.
    @Test func aHandfulOfCommentsPlayTheStreamWithEveryComment() {
        let chrome = Self.chrome()
        chrome.updateCommentStreams(Self.streams(Self.reactionsOnly + Self.sparse))
        #expect(chrome.commentSurfaces.shown == .stream)
        #expect(Self.onShow(chrome) == (false, true))
        let every = Self.streams(Self.reactionsOnly + Self.sparse).everyCue.map(\.id)
        #expect(every == ["x0", "x1", "s0", "s1"], "the stream left reactions out: \(every)")
    }

    /// Never both, over dense, sparse, reaction-only and zero comments; and
    /// on zero, nothing — no surface, no pill.
    @Test func neverBothAndNothingOnZero() {
        for entries in [Self.dense, Self.sparse, Self.reactionsOnly, Self.dense + Self.sparse, []] {
            let chrome = Self.chrome()
            chrome.updateCommentStreams(Self.streams(entries))
            let shown = Self.onShow(chrome)
            #expect(!(shown.band && shown.stream), "both on \(entries.map(\.id))")
            if entries.isEmpty {
                #expect(shown == (false, false) && chrome.commentSurfaces.shown == nil)
                #expect(chrome.commentSurfaces.commentEmptyState.isHidden, "the \"No comments yet\" pill came back")
            }
        }
    }

    /// The viewer's settings win: band off → the stream; stream off → the
    /// band when it has enough, else nothing; both off → nothing.
    @Test func theViewersSettingsPick() {
        func shown(_ entries: [CommentEntry], band: Bool, stream: Bool) -> SnapChromeCommentSurfaces.Shown? {
            let chrome = Self.chrome()
            chrome.updateCommentStreams(Self.streams(entries, band: band, stream: stream))
            return chrome.commentSurfaces.shown
        }
        #expect(shown(Self.dense, band: false, stream: true) == .stream)
        #expect(shown(Self.dense, band: true, stream: false) == .band)
        #expect(shown(Self.sparse, band: true, stream: false) == nil)
        #expect(shown(Self.dense, band: false, stream: false) == nil)
    }

    // MARK: - Once per visit

    /// Comments landing during the visit join the surface on show: a stream
    /// never turns into the danmaku under the viewer's eyes. The next visit
    /// picks again.
    @Test func theSurfaceNeverSwapsDuringAVisit() {
        let chrome = Self.chrome()
        chrome.updateCommentStreams(Self.streams(Self.sparse))
        #expect(chrome.commentSurfaces.shown == .stream)
        chrome.updateCommentStreams(Self.streams(Self.sparse + Self.dense))
        #expect(chrome.commentSurfaces.shown == .stream, "the stream swapped for the band mid-visit")
        #expect(Self.onShow(chrome) == (false, true))
        chrome.commentSurfaces.endVisit()
        chrome.updateCommentStreams(Self.streams(Self.sparse + Self.dense + [Self.entry("n", "GG")]))
        #expect(chrome.commentSurfaces.shown == .band, "the next visit did not pick again")
    }

    /// A seed (the cache's top comments, not loaded) decides only for the
    /// band — it can only grow — so the stream waits for the load.
    @Test func aSeedDecidesOnlyForTheBand() {
        let chrome = Self.chrome()
        chrome.updateCommentStreams(Self.streams(Self.sparse, loaded: false))
        #expect(chrome.commentSurfaces.shown == nil)
        chrome.updateCommentStreams(Self.streams(Self.sparse))
        #expect(chrome.commentSurfaces.shown == .stream)
        let seeded = Self.chrome()
        seeded.updateCommentStreams(Self.streams(Self.dense, loaded: false))
        #expect(seeded.commentSurfaces.shown == .band)
    }

    /// Comments that landed before the layout told the page its mode show
    /// as its one surface once it knows (the cell's order on a device).
    @Test func streamsThatLandedFirstShowOnceTheModeIsSet() {
        let chrome = SnapChromeView(frame: Self.frame)
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 83, right: 0))
        chrome.configure(with: Self.model())
        chrome.updateCommentStreams(Self.streams(Self.sparse))
        chrome.actionColumn.setLayout(.authorOnTop)
        chrome.commentSurfaces.setOnePerPage(true, over: chrome.captionLabel)
        #expect(chrome.commentSurfaces.shown == .stream)
        #expect(Self.onShow(chrome) == (false, true))
    }

    /// The viewer's own emote shows at once in the stream on show.
    @Test func theViewersEmoteCutsIntoTheStream() {
        let chrome = Self.chrome()
        chrome.commentSurfaces.setSubtitlesActive(true)
        chrome.updateCommentStreams(Self.streams(Self.sparse))
        let mine = Self.entry("mine", "😆")
        chrome.updateCommentStreams(Self.streams([mine] + Self.sparse, upNext: "mine"))
        #expect(chrome.subtitleView.debugShownCue == "😆", "the emote waits its turn: \(chrome.subtitleView.debugShownCue ?? "-")")
        #expect(chrome.commentSurfaces.shown == .stream)
    }

    // MARK: - Where

    /// Directly above the caption (#3157; the gap itself is
    /// `SnapMediaBlockTests`'), the band's lanes edge to edge (#3089)
    /// and over the column's sound, never behind it, and the scrim lifted to
    /// cover the surface with its usual lead.
    @Test func theSurfaceSitsAboveTheCaptionUnderTheScrim() {
        let chrome = Self.chrome()
        let restingScrim = chrome.scrimView.frame.minY
        chrome.updateCommentStreams(Self.streams(Self.dense))
        chrome.layoutIfNeeded()
        let band = chrome.commentTicker.frame
        #expect(Self.gap(under: band, lane: CommentBandMetrics.laneBubbleHeight, face: 20, in: chrome) == 16, "the band is not on the caption")
        #expect(band.minX == 0 && band.maxX == chrome.bounds.width, "the band is not edge to edge")
        #expect(band.maxY <= chrome.soundStation.frame.minY + 0.5, "a lane runs under the column")
        #expect(chrome.scrimView.frame.minY <= band.minY - SnapPageScrim.scrimLead + 0.5, "the scrim stops under the band")
        #expect(chrome.scrimView.frame.minY < restingScrim)

        let stream = Self.chrome()
        stream.updateCommentStreams(Self.streams(Self.sparse))
        stream.layoutIfNeeded()
        let pill = stream.subtitleView.frame
        #expect(Self.gap(under: pill, lane: pill.height, face: 28, in: stream) == 16, "the stream is not on the caption")
        #expect(stream.scrimView.frame.minY <= pill.minY - SnapPageScrim.scrimLead + 0.5)
        // ⚠️ The scrim moves, never the surface (the owner's device): the
        // stream keeps its two-line slot under the lifted scrim, and the
        // band its lanes — squashed, the pill was drawn 22 pt low.
        #expect(abs(pill.height - stream.subtitleView.intrinsicContentSize.height) < 0.5,
                "the stream was squashed to \(pill.height) pt")
        #expect(band.height > 1, "the band was squashed")
    }

    /// From the lowest `face` of `surface`, at the centre of its `lane`,
    /// to the capitals of the caption, in whole points.
    private static func gap(under surface: CGRect, lane: CGFloat, face: CGFloat, in chrome: SnapChromeView) -> CGFloat {
        let capitals = chrome.captionLabel.frame.minY + SnapChromeGeometry.captionRoomOverCapitals(tall: true)
        return (capitals - (surface.maxY - (lane - face) / 2)).rounded()
    }

    /// A tap on either surface opens the comments.
    @Test func aTapOnEitherSurfaceOpensTheComments() {
        let chrome = Self.chrome()
        var opened = 0
        chrome.onCommentsTapped = { opened += 1 }
        chrome.subtitleView.onTap?()
        chrome.commentTicker.onTap?()
        #expect(opened == 2)
    }
}
