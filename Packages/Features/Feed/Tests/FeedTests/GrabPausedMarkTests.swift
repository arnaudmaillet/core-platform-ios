import CoreModels
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import PostGrid
import Testing
import Transitions
import UIKit
@testable import Feed
@testable import PostSurfaces

/// **A PAUSED CLIP KEEPS ITS ▶ THROUGH A GRAB (#3026).**
///
/// A grab hands the page's picture to the flight card by fading the media
/// card (`SnapPageGrab.handMediaToCard`, #3003), and the ▶ was a subview of
/// it: the mark left with the picture at the grab and came back only after a
/// release (the owner's device, 2026-12-21, a map face's clip). The page
/// itself stays and rides the card, so the mark rides it too — over the
/// picture's middle, through the shrinking window and after a cancel; it
/// leaves with the interface on a commit.
///
/// ⚠️ The flight card is CoreNavigation's and is not built here: the page is
/// told the card's rect as the grab tells it, and "the media's on-screen
/// frame" is where the page maps its picture onto that card, which is the
/// card's own picture area (`SnapZoomDestination.zoomPageFraming`).
@MainActor
struct GrabPausedMarkTests {
    private struct StubSource: VideoSource {
        func playableURL(for url: URL) async throws -> URL {
            FileManager.default.temporaryDirectory.appendingPathComponent("stub.mp4")
        }
    }

    private static let clip = URL(string: "mock://video/umbrella")!
    private static let page = CGRect(x: 0, y: 0, width: 402, height: 874)
    private static let insets = UIEdgeInsets(top: 103, left: 0, bottom: 34, right: 0)
    /// Half the page, at the page's aspect: the shape a held grab keeps.
    private static let card = CGRect(x: 100, y: 220, width: 201, height: 437)

    private static func model(extraPages: Int) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID("post-umbrella"), authorID: ProfileID("a"), authorName: "Ava", metaText: "",
            avatarURL: nil, caption: "Umbrella", mediaURL: clip, mediaKind: .video,
            thumbnailURL: nil, audioText: nil, likeCount: 0,
            extraMedia: (0..<extraPages).map {
                GalleryPost.MediaPage(
                    thumbnailURL: URL(string: "mock://media/\($0 + 1)"),
                    videoURL: URL(string: "mock://video/page-\($0 + 1)")
                )
            }
        )
    }

    /// The post page as a hero landing leaves it — the page draws the clip a
    /// tile is playing — one picture or a collection's first page.
    private static func landedPage(extraPages: Int, mediaAboveBar: Bool)
        async -> (cell: SnapFeedCell, pool: VideoPlaybackController) {
        let pool = VideoPlaybackController(source: StubSource(), poolSize: 4, capacity: 4)
        let cell = SnapFeedCell(frame: page)
        cell.configure(
            with: model(extraPages: extraPages),
            pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            videoPlayback: pool
        )
        cell.applyChromeInsets(insets, pictureArea: mediaAboveBar ? SnapMediaArea.StripLine.own : nil)
        cell.layoutIfNeeded()
        if extraPages > 0 { cell.debugHostRenderViewOnCurrentPage() }
        let tile = VideoRenderView()
        tile.frame = CGRect(x: 0, y: 0, width: 100, height: 100)
        await pool.play(clip, in: tile, scope: "post-umbrella")
        _ = pool.attachSurface(cell.debugRenderSurface, to: clip)
        return (cell, pool)
    }

    /// How opaque `view` is on screen, as `root` draws it: nil when it is
    /// not drawn under `root` at all.
    private static func shownAlpha(_ view: UIView, in root: UIView) -> CGFloat? {
        var node: UIView? = view
        var alpha: CGFloat = 1
        while let current = node {
            if current.isHidden { return 0 }
            alpha *= current.alpha
            if current === root { return alpha }
            node = current.superview
        }
        return nil
    }

    /// Every ▶ drawn under the page, at any opacity above nothing.
    private static func shownMarks(in cell: SnapFeedCell) -> [UIView] {
        func marks(in view: UIView) -> [UIView] {
            (view is PausedClipMarkView ? [view] : []) + view.subviews.flatMap(marks(in:))
        }
        return marks(in: cell.contentView).filter { (shownAlpha($0, in: cell.contentView) ?? 0) > 0.01 }
    }

    private static func centre(of view: UIView, in root: UIView) -> CGPoint {
        view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: root)
    }

    /// The grab as the zoom destination drives the page: armed at rest, the
    /// card drawing, then held at half the page.
    private static func holdGrab(on cell: SnapFeedCell) {
        cell.beginLiveGrab()
        cell.setEngagedDismissal(ZoomDismissState(progress: 0, card: page, cornerRadius: 50, isSettling: false))
        cell.pageGrab.handMediaToCard()
        cell.setEngagedDismissal(ZoomDismissState(progress: 0.6, card: card, cornerRadius: 25, isSettling: false))
    }

    /// The ▶ is drawn, once, over the middle of the picture the card shows.
    private static func expectMarkOnThePicture(_ cell: SnapFeedCell, mediaAboveBar: Bool) throws {
        let mark = try #require(cell.mediaCard.visiblePausedMark, "the page forgot the viewer's pause")
        #expect(shownMarks(in: cell).count == 1, "the grab draws the ▶ \(shownMarks(in: cell).count) times")
        #expect((shownAlpha(mark, in: cell.contentView) ?? 0) > 0.99, "the ▶ left with the picture")
        // Where the page maps its picture onto the card: the card's own
        // picture area — the whole card when the picture is the page.
        let area = mediaAboveBar
            ? SnapMediaArea.rect(in: page.size, safeAreaBottom: insets.bottom, strip: .own)
            : page
        let expected = CGPoint(x: card.midX, y: card.minY + area.midY / page.height * card.height)
        let shown = centre(of: mark, in: cell.contentView)
        #expect(abs(shown.x - expected.x) < 1 && abs(shown.y - expected.y) < 1,
                "the ▶ is at \(shown), the picture's middle at \(expected)")
        let media = centre(of: cell.mediaCard, in: cell.contentView)
        #expect(abs(shown.x - media.x) < 1 && abs(shown.y - media.y) < 1, "the ▶ is off the media card")
    }

    @Test(arguments: [(0, false), (0, true), (2, false), (2, true)])
    func aPausedClipKeepsItsMarkOnThePictureThroughAGrabAndACancel(
        _ extraPages: Int, _ mediaAboveBar: Bool
    ) async throws {
        let (cell, pool) = await Self.landedPage(extraPages: extraPages, mediaAboveBar: mediaAboveBar)
        #expect(cell.togglePlayback() == true, "the premise: the viewer's tap pauses the clip")
        try #require(cell.debugIsShowingPauseGlyph, "the premise: the paused clip wears ▶")

        Self.holdGrab(on: cell)

        #expect(cell.mediaCard.alpha < 0.01, "the premise: the card draws the picture, the page does not")
        try Self.expectMarkOnThePicture(cell, mediaAboveBar: mediaAboveBar)

        // Released short: the card springs back to the page, the page is
        // restored, the playback hand-off runs, the grab ends.
        cell.setEngagedDismissal(ZoomDismissState(progress: 0, card: Self.page, cornerRadius: 50, isSettling: true))
        let springing = Self.centre(of: try #require(cell.mediaCard.visiblePausedMark), in: cell.contentView)
        let picture = Self.centre(of: cell.mediaCard, in: cell.contentView)
        #expect(abs(springing.x - picture.x) < 1 && abs(springing.y - picture.y) < 1,
                "the ▶ parted from the picture on the cancel's way back")
        cell.setEngagedDismissal(ZoomDismissState(progress: 0, card: .zero, cornerRadius: 0, isSettling: false))
        if let card = cell.donateLiveRenderView() { cell.reclaimDonatedPlayback(card) }
        cell.reclaimPlayback()
        cell.startDeferredPlayback()
        cell.endEngagedDismissal()
        cell.layoutIfNeeded()

        let mark = try #require(cell.mediaCard.visiblePausedMark, "the cancel took the viewer's pause away")
        #expect(mark.isDescendant(of: cell.mediaCard), "the ▶ never went back to its picture")
        #expect(Self.shownMarks(in: cell).count == 1)
        #expect((Self.shownAlpha(mark, in: cell.contentView) ?? 0) > 0.99, "the ▶ is gone after the cancel")
        let rest = Self.centre(of: mark, in: cell.contentView)
        let media = Self.centre(of: cell.mediaCard, in: cell.contentView)
        #expect(abs(rest.x - media.x) < 1 && abs(rest.y - media.y) < 1, "the ▶ came back off the picture")
        #expect(pool.isPaused(in: cell.debugRenderSurface) == true, "the cancel resumed the paused clip")
    }

    /// A commit takes the page home: the ▶ fades with its interface in the
    /// release's spring, and the reused page gets it back on its picture.
    @Test func aCommittedGrabFadesTheMarkWithThePage() async throws {
        let (cell, _) = await Self.landedPage(extraPages: 0, mediaAboveBar: true)
        #expect(cell.togglePlayback() == true)
        Self.holdGrab(on: cell)

        cell.setEngagedDismissal(ZoomDismissState(progress: 1, card: Self.card, cornerRadius: 12, isSettling: true))

        #expect(Self.shownMarks(in: cell).isEmpty, "the ▶ stayed while the page left")
        cell.endEngagedDismissal()
        let mark = try #require(cell.mediaCard.visiblePausedMark)
        #expect(mark.isDescendant(of: cell.mediaCard))
    }

    /// A page that plays wears no mark, through the grab or after it.
    @Test func aPlayingClipShowsNoMarkThroughAGrab() async {
        let (cell, _) = await Self.landedPage(extraPages: 0, mediaAboveBar: true)
        #expect(!cell.debugIsShowingPauseGlyph, "the premise: the clip plays")

        Self.holdGrab(on: cell)
        #expect(Self.shownMarks(in: cell).isEmpty, "a playing clip wears ▶ in the grab")

        cell.endEngagedDismissal()
        #expect(Self.shownMarks(in: cell).isEmpty)
    }
}
