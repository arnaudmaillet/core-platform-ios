import CoreModels
import CoreStorage
import Foundation
import MediaCore
import PostGrid
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces

/// Every way a post can come home, for every kind of post.
///
/// ## Why a matrix
///
/// A dismissal is not one transition, it is a product: the shape the feed is
/// drawn in (tiles or timeline rows) × what the post being closed IS (a
/// photograph, a video, text) × where that post sits relative to the one that
/// was tapped (the same, a few rows down, far past the realized window, or no
/// longer in the list at all). Each dimension has changed the answer at some
/// point, and every defect so far has been one cell of this table that nobody
/// had opened.
///
/// The rule the whole table serves (the owner, 2026-10-16, #1269/#1283):
/// **a close always comes home to the tile that was tapped**, whatever the
/// viewer paged to, crossfading the page's picture into the tile's own clip —
/// and nothing in the grid moves to meet it. The close used to ADOPT the post
/// the viewer ended on into the tapped slot on a mosaic; that is gone, and so
/// are its tests.
@MainActor
struct DismissalReturnMatrixTests {
    private struct SilentFetcher: ImageFetching {
        func fetchImageData(for url: URL) async throws -> Data { Data() }
    }

    /// A corpus whose kinds cycle photo → video → text, so any index reaches a
    /// known kind and every case below can name the one it wants.
    private func corpus(_ count: Int = 30) -> [GalleryPost] {
        (0..<count).map { index in
            let kind: GalleryPost.Kind = switch index % 3 {
            case 0: .photo
            case 1: .video
            default: .text
            }
            return GalleryPost(
                id: PostID("p\(index)"),
                kind: kind,
                isRepost: false,
                thumbnailURL: kind == .text ? nil : URL(string: "https://example.test/\(index).jpg"),
                aspectRatio: 1,
                caption: "caption \(index)",
                publishedAtMS: 0
            )
        }
    }

    private func page(
        style: PostGridPageView.Style, count: Int = 30, height: CGFloat = 852
    ) -> PostGridPageView {
        let page = PostGridPageView(
            imagePipeline: ImagePipeline(fetcher: SilentFetcher()), style: style,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            withheldPosts: UnavailablePosts(viewerEvents: ViewerEvents())
        )
        page.frame = CGRect(x: 0, y: 0, width: 393, height: height)
        page.render(.content(corpus(count)))
        page.layoutIfNeeded()
        return page
    }

    /// The source every host of the grid builds at the tap: the page's own
    /// origin (`heroOrigin`), flown by the shared source.
    private func heroSource(
        on page: PostGridPageView, tapped: GalleryPost, landed: @escaping () -> PostID?
    ) -> ExternalHeroZoomSource {
        ExternalHeroZoomSource(
            origin: page.heroOrigin(opening: tapped, stream: [tapped], in: page, continuation: nil),
            settle: { (id: landed(), cover: nil, page: nil) }
        )
    }

    /// Stages a dismissal exactly as the flight does: build the source the tap
    /// builds, tell it the feed settled on `landed`, and let it stage.
    @discardableResult
    private func stageDismissal(
        on page: PostGridPageView, tapped: GalleryPost, landed: PostID?
    ) -> ExternalHeroZoomSource {
        let source = heroSource(on: page, tapped: tapped, landed: { landed })
        source.zoomSourceWillStageDismissal()
        return source
    }

    /// Where a close anchored to `id` lands: its media.
    private func landingRect(of id: PostID, in page: PostGridPageView) -> CGRect? {
        page.hero(for: id, in: page)?.frame
    }

    // MARK: - Home to the tapped tile, always

    /// ⚠️ THE MATRIX: every shape × what the post being closed IS × how far the
    /// viewer paged. The grid holds still, and the close lands on the tile
    /// that was tapped — never on the post the viewer ended on.
    @Test(arguments: [PostGridPageView.Style.discover, .grid, .list], [0, 1, 2])
    func aCloseAlwaysComesHomeToTheTappedTile(style: PostGridPageView.Style, landingKind: Int) {
        for distance in [0, 3, 24] {
            let page = page(style: style)
            let before = page.posts.map(\.id)
            let tapped = page.posts[1]
            let landed = before[min(before.count - 1, 1 + distance + landingKind)]

            let source = stageDismissal(on: page, tapped: tapped, landed: landed)

            #expect(page.posts.map(\.id) == before,
                    "a \(style) close from \(distance) posts on moved the grid to meet it")
            let home = landingRect(of: tapped.id, in: page)
            #expect(home != nil, "precondition: the tapped tile is on screen")
            #expect(source.zoomHeroFrame(in: page) == home,
                    "a \(style) close from \(distance) posts on did not land on the tapped tile")
        }
    }

    /// ⚠️ STAGING IS NOT ONCE-ONLY: a cancelled grab keeps its source, and the
    /// second staging must leave the grid exactly as the first.
    @Test func stagingTwiceLeavesTheGridUntouched() {
        let page = page(style: .grid, count: 8)
        let before = page.posts.map(\.id)
        var landed = before[5]
        let source = heroSource(on: page, tapped: page.posts[1], landed: { landed })
        source.zoomSourceWillStageDismissal()
        landed = before[6]
        source.zoomSourceWillStageDismissal()
        #expect(page.posts.map(\.id) == before)
        #expect(source.zoomHeroFrame(in: page) == landingRect(of: before[1], in: page))
    }

    /// ⚠️ A TAPPED TILE THAT LEFT THE GRID (#2048: the server stopped showing
    /// its post) still gets a flight: to the middle of the screen, dissolving
    /// — never UIKit's plain pop, the cut the owner saw.
    @Test func aTappedTileThatLeftTheGridFliesToTheMiddle() {
        let page = page(style: .list)
        let posts = page.posts
        let source = heroSource(on: page, tapped: posts[0], landed: { posts[3].id })
        page.render(.content(Array(posts.dropFirst())))
        page.layoutIfNeeded()
        source.zoomSourceWillStageDismissal()
        #expect(!source.zoomSourceIsOnScreen)
        let landing = source.zoomHeroFrame(in: page)
        #expect(abs(landing.midX - page.bounds.midX) < 1 && abs(landing.midY - page.bounds.midY) < 1,
                "it lands at \(landing), not the middle")
    }

    /// A post the page does not hold (dropped by a refresh, or never there)
    /// changes nothing: the close goes home.
    @Test func aPostNobodyHoldsLeavesTheGridAlone() {
        let page = page(style: .grid)
        let before = page.posts.map(\.id)
        let source = stageDismissal(on: page, tapped: page.posts[4], landed: PostID("ghost"))
        #expect(page.posts.map(\.id) == before)
        #expect(source.zoomHeroFrame(in: page) == landingRect(of: before[4], in: page))
    }

    /// A feed that has not answered yet is asked this too — a pop can beat the
    /// first page in — and nothing breaks.
    @Test func anEmptyFeedRefusesQuietly() {
        let page = PostGridPageView(
            imagePipeline: ImagePipeline(fetcher: SilentFetcher()), style: .list,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            withheldPosts: UnavailablePosts(viewerEvents: ViewerEvents())
        )
        page.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        page.layoutIfNeeded()
        stageDismissal(on: page, tapped: corpus(1)[0], landed: PostID("p1"))
        #expect(page.posts.isEmpty)
    }

    // MARK: - The display the viewer gets back

    /// Nothing on the grid may be invisible once no flight is in the air.
    ///
    /// The end state, not the calls: a row hidden by a driver that never got to
    /// put it back looks exactly like a row nobody ever hid, and only the
    /// pixels tell them apart.
    private func expectNothingConcealed(_ page: PostGridPageView, _ comment: Comment) {
        let collection = page.subviews.compactMap { $0 as? UICollectionView }.first
        for cell in collection?.visibleCells ?? [] {
            #expect(cell.isHidden == false, comment)
            #expect(cell.alpha == 1, comment)
            if let row = cell as? PostGridListRowCell {
                #expect(row.isHeroMediaConcealed == false, comment)
            }
        }
    }

    /// A whole round trip, the way the app performs one: the push hides the
    /// tapped row's media so the card flies alone, the close re-points at
    /// the tapped tile, and then either the flight lands (and puts
    /// its own hide back) or another driver finishes the close and the screen's
    /// own return sweep does.
    private func roundTrip(
        on page: PostGridPageView,
        tapped: GalleryPost,
        landed: PostID,
        flightLands: Bool
    ) {
        let source = heroSource(on: page, tapped: tapped, landed: { landed })
        source.setZoomSourceHidden(true)
        source.zoomSourceWillStageDismissal()
        if flightLands {
            source.setZoomSourceHidden(false)
        } else {
            // What `viewDidAppear` does when the grid is on screen again.
            page.clearHeroConcealment()
        }
    }

    /// ⚠️ THE HIDE AND THE UNHIDE CAN BELONG TO DIFFERENT DRIVERS.
    ///
    /// This is the reported leak. The push hides the tapped row's media; the
    /// flight's own return is what puts it back. But the feed is a pager — end
    /// on a text post and the close belongs to the SLIDE driver, which knows
    /// nothing about a hide it did not make. The row came back with its caption
    /// and a blank where its photograph was, and stayed that way: one more row
    /// per round trip, which is why it was reported "after several iterations".
    @Test(arguments: [PostGridPageView.Style.grid, .list])
    func aCloseFinishedByAnotherDriverStillGivesTheRowBack(style: PostGridPageView.Style) {
        let page = page(style: style)
        let tapped = page.posts[1]

        roundTrip(on: page, tapped: tapped, landed: page.posts[14].id, flightLands: false)

        expectNothingConcealed(page, "a row stayed hidden after the close ended")
    }

    /// And the ordinary case, where the flight does land, is unchanged.
    @Test(arguments: [PostGridPageView.Style.grid, .list])
    func aFlightThatLandsGivesTheRowBackItself(style: PostGridPageView.Style) {
        let page = page(style: style)

        roundTrip(
            on: page, tapped: page.posts[1], landed: page.posts[13].id, flightLands: true
        )

        expectNothingConcealed(page, "the flight's own return left something hidden")
    }

    /// ⚠️ AND IT DOES NOT ACCUMULATE.
    ///
    /// One leaked row is a bug; the report was about what six of them look
    /// like. Each trip departs from a different row, so a leak that survives
    /// one round trip is still on screen at the end of the next.
    @Test func sixRoundTripsLeaveNothingHidden() {
        let page = page(style: .list)

        for trip in 0..<6 {
            roundTrip(
                on: page,
                tapped: page.posts[trip],
                landed: page.posts[trip + 13].id,
                flightLands: trip.isMultiple(of: 2)
            )
            expectNothingConcealed(page, "a row was left hidden by trip \(trip)")
        }
        #expect(page.posts.count == 30)
    }

    /// ⚠️ NO CLOSE COLLAPSES INTO THE MIDDLE OF THE SCREEN WHILE ITS POST HAS A
    /// ROW.
    ///
    /// `hero(for:)` answers nil for a text row; a close whose anchor had no rect
    /// at all flew a blank card into the centre of the screen. Reported as
    /// "the transition window returns to the middle". The row's own rect is
    /// the floor under every kind.
    @Test(arguments: [0, 1, 2])
    func aCloseAlwaysHasARectWhateverKindItsAnchorTurnedOutToBe(kindOffset: Int) {
        let page = page(style: .list)
        let anchor = page.posts[kindOffset].id   // 0,1,2 → photo, video, text
        let kind = page.posts[kindOffset].kind

        let rect = page.hero(for: anchor, in: page)?.frame
            ?? page.rowFrame(for: anchor, in: page)

        #expect(rect != nil, Comment(rawValue: "a \\(kind) anchor had nowhere to land"))
        #expect(rect != .zero)
    }

    // MARK: - What the landing tile is showing when the card arrives

    /// ⚠️ THE CARD STAYS AND THE MEDIA GOES, on a timeline.
    ///
    /// The landing needs somewhere for the flying photograph to arrive INTO:
    /// with the row's preview left showing, the same picture is on screen twice
    /// for the whole return and the card lands on a copy of itself. Concealing
    /// a ROW takes the preview and leaves the card — header, caption, counters
    /// — so the viewer sees the card they are returning to with a gap in it.
    ///
    /// A tile IS its media, so it goes whole.
    @Test func aTimelineLandingOpensAGapForTheMediaToArriveInto() {
        let list = page(style: .list)
        let grid = page(style: .grid)

        for page in [list, grid] {
            heroSource(on: page, tapped: page.posts[0], landed: { nil }).setZoomSourceHidden(true)
        }
        let row = list.debugCell(for: list.posts[0].id) as? PostGridListRowCell
        #expect(row?.isHidden == false, "the row went whole, its caption with it")
        #expect(row?.isHeroMediaConcealed == true, "the same picture is on screen twice")
        #expect(grid.debugCell(for: grid.posts[0].id)?.isHidden == true, "a tile is its media")
    }
}
