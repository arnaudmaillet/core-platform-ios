import CoreModels
import CoreStorage
import FeedInterface
import MediaCore
import MediaCoreFixtures
@testable import PostSurfaces
import Testing
import UIKit
@testable import Feed

/// THE SHARP SETTLE (#3052, part B, the default; `-snap-sharp-settle-off`
/// gives UIKit's paging back): the page lands in
/// 0.15–0.2 s after the finger lifts, sooner for a faster flick, leaves the
/// finger at its own speed, and stops exactly on the page — the pager's own
/// settle, stepped frame by frame, instead of UIKit's paging spring and its
/// 150–250 ms tail. One page per swipe, as the drive's arithmetic decides.
@MainActor
struct SnapSharpSettleTests {
    private let page: CGFloat = 844

    // MARK: - The duration, from the release

    @Test func aFasterFlickLandsSooner() {
        let speeds: [CGFloat] = [0, 0.5, 1, 2, 3, 6]
        let durations = speeds.map { SnapSharpSettle.duration(velocity: $0, remaining: page / 2, page: page) }
        #expect(zip(durations, durations.dropFirst()).allSatisfy { $0 >= $1 }, "a faster flick was slower: \(durations)")
        #expect(durations.first! > durations.last!, "the speed changed nothing: \(durations)")
        #expect(SnapSharpSettle.duration(velocity: -3, remaining: page / 2, page: page) == durations[4],
                "a flick back was timed differently")
    }

    @Test func aFullPageLandsInAtMostTwoHundredMilliseconds() {
        for speed in stride(from: CGFloat(0), through: 8, by: 0.25) {
            let duration = SnapSharpSettle.duration(velocity: speed, remaining: page, page: page)
            #expect(duration <= 0.2 + 1e-9, "\(duration) s at \(speed) pt/ms")
            #expect(duration >= 0.15 - 1e-9, "\(duration) s at \(speed) pt/ms")
        }
    }

    @Test func aPageNearlyThereLandsSoonerThanOneAPageAway() {
        let near = SnapSharpSettle.duration(velocity: 1, remaining: page * 0.1, page: page)
        let far = SnapSharpSettle.duration(velocity: 1, remaining: page, page: page)
        #expect(near < far)
        #expect(near > 0.05, "a near page snapped: \(near)")
    }

    // MARK: - The curve: from the finger, no overshoot, no tail

    @Test(arguments: [CGFloat(0), 0.5, 1.5, 3, 12])
    func theCurveNeverPassesThePageAndEndsOnIt(_ speed: CGFloat) {
        let duration = SnapSharpSettle.duration(velocity: speed, remaining: 500, page: page)
        let curve = SnapSharpSettle.curve(velocity: speed, distance: 500, duration: duration)
        let values = (0...60).map { curve.value(at: CGFloat($0) / 60) }
        #expect(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 }, "the settle went back: \(values)")
        #expect(values.allSatisfy { $0 >= -1e-9 && $0 <= 1 + 1e-9 }, "the settle passed the page: \(values)")
        #expect(abs(values.last! - 1) < 1e-6)
    }

    /// The page leaves at the finger's speed: the curve's first slope is the
    /// release speed over the settle's average one.
    @Test func thePageLeavesAtTheFingersSpeed() {
        let duration = SnapSharpSettle.duration(velocity: 1.5, remaining: 500, page: page)
        let curve = SnapSharpSettle.curve(velocity: 1.5, distance: 500, duration: duration)
        let dt: CGFloat = 0.001
        let startSpeed = curve.value(at: dt) / dt * 500 / CGFloat(duration) / 1000
        #expect(abs(startSpeed - 1.5) < 0.1, "left at \(startSpeed) pt/ms, released at 1.5")
    }

    // MARK: - One page per swipe

    @Test func oneSwipeMovesOnePage() {
        // A hard flick from page 1 lands on page 2, never further.
        #expect(target(offset: page * 1.4, from: page, velocity: 9) == 2)
        // A flick with no travel still moves a page (#2855).
        #expect(target(offset: page, from: page, velocity: 4.5) == 2)
        #expect(target(offset: page, from: page, velocity: -4.5) == 0)
        // A short, slow drag settles home; a long one commits.
        #expect(target(offset: page * 1.1, from: page, velocity: 0.1) == 1)
        #expect(target(offset: page * 1.4, from: page, velocity: 0.1) == 2)
        // The finger turned back: home.
        #expect(target(offset: page * 1.3, from: page, velocity: -2) == 1)
        // Never before the first post, never past the ceiling.
        #expect(target(offset: 0, from: 0, velocity: -4) == 0)
        #expect(target(offset: page * 3, from: page * 3, velocity: 4, ceiling: 3) == 3)
    }

    /// A finger on a settle under way goes on from the page it was going to.
    @Test func aSwipeMidSettleGoesOnFromThePageTheSettleWentTo() {
        #expect(target(offset: page * 0.6, from: page * 0.6, velocity: 3, settlingTo: 1) == 2)
        #expect(target(offset: page * 0.6, from: page * 0.6, velocity: -3, settlingTo: 1) == 0)
    }

    private func target(
        offset: CGFloat, from start: CGFloat, velocity: CGFloat, settlingTo: Int? = nil, ceiling: Int = 9
    ) -> Int {
        SnapSharpSettle.targetPage(
            offset: offset, dragStart: start, velocity: velocity, settlingTo: settlingTo, page: page, ceiling: ceiling
        )
    }

    // MARK: - On the reader

    /// The default, with no argument: the reader installs its own settle.
    @Test func theReaderSettlesItsPagesByDefault() throws {
        let (feed, pager) = try reader(sharp: nil)
        #expect(SnapSharpSettle.isRequested())
        #expect(feed.sharpSettle != nil, "the reader pages with UIKit's spring by default")
        #expect(!pager.isPagingEnabled)
    }

    @Test func withUIKitsPagingThePagerPagesAsEver() throws {
        let (feed, pager) = try reader(sharp: false)
        #expect(pager.isPagingEnabled)
        #expect(feed.sharpSettle == nil)
        var proposed = CGPoint(x: 0, y: 0)
        feed.scrollViewWillBeginDragging(pager)
        feed.scrollViewWillEndDragging(pager, withVelocity: CGPoint(x: 0, y: 4.5), targetContentOffset: &proposed)
        #expect(proposed.y == pager.bounds.height, "UIKit's target was not the flick's page (#2855)")
    }

    /// The swipe the owner compares with TikTok: the finger lifts a third of
    /// the way, the page lands on its frame in at most 0.2 s, never passing
    /// it, and the landing is the deceleration's (the page becomes active).
    @Test func aReleaseLandsExactlyOnThePageWithinTwoHundredMilliseconds() throws {
        let (feed, pager) = try reader(sharp: true)
        let sharp = try #require(feed.sharpSettle)
        #expect(!pager.isPagingEnabled, "UIKit's paging spring still runs")
        let pageHeight = pager.bounds.height
        let shown = try swipe(feed, pager, sharp, to: pageHeight * 0.33, velocity: 1.2)
        #expect(zip(shown, shown.dropFirst()).allSatisfy { $0 <= $1 }, "the settle went back: \(shown)")
        #expect(shown.allSatisfy { $0 <= pageHeight }, "the settle passed the page: \(shown)")
        #expect(pager.contentOffset.y == pageHeight, "the page did not land on its frame")
        #expect(feed.settledPageIndex == 1, "the landing did not activate the page")
        #expect(!sharp.isRunning)
    }

    /// While it moves, the page is between two pages to every gate that asks
    /// (the dismissal's, the side list's, the lock), as under UIKit's spring.
    @Test func theSettleReadsAsADecelerationWhileItMoves() throws {
        let (feed, pager) = try reader(sharp: true)
        let sharp = try #require(feed.sharpSettle)
        try release(feed, pager, sharp, at: pager.bounds.height * 0.4, velocity: 2)
        let start = try #require(sharp.motion.startTime)
        sharp.motion.step(at: start + 0.05)
        #expect(pager.isDecelerating)
        #expect(SnapPagerScrollLock.isBetweenPages(pager))
        #expect(feed.settledPageIndex == 0, "the page was activated before it landed")
        sharp.motion.step(at: start + 1)
        #expect(!pager.isDecelerating)
    }

    /// A finger on the page mid-settle takes it where it shows; its flick
    /// goes on from the page the settle was going to.
    @Test func aFingerMidSettleTakesThePageAndGoesOnFromItsTarget() throws {
        let (feed, pager) = try reader(sharp: true)
        let sharp = try #require(feed.sharpSettle)
        let pageHeight = pager.bounds.height
        try release(feed, pager, sharp, at: pageHeight * 0.3, velocity: 2)
        let start = try #require(sharp.motion.startTime)
        sharp.motion.step(at: start + 0.06)
        let seized = pager.contentOffset.y

        feed.scrollViewWillBeginDragging(pager)
        #expect(!sharp.motion.isRunning, "the settle fought the finger")
        #expect(pager.contentOffset.y == seized, "the page jumped under the finger")
        var proposed = pager.contentOffset
        feed.scrollViewWillEndDragging(pager, withVelocity: CGPoint(x: 0, y: 3), targetContentOffset: &proposed)
        feed.scrollViewDidEndDragging(pager, willDecelerate: false)
        let restart = try #require(sharp.motion.startTime)
        sharp.motion.step(at: restart + 1)
        #expect(pager.contentOffset.y == 2 * pageHeight, "the second swipe did not count")
    }

    // MARK: - The reader

    private func model(_ id: String) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("a"), authorName: "A", metaText: "",
            avatarURL: nil, caption: "caption", mediaURL: URL(string: "https://example.test/\(id).jpg"),
            mediaKind: .image, thumbnailURL: nil, audioText: nil, likeCount: 0
        )
    }

    /// `sharp`: the settle or UIKit's paging, whatever the default; nil: the default.
    private func reader(sharp: Bool?) throws -> (SnapFeedViewController, UICollectionView) {
        let controller = SnapFeedViewController(
            viewModel: FeedViewModel(repository: MuteProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            makeCommentsPanelContent: nil,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: page)
        controller.seedProjection(["a", "b", "c", "d"].map(model))
        controller.view.layoutIfNeeded()
        controller.beginAppearanceTransition(true, animated: false)
        controller.endAppearanceTransition()
        let pager = try #require(controller.view.subviews.compactMap { $0 as? SnapFeedCollectionView }.first)
        if let sharp { pager.settleSharply(sharp) }
        pager.setContentOffset(.zero, animated: false)
        pager.layoutIfNeeded()
        controller.scrollViewDidEndDecelerating(pager)
        return (controller, pager)
    }

    /// A finger from page 0 to `offset`, let go at `velocity` (points per
    /// millisecond, UIKit's): the settle under way, stepped by the test.
    private func release(
        _ feed: SnapFeedViewController, _ pager: UICollectionView, _ sharp: SnapSharpSettle,
        at offset: CGFloat, velocity: CGFloat
    ) throws {
        sharp.motion.stepsItself = false
        feed.scrollViewWillBeginDragging(pager)
        pager.contentOffset.y = offset
        var proposed = CGPoint(x: 0, y: CGFloat(pager.bounds.height))
        feed.scrollViewWillEndDragging(pager, withVelocity: CGPoint(x: 0, y: velocity), targetContentOffset: &proposed)
        // UIKit rounds the offset to the pixel: held where it shows.
        #expect(proposed.y == pager.contentOffset.y, "UIKit was not held where the finger left the page")
        #expect(abs(proposed.y - offset) < 1)
        feed.scrollViewDidEndDragging(pager, willDecelerate: false)
        #expect(sharp.motion.isRunning, "nothing settles the page")
    }

    /// `release`, then every frame at 60 fps to the landing: the offsets shown.
    private func swipe(
        _ feed: SnapFeedViewController, _ pager: UICollectionView, _ sharp: SnapSharpSettle,
        to offset: CGFloat, velocity: CGFloat
    ) throws -> [CGFloat] {
        try release(feed, pager, sharp, at: offset, velocity: velocity)
        let start = try #require(sharp.motion.startTime)
        var shown: [CGFloat] = [pager.contentOffset.y]
        // 0.2 s is twelve frames: the settle must be over by then.
        for frame in 1...12 {
            sharp.motion.step(at: start + Double(frame) / 60)
            shown.append(pager.contentOffset.y)
        }
        return shown
    }
}

/// Vends nothing: these are about the pager.
private final class MuteProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        FeedEntry(
            post: Post(id: id, authorID: ProfileID("p"), caption: "", attachments: [], publishedAt: Date(timeIntervalSince1970: 0)),
            author: AuthorSummary(id: ProfileID("p"), handle: "ava", displayName: "Ava", avatarURL: nil),
            likeCount: 0
        )
    }
    func peekPost(_ id: PostID) -> FeedEntry? { nil }
}
