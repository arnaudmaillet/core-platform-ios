import CoreModels
import CoreNavigation
import CoreStorage
import MediaCore
import PostGrid
import TestSupport
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces

/// The wall of media as a screen (#3244): what it loads, and how it is left.
/// Its places and its motion are `MediaWallGridTests` and `MediaWallScrollTests`.
@MainActor
struct MediaWallViewControllerTests {
    private struct SilentFetcher: ImageFetching {
        func fetchImageData(for url: URL) async throws -> Data { Data() }
    }

    /// A list handed out page by page, and the tokens it was asked for.
    private final class Source: MediaWallSource {
        let posts: [GalleryPost]
        let pageSize: Int
        var asked: [String?] = []
        /// How many requests fail, from the one numbered `firstFailure`.
        var failures = 0
        var firstFailure = 0

        init(_ posts: [GalleryPost], pageSize: Int = 30) {
            self.posts = posts
            self.pageSize = pageSize
        }

        func page(after token: String?) async throws -> (posts: [GalleryPost], next: String?) {
            asked.append(token)
            if failures > 0, asked.count > firstFailure {
                failures -= 1
                throw URLError(.notConnectedToInternet)
            }
            let start = token.flatMap(Int.init) ?? 0
            let end = min(start + pageSize, posts.count)
            return (Array(posts[start..<end]), end < posts.count ? String(end) : nil)
        }
    }

    private func post(_ id: String, _ kind: GalleryPost.Kind = .photo) -> GalleryPost {
        GalleryPost(
            id: PostID(id), kind: kind, isRepost: false,
            thumbnailURL: kind == .text ? nil : URL(string: "https://example.com/\(id).jpg"),
            caption: "post \(id)", publishedAtMS: 0, reactionCount: 12
        )
    }

    private func open(
        _ source: Source, withheld: UnavailablePosts = UnavailablePosts(viewerEvents: ViewerEvents()),
        opening: @escaping (SnapFeedHeroOrigin) -> Void = { _ in }
    ) -> (wall: MediaWallViewController, window: UIWindow) {
        let wall = MediaWallViewController(
            source: source, imagePipeline: ImagePipeline(fetcher: SilentFetcher()), videoPlayback: nil,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            withheldPosts: withheld, openPost: { _, origin, _ in opening(origin) }
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = wall
        window.isHidden = false
        window.layoutIfNeeded()
        return (wall, window)
    }

    /// Two lists, two walls: it shows what it is given, in that order.
    @Test(arguments: ["likes", "places"])
    func itShowsTheListItIsGiven(_ list: String) async {
        let source = Source((0..<30).map { post("\(list)-\($0)") })
        let (wall, window) = open(source)
        defer { window.isHidden = true }
        let shown = await settle { wall.debugPage.posts.count == 30 }
        #expect(shown)
        #expect(wall.debugPage.posts.map(\.id) == source.posts.map(\.id))
    }

    /// The picture alone, on the wall and on the card that flies from it.
    @Test func itsTilesAreBare() async throws {
        var opened: SnapFeedHeroOrigin?
        let (wall, window) = open(Source((0..<30).map { post("\($0)") })) { opened = $0 }
        defer { window.isHidden = true }
        let shown = await settle { !wall.debugPage.posts.isEmpty }
        #expect(shown)
        window.layoutIfNeeded()
        let tiles = wall.debugPage.collectionView.visibleCells.compactMap { $0 as? PostGridTileCell }
        #expect(!tiles.isEmpty)
        #expect(tiles.allSatisfy { !$0.debugShowsCornerLikes && !$0.debugShowsCountGradient })
        wall.debugPage.onItemTapped?(0)
        #expect(try #require(opened).style == .listMedia, "the flight's card would show a count")
    }

    /// Words have no place on it, and a post that comes twice keeps its first.
    @Test func mediaAloneAndEachPostOnce() async {
        let source = Source(
            [post("a"), post("words", .text), post("b"), post("a"), post("c", .video), post("b")], pageSize: 3
        )
        let (wall, window) = open(source)
        defer { window.isHidden = true }
        let shown = await settle { wall.debugPage.posts.count == 3 }
        #expect(shown)
        #expect(wall.debugPage.posts.map(\.id.rawValue) == ["a", "b", "c"])
    }

    /// It loads until the wall goes past the screen every way, then stops.
    @Test func itLoadsAheadAndNoFarther() async {
        let source = Source((0..<3_000).map { post("\($0)") })
        let (wall, window) = open(source)
        defer { window.isHidden = true }
        let filled = await settle {
            let seen = wall.debugPage.collectionView.bounds
            return wall.debugLayout.reach.contains(seen.insetBy(dx: 0, dy: -seen.height))
        }
        #expect(filled)
        let middle = wall.debugLayout.middle
        #expect(abs(wall.debugPage.collectionView.bounds.midX - middle.x) < 1, "the first post is not in the middle")
        #expect(abs(wall.debugPage.collectionView.bounds.midY - middle.y) < 1, "the first post is not in the middle")
        #expect(source.asked.count < 40, "it goes on loading what nobody nears")
        #expect(Set(source.asked).count == source.asked.count, "a page was asked for twice")
    }

    @Test func aFirstPageThatFailedIsAskedAgain() async {
        let source = Source((0..<30).map { post("\($0)") })
        source.failures = 1
        let (wall, window) = open(source)
        defer { window.isHidden = true }
        let failed = await settle { source.asked.count == 1 && source.failures == 0 }
        #expect(failed)
        await Task.yield()
        wall.debugPage.onRefresh?()
        let shown = await settle { wall.debugPage.posts.count == 30 }
        #expect(shown)
    }

    /// A page that keeps failing is asked for once a drag, not at each step of it.
    @Test func aFailedPageWaitsForTheNextDrag() async {
        let source = Source((0..<300).map { post("\($0)") })
        source.failures = 100
        source.firstFailure = 1
        let (wall, window) = open(source)
        defer { window.isHidden = true }
        let failed = await settle { source.asked.count == 2 }
        #expect(failed)
        let page = wall.debugPage
        for drags in 1...2 {
            page.scrollViewWillBeginDragging(page.collectionView)
            for _ in 0..<20 {
                page.scrollViewDidScroll(page.collectionView)
                await Task.yield()
            }
            let asked = await settle { source.asked.count == 2 + drags }
            #expect(asked)
            // The answer is in: the drag goes on, and asks no more.
            for _ in 0..<20 {
                await Task.yield()
                page.scrollViewDidScroll(page.collectionView)
            }
            #expect(source.asked.count == 2 + drags, "asked again within the drag")
        }
    }

    /// A post learnt unavailable leaves the wall, and nothing else moves.
    @Test func aWithheldPostLeavesItsPlaceEmpty() async throws {
        let withheld = UnavailablePosts(viewerEvents: ViewerEvents())
        withheld.insert([PostID("3")])
        let (wall, window) = open(Source((0..<60).map { post("\($0)") }, pageSize: 60), withheld: withheld)
        defer { window.isHidden = true }
        let shown = await settle { wall.debugPage.posts.count == 59 }
        #expect(shown, "one known before is never placed")
        window.layoutIfNeeded()
        let places = {
            Dictionary(uniqueKeysWithValues: wall.debugPage.posts.enumerated().map { index, post in
                (post.id, wall.debugLayout.layoutAttributesForItem(at: IndexPath(item: index, section: 0))?.frame)
            })
        }
        var before = places()
        let reach = wall.debugLayout.reach
        withheld.insert([PostID("7"), PostID("20")])
        let left = await settle { wall.debugPage.posts.count == 57 }
        #expect(left)
        window.layoutIfNeeded()
        before[PostID("7")] = nil
        before[PostID("20")] = nil
        #expect(places() == before)
        #expect(wall.debugLayout.reach == reach)
    }

    /// Back from the leading strip, a slow swipe included; its columns elsewhere.
    @Test func backIsTheStripsAndTheRestIsTheWalls() {
        let (wall, window) = open(Source([]))
        defer { window.isHidden = true }
        let pushed = SwipeContext(place: .pushed, back: .available(.native))
        #expect(NativePopGate.contentPopBegins(on: wall, at: CGPoint(x: 20, y: 400), context: pushed))
        #expect(!NativePopGate.contentPopBegins(on: wall, at: CGPoint(x: 120, y: 400), context: pushed))
        #expect(wall.leaving == .nativeBack)
    }
}
