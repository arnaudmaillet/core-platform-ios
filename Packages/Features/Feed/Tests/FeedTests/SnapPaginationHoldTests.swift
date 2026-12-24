import CoreModels
import CoreStorage
import Foundation
import MediaCore
import MediaCoreFixtures
import PostSurfaces
import Testing
import TestSupport
import UIKit
@testable import Feed

/// The hold past the last loaded post (#2855, design doc § 5, the owner
/// 2026-12-11: "Avance seul si demandé"): the feed's ONE block. It holds at
/// the last loaded post while the next page loads, moves on by itself only
/// when the reader asked, offers an inline retry on a failure, and keeps
/// today's end on an exhausted source.
@MainActor
struct SnapPaginationHoldTests {
    typealias Hold = SnapPaginationHold

    // MARK: - The rule, pure

    @Test func onlyTheLastLoadedPostHoldsAndOnlyWhileTheNextPageLoads() {
        #expect(Hold.holds(index: 4, count: 5, pagination: .loading))
        #expect(!Hold.holds(index: 3, count: 5, pagination: .loading), "a post between loaded ones held")
        #expect(!Hold.holds(index: 4, count: 5, pagination: .idle))
        #expect(!Hold.holds(index: 4, count: 5, pagination: .failed), "a failure kept holding")
        #expect(!Hold.holds(index: 4, count: 5, pagination: .exhausted), "the end of the source held")
        #expect(!Hold.holds(index: 0, count: 0, pagination: .loading))
    }

    /// A flick toward the next post, or a pull past the last one by a
    /// quarter of a page, asks; a light touch does not.
    @Test func aReleaseTowardTheNextPostAsks() {
        let page = CGFloat(800)
        let lastTop = CGFloat(4) * page
        #expect(Hold.releaseAsksNext(index: 4, count: 5, offsetY: lastTop, velocityY: 1.2, page: page))
        #expect(Hold.releaseAsksNext(index: 4, count: 5, offsetY: lastTop + 250, velocityY: 0, page: page))
        #expect(!Hold.releaseAsksNext(index: 4, count: 5, offsetY: lastTop + 40, velocityY: 0, page: page))
        let flickBack = Hold.releaseAsksNext(index: 4, count: 5, offsetY: lastTop, velocityY: -1, page: page)
        #expect(!flickBack, "a flick back asked")
        let earlier = Hold.releaseAsksNext(index: 3, count: 5, offsetY: lastTop, velocityY: 2, page: page)
        #expect(!earlier, "between loaded posts")
    }

    /// ⚠️ ASKED, IT MOVES ON BY ITSELF when the page lands; unasked, it does
    /// not — the next post is simply there for the next swipe.
    @Test func itMovesOnByItselfOnlyWhenAsked() {
        var unasked = Hold()
        let answer1 = unasked.rendered(count: 8, settledIndex: 4, pagination: .idle)
        #expect(answer1 == nil)

        var asked = Hold()
        let answer2 = asked.ask(index: 4, count: 5, pagination: .loading)
        #expect(answer2)
        #expect(asked.wantsNext)
        let answer3 = asked.rendered(count: 5, settledIndex: 4, pagination: .loading)
        #expect(answer3 == nil, "moved before the page")
        let answer4 = asked.rendered(count: 8, settledIndex: 4, pagination: .idle)
        #expect(answer4 == 5)
        #expect(!asked.wantsNext, "the ask outlived its page")
    }

    /// A "next" is kept only while held, and forgotten when the reader
    /// settles elsewhere or the page lands while they are elsewhere.
    @Test func anAskIsKeptOnlyWhileHeldAndOnlyOnItsPost() {
        var hold = Hold()
        let answer5 = hold.ask(index: 4, count: 5, pagination: .idle)
        #expect(!answer5, "an ask with nothing loading was kept")
        let answer6 = hold.ask(index: 3, count: 5, pagination: .loading)
        #expect(!answer6)
        let answer7 = hold.ask(index: 4, count: 5, pagination: .loading)
        #expect(answer7)
        hold.settled(on: 3)
        #expect(!hold.wantsNext, "the reader went back, and the ask stayed")

        let answer8 = hold.ask(index: 4, count: 5, pagination: .loading)
        #expect(answer8)
        let answer9 = hold.rendered(count: 8, settledIndex: 3, pagination: .idle)
        #expect(answer9 == nil, "moved a reader who had left")
    }

    /// A failure or the source's end releases the hold; a page that brought
    /// nothing (asked again at once) keeps it.
    @Test func aFailureOrTheEndReleasesItAndAnEmptyPageDoesNot() {
        var failed = Hold()
        _ = failed.ask(index: 4, count: 5, pagination: .loading)
        #expect(failed.rendered(count: 5, settledIndex: 4, pagination: .failed) == nil)
        #expect(!failed.wantsNext)

        var ended = Hold()
        _ = ended.ask(index: 4, count: 5, pagination: .loading)
        _ = ended.rendered(count: 5, settledIndex: 4, pagination: .exhausted)
        #expect(!ended.wantsNext)

        var empty = Hold()
        _ = empty.ask(index: 4, count: 5, pagination: .loading)
        _ = empty.rendered(count: 5, settledIndex: 4, pagination: .idle)
        #expect(empty.wantsNext, "a page that brought nothing dropped the ask")
    }

    /// The loader while held (pulled or asked), the retry on a failure, and
    /// nothing anywhere else.
    @Test func theFootIsTheLoaderWhileHeldAndTheRetryOnAFailure() {
        #expect(Hold.foot(index: 4, count: 5, pagination: .loading, pulling: true, asked: false) == .loader)
        #expect(Hold.foot(index: 4, count: 5, pagination: .loading, pulling: false, asked: true) == .loader)
        #expect(Hold.foot(index: 4, count: 5, pagination: .loading, pulling: false, asked: false) == .nothing)
        #expect(Hold.foot(index: 4, count: 5, pagination: .failed, pulling: false, asked: false) == .retry)
        #expect(Hold.foot(index: 3, count: 5, pagination: .failed, pulling: false, asked: false) == .nothing)
        #expect(Hold.foot(index: 4, count: 5, pagination: .exhausted, pulling: true, asked: false) == .nothing)
    }

    // MARK: - The view model's pagination

    @Test func thePaginationGoesLoadingFailedAndOnToItsEnd() async {
        let source = GatedPages()
        let viewModel = Self.viewModel(source)
        var renders: [FeedViewModel.RenderState] = []
        viewModel.onStateChange = { renders.append($0) }
        viewModel.viewDidLoad()
        #expect(await settle { viewModel.pagination == .idle && renders.last?.items.count == 3 })

        viewModel.askNextPage(near: 2)
        #expect(viewModel.pagination == .loading)
        #expect(await settle { source.isWaiting })
        source.open(failing: true)
        #expect(await settle { viewModel.pagination == .failed }, "a failed page read \(viewModel.pagination)")
        #expect(renders.last?.pagination == .failed, "the render did not carry the failure")

        viewModel.askNextPage(near: 2)
        #expect(viewModel.pagination == .loading, "the retry asked nothing")
        #expect(await settle { source.isWaiting })
        source.open(failing: false)
        #expect(await settle { renders.last?.items.count == 6 })
        #expect(viewModel.pagination == .exhausted)
        #expect(renders.last?.pagination == .exhausted)
    }

    // MARK: - The screen

    private static func viewModel(_ source: GatedPages) -> FeedViewModel {
        FeedViewModel(repository: source, unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()))
    }

    private func feed(_ source: GatedPages) async -> SnapFeedViewController? {
        let controller = SnapFeedViewController(
            viewModel: Self.viewModel(source),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            makeCommentsPanelContent: nil,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        // The first layout with a width is what starts the load (once).
        controller.view.layoutIfNeeded()
        controller.beginAppearanceTransition(true, animated: false)
        controller.endAppearanceTransition()
        guard await settle(until: { controller.debugPageCount == 3 }) else { return nil }
        controller.view.layoutIfNeeded()
        return controller
    }

    private func settleOnLast(_ feed: SnapFeedViewController) throws -> UICollectionView {
        let pager = try #require(feed.view.subviews.compactMap { $0 as? UICollectionView }.first)
        pager.setContentOffset(CGPoint(x: 0, y: pager.bounds.height * 2), animated: false)
        pager.layoutIfNeeded()
        feed.scrollViewDidEndDecelerating(pager)
        return pager
    }

    /// ⚠️ A FLICK INTO THE HOLD ASKS, THE LOADER SHOWS, AND THE LANDING MOVES
    /// THE FEED ON — by itself, because it was asked.
    @Test func aFlickIntoTheHoldMovesOnWhenThePageLands() async throws {
        let source = GatedPages()
        let feed = try #require(await feed(source))
        let pager = try settleOnLast(feed)
        #expect(await settle { source.isWaiting }, "the settle on the last post asked no page")
        #expect(feed.debugReachableCeiling() == 2, "the feed reached past what is loaded")

        var target = CGPoint(x: 0, y: pager.bounds.height * 3)
        feed.scrollViewWillEndDragging(pager, withVelocity: CGPoint(x: 0, y: 2), targetContentOffset: &target)
        #expect(target.y == pager.bounds.height * 2, "the release went past the last loaded post")
        #expect(feed.pageLoaders.hold.wantsNext, "the flick into the hold was not kept")
        #expect(feed.pageLoaders.debugFoot == .loader, "the held feed shows no loader")

        source.open(failing: false)
        #expect(await settle { feed.debugPageCount == 6 })
        #expect(await settle { !feed.pageLoaders.hold.wantsNext })
        #expect(feed.pageLoaders.debugMovedOnTo == 3, "the asked feed did not move on")
    }

    /// Unasked, the landing moves nothing.
    @Test func unaskedTheLandingMovesNothing() async throws {
        let source = GatedPages()
        let feed = try #require(await feed(source))
        _ = try settleOnLast(feed)
        #expect(await settle { source.isWaiting })

        source.open(failing: false)
        #expect(await settle { feed.debugPageCount == 6 })
        #expect(feed.pageLoaders.debugMovedOnTo == nil, "the feed moved on by itself unasked")
        #expect(feed.debugReachableCeiling() == 5, "the next post is not reachable")
    }

    /// A failure releases the hold and offers the retry, which asks again.
    @Test func aFailureOffersTheRetryInPlaceOfTheLoader() async throws {
        let source = GatedPages()
        let feed = try #require(await feed(source))
        _ = try settleOnLast(feed)
        #expect(await settle { source.isWaiting })
        #expect(feed.pageLoaders.askNext(), "VoiceOver's next was not the hold's")

        source.open(failing: true)
        #expect(await settle { feed.pageLoaders.debugFoot == .retry }, "no retry after a failure")
        #expect(!feed.pageLoaders.hold.wantsNext, "a failure kept the ask")

        feed.pageLoaders.retryNextPage()
        #expect(feed.viewModel.pagination == .loading)
        #expect(feed.pageLoaders.debugFoot == .nothing, "the retry stayed up while loading")
    }

    /// VoiceOver forward past the last loaded post is the hold's (#3146): it
    /// waits for the next page and moves to its first post when it lands.
    @Test(arguments: [UIAccessibilityScrollDirection.down, .next])
    func voiceOversForwardPastTheEndWaitsAndMovesOn(_ forward: UIAccessibilityScrollDirection) async throws {
        let source = GatedPages()
        let feed = try #require(await feed(source))
        let settled = try settleOnLast(feed)
        let pager = try #require(settled as? SnapFeedCollectionView)
        #expect(await settle { source.isWaiting })

        #expect(pager.accessibilityScroll(forward), "VoiceOver's next past the end was not taken")
        #expect(feed.pageLoaders.hold.wantsNext, "VoiceOver's next past the end was not held")
        source.open(failing: false)
        #expect(await settle { feed.pageLoaders.debugMovedOnTo == 3 }, "the asked feed did not move on")
    }

    /// Backward on the last loaded post is left to the scroll view, which goes
    /// to the previous post, and asks for nothing.
    @Test(arguments: [UIAccessibilityScrollDirection.up, .previous])
    func voiceOversBackwardIsTheScrollViews(_ backward: UIAccessibilityScrollDirection) async throws {
        let source = GatedPages()
        let feed = try #require(await feed(source))
        let settled = try settleOnLast(feed)
        let pager = try #require(settled as? SnapFeedCollectionView)
        #expect(await settle { source.isWaiting })
        let answers = try #require(pager.scrollsPastEnd)

        #expect(answers(backward) == nil, "VoiceOver's previous was taken")
        #expect(!feed.pageLoaders.hold.wantsNext, "going back asked for the next post")
        #expect(feed.pageLoaders.debugFoot == .nothing, "going back shows the loader")
    }
}

/// Three photo posts with a cursor; the next three wait for the test.
private final class GatedPages: FeedProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var gate: CheckedContinuation<Bool, Never>?

    var isWaiting: Bool { lock.withLock { gate != nil } }
    /// Ids of this source only: the suites run side by side, and a post id
    /// another test's feed has seen is not a new post.
    private let prefix = UUID().uuidString.prefix(8)

    /// Lets the waiting page answer: its posts, or a failure.
    func open(failing: Bool) {
        let waiting = lock.withLock {
            let held = gate
            gate = nil
            return held
        }
        waiting?.resume(returning: failing)
    }

    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage {
        FeedPage(entries: (0..<3).map(entry), nextPageToken: "next", isCold: false)
    }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        let fails = await withCheckedContinuation { continuation in
            lock.withLock { gate = continuation }
        }
        if fails { throw URLError(.notConnectedToInternet) }
        return FeedPage(entries: (3..<6).map(entry), nextPageToken: nil, isCold: false, isEndOfSource: true)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        entry(Int(id.rawValue.split(separator: "-").last ?? "") ?? 0)
    }

    func entry(_ index: Int) -> FeedEntry {
        let id = PostID("\(prefix)-\(index)")
        return FeedEntry(
            post: Post(
                id: id, authorID: ProfileID("a"), caption: "post \(index)",
                attachments: [MediaAttachment(
                    url: URL(string: "mock://photo/\(index)"), thumbnailURL: URL(string: "mock://poster/\(index)"),
                    mimeType: "image/jpeg", pixelWidth: 1080, pixelHeight: 1350
                )],
                publishedAt: Date(timeIntervalSince1970: 0)
            ),
            author: AuthorSummary(id: ProfileID("a"), handle: "ava", displayName: "Ava", avatarURL: nil),
            likeCount: 0
        )
    }
}
