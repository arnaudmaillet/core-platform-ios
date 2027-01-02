import CoreModels
import CoreStorage
import FeedInterface
import MediaCore
import MediaCoreFixtures
@testable import PostSurfaces
import Testing
import UIKit
@testable import Feed

/// ONE SETTLE FOR EVERY PAGE OF THE READER (#3141): a burst as the finger
/// lifts, then a brake, timed in one place (`SnapPageTiming`) for a media page
/// and a text page alike.
///
/// ⚠️ A SECOND DURATION CANNOT COME BACK BY A CALLER: `SnapPagerSettle.run`
/// takes a release, never a duration, and `theTwoPathsShowTheSameFrames`
/// compares what the two movers put on screen.
@MainActor
struct SnapPageTimingTests {
    private let page: CGFloat = 844

    /// The distance covered at each 1/60 s of `timing`, `distance` in all.
    private func frames(_ timing: SnapPageTiming, distance: CGFloat) -> [CGFloat] {
        let count = Int((timing.duration * 60).rounded(.up))
        let shown = (0...count).map { frame -> CGFloat in
            let progress = CGFloat(Double(frame) / 60 / timing.duration)
            return timing.curve.value(at: progress) * distance
        }
        return zip(shown, shown.dropFirst()).map { $1 - $0 }
    }

    // MARK: - The curve

    @Test(arguments: [0, 0.2, 1, 1.5, 3, 6, 12] as [CGFloat], [2, 40, 300, 700, 844] as [CGFloat])
    func theBurstOnlyGoesForwardAndEndsExactlyOnThePage(_ speed: CGFloat, distance: CGFloat) {
        let curve = SnapPageTiming.burst(velocity: speed, distance: distance).curve
        let values = (0...240).map { curve.value(at: CGFloat($0) / 240) }
        #expect(values.first == 0)
        #expect(values.last == 1, "the page does not end on its place")
        #expect(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 }, "the page went back: \(values)")
        #expect(values.allSatisfy { $0 <= 1 }, "the page passed its place: \(values)")
        #expect(curve.value(at: 1.7) == 1 && curve.value(at: -0.1) == 0, "a late frame left the page")
    }

    /// The page leaves at the finger's speed at least — a fast finger close to
    /// the page included, which the duration alone would have slowed.
    @Test(arguments: [0.2, 1, 1.5, 3, 6, 12] as [CGFloat], [40, 300, 700, 844] as [CGFloat])
    func thePageNeverLeavesSlowerThanTheFinger(_ speed: CGFloat, distance: CGFloat) {
        let timing = SnapPageTiming.burst(velocity: speed, distance: distance)
        let moment: CGFloat = 1e-5
        let left = timing.curve.value(at: moment) / moment * distance / CGFloat(timing.duration) / 1000
        #expect(left >= speed * 0.999, "left at \(left) pt/ms, let go at \(speed)")
        #expect(left <= speed * 1.05, "thrown at \(left) pt/ms, let go at \(speed)")
    }

    /// The owner's target, read on TikTok: half the way in about 50 ms, all of
    /// it in about 170 ms, the fastest frame the second or the third, then
    /// each about a third shorter than the one before.
    @Test func aNormalFlickBurstsThenBrakes() throws {
        let timing = SnapPageTiming.burst(velocity: 1.5, distance: 600)
        #expect(abs(timing.duration - 0.17) < 0.005, "\(timing.duration) s")
        let half = timing.curve.value(at: CGFloat(0.05 / timing.duration))
        #expect(abs(half - 0.5) < 0.05, "\(half) of the way at 50 ms")

        let moved = frames(timing, distance: 600)
        let fastest = try #require(moved.indices.max { moved[$0] < moved[$1] })
        #expect((1...2).contains(fastest), "the fastest frame is the \(fastest + 1)th: \(moved)")
        // From two frames after the fastest to the last whole one.
        let braking = moved[(fastest + 2)..<(moved.count - 1)]
        for (before, after) in zip(braking, braking.dropFirst()) {
            #expect((0.6...0.8).contains(after / before), "\(before) then \(after): \(moved)")
        }
        // No tail: a frame before the end, there is still something to cover.
        #expect(600 * (1 - timing.curve.value(at: CGFloat(1 - 1 / 60 / timing.duration))) > 5, "a tail: \(moved)")
    }

    @Test func aFasterFlickLandsSooner() {
        let durations = ([0, 0.5, 1, 2, 4, 8] as [CGFloat]).map {
            SnapPageTiming.burst(velocity: $0, distance: page).duration
        }
        #expect(zip(durations, durations.dropFirst()).allSatisfy { $0 > $1 }, "\(durations)")
        #expect(durations.allSatisfy { $0 >= 0.15 && $0 <= 0.26 }, "\(durations)")
    }

    // MARK: - A gentle release

    /// ⚠️ NOT THROWN: a page let go almost still moves well under what a flick
    /// gives it, near its place or a page away, and over a longer time.
    @Test(arguments: [60, 150, 400, 700] as [CGFloat])
    func aGentleReleaseStaysGentle(_ distance: CGFloat) throws {
        let gentle = SnapPageTiming.burst(velocity: 0.1, distance: distance)
        let flick = SnapPageTiming.burst(velocity: 3, distance: distance)
        let slow = try #require(frames(gentle, distance: distance).max())
        #expect(try slow < 0.75 * #require(frames(flick, distance: distance).max()), "thrown at the page")
        // Its fastest frame covers under a sixth of the way.
        #expect(slow < distance * 0.16, "\(slow) pt in one frame of \(distance)")
        #expect(gentle.duration > 0.24)
    }

    /// Let go toward the other side, short of a page change: home, from rest.
    @Test func aReleaseAwayFromThePageCountsAsRest() {
        let away = SnapPageTiming.settle(.finger(velocity: -0.4), from: 500, to: 844)
        #expect(abs(away.duration - SnapPageTiming.gentlestDuration) < 1e-9)
    }

    /// The previous page as the next one, and the display asked for 120 Hz.
    @Test func aFlickBackIsTimedAsAFlickForward() {
        let next = SnapPageTiming.settle(.finger(velocity: 1.5), from: 1000, to: 1600)
        let previous = SnapPageTiming.settle(.finger(velocity: -1.5), from: 1000, to: 400)
        #expect(next.duration == previous.duration)
        #expect(frames(next, distance: 1) == frames(previous, distance: 1))
        #expect(next.frameRate?.preferred == 120)
    }

    @Test func aTurnUnderReduceMotionKeepsItsOwnSettle() {
        let turn = SnapPageTiming.settle(.reducedTurn, from: 0, to: 844)
        #expect(turn.duration == 0.25 && turn.frameRate == nil)
        #expect(abs(turn.curve.value(at: 0.5) - 0.5) < 0.001, "it bursts under Reduce Motion")
    }

    // MARK: - On the reader

    /// ⚠️ THE TWO PATHS: the same release, a third of the page at 1.2 pt/ms,
    /// taken by the pager and by a text page's drive: the same offset on every
    /// frame, and both land in the same turn.
    @Test func theTwoPathsShowTheSameFrames() throws {
        let media = try mediaSwipe()
        let text = try textSwipe()
        let pagerFrames = offsets(of: media.pager, media.motion)
        #expect(pagerFrames.last == media.pager.bounds.height)
        #expect(pagerFrames == offsets(of: text.pager, text.motion), "a text and a media page settled differently")
        #expect(!text.motion.isRunning && text.feed.settledPageIndex == 1, "the drive did not land")
    }

    /// ⚠️ THE LAST FRAME FIRST (#3052, the owner 2027-01-02): the page is on its
    /// place before anything its landing starts, and is told of it once.
    @Test func thePageIsShownLandedBeforeItsLandingRuns() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        let pager = UIScrollView(frame: window.bounds)
        pager.contentSize = CGSize(width: 300, height: 1800)
        window.addSubview(pager)
        let settle = SnapPagerSettle()
        var landings: [Bool] = []
        settle.run(pager, to: 600, release: .finger(velocity: 2)) { landings.append($0) }
        settle.step(at: try #require(settle.startTime) + 1)
        #expect(pager.contentOffset.y == 600 && landings.isEmpty && settle.isRunning)
        for _ in 0..<100 where landings.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(landings == [true] && !settle.isRunning)
        // Taken before that frame is out: it has landed all the same, at once.
        settle.run(pager, to: 1200, release: .finger(velocity: 2)) { landings.append($0) }
        settle.step(at: try #require(settle.startTime) + 1)
        settle.stop()
        #expect(landings == [true, true] && !settle.isRunning)
        for _ in 0..<5 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(landings == [true, true], "told twice")
    }

    /// A finger back on a text page mid-burst takes it where it shows, and
    /// its flick goes on from the page the settle was going to (#2855).
    @Test func aSecondSwipeMidBurstCounts() throws {
        let (feed, pager, motion) = try textSwipe()
        motion.step(at: try #require(motion.startTime) + 0.05)
        let seized = pager.contentOffset.y
        feed.pagerDrive.drivePageSwipe(.began, translation: 0, velocity: 0)
        #expect(pager.contentOffset.y == seized && !motion.isRunning, "the burst fought the finger")
        feed.pagerDrive.drivePageSwipe(.ended, translation: -20, velocity: -2000)
        motion.step(at: try #require(motion.startTime) + 1)
        #expect(pager.contentOffset.y == 2 * pager.bounds.height, "the second swipe did not count")
        withExtendedLifetime(feed) {}
    }

    /// The offsets shown at each 1/60 s for 0.2 s after the release.
    private func offsets(of pager: UIScrollView, _ motion: SnapPagerSettle) -> [CGFloat] {
        guard let start = motion.startTime else { return [] }
        return [pager.contentOffset.y] + (1...12).map { frame in
            motion.step(at: start + Double(frame) / 60)
            return pager.contentOffset.y
        }
    }

    private typealias Swipe = (feed: SnapFeedViewController, pager: SnapFeedCollectionView, motion: SnapPagerSettle)

    private func mediaSwipe() throws -> Swipe {
        let (feed, pager) = try reader(media: true)
        let motion = try #require(feed.sharpSettle).motion
        motion.stepsItself = false
        feed.scrollViewWillBeginDragging(pager)
        pager.contentOffset.y = page / 4
        var proposed = pager.contentOffset
        feed.scrollViewWillEndDragging(pager, withVelocity: CGPoint(x: 0, y: 1.2), targetContentOffset: &proposed)
        feed.scrollViewDidEndDragging(pager, willDecelerate: false)
        return (feed, pager, motion)
    }

    private func textSwipe() throws -> Swipe {
        let (feed, pager) = try reader(media: false)
        try #require(feed.commentsEngagedID == PostID("a"), "the premise: the text page is engaged")
        let motion = feed.pagerDrive.settleMotion
        motion.stepsItself = false
        feed.pagerDrive.drivePageSwipe(.began, translation: 0, velocity: 0)
        feed.pagerDrive.drivePageSwipe(.changed, translation: -page / 4, velocity: -1200)
        feed.pagerDrive.drivePageSwipe(.ended, translation: -page / 4, velocity: -1200)
        return (feed, pager, motion)
    }

    /// Four posts of one kind, the first one settled; a text page's panels
    /// are built at once (the staging's turns are the test's).
    private func reader(media: Bool) throws -> (SnapFeedViewController, SnapFeedCollectionView) {
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(
                repository: MuteProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())
            ),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            makeCommentsPanelContent: { _ in UIViewController() },
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        var turns: [@MainActor () -> Void] = []
        feed.debugPanelStaging.schedule = { turns.append($0) }
        feed.debugPanelStaging.isQuiet = { true }
        feed.loadViewIfNeeded()
        feed.view.frame = CGRect(x: 0, y: 0, width: 390, height: page)
        feed.seedProjection(["a", "b", "c", "d"].map { id in
            FeedItemDisplayModel(
                id: PostID(id), authorID: ProfileID("a"), authorName: "A", metaText: "", avatarURL: nil,
                caption: "caption", mediaURL: media ? URL(string: "https://example.test/\(id).jpg") : nil,
                mediaKind: .image, thumbnailURL: nil, audioText: nil, likeCount: 0
            )
        })
        feed.view.layoutIfNeeded()
        feed.beginAppearanceTransition(true, animated: false)
        feed.endAppearanceTransition()
        let pager = try #require(feed.view.subviews.compactMap { $0 as? SnapFeedCollectionView }.first)
        feed.debugWillDisplayCell(at: 0)
        pager.setContentOffset(.zero, animated: false)
        pager.layoutIfNeeded()
        feed.scrollViewDidEndDecelerating(pager)
        for _ in 0..<50 where !turns.isEmpty { turns.removeFirst()() }
        return (feed, pager)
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
            post: Post(
                id: id, authorID: ProfileID("p"), caption: "", attachments: [],
                publishedAt: Date(timeIntervalSince1970: 0)
            ),
            author: AuthorSummary(id: ProfileID("p"), handle: "ava", displayName: "Ava", avatarURL: nil),
            likeCount: 0
        )
    }
    func peekPost(_ id: PostID) -> FeedEntry? { nil }
}
