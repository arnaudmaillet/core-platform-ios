import CoreModels
import CoreNavigation
import CoreStorage
import FeedInterface
import MediaCore
import MediaCoreFixtures
import PostGrid
import PostSurfaces
import Testing
import Transitions
import UIKit
@testable import Feed

/// THE PRESENTATION A POST WITH NOTHING TO FLY GETS.
///
/// A text-only post has no media surface, so there is no hero at either end of
/// a flight and the honest presentation is a plain push. The defect these tests
/// exist to prevent is what "plain" quietly came to mean on one of the two
/// paths that reach it: a push that inherited the snap feed's claim on its own
/// dismissal (`zoomOwnsInteractiveDismissal` defaults to true, which tells
/// `NativePopPolicy` to refuse the stack's native edge pop) and then attached
/// nothing to honour it. The result renders perfectly and answers no horizontal
/// drag anywhere — a screen whose only way out is the back chevron.
///
/// ⚠️ Every assertion here is about the state left behind by the push, not
/// about pixels, and that is deliberate: the failure is invisible to a
/// screenshot and only a finger — or this — can tell the two apart.
@MainActor
struct PlainPushDismissalTests {

    // MARK: - The defect

    /// The claim and the gesture are ONE act. Asserting only the first would
    /// have passed against the broken build.
    @Test func aPostWithNothingToFlyIsPushedWithADismissalOfItsOwn() {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("t1")], from: stack.presenter, origin: origin(hasHero: false)
        )

        let pushed = try? #require(stack.nav.viewControllers.last)
        #expect(pushed !== stack.presenter, "a post with no hero was not pushed at all")

        // Half one: it still claims the dismissal, because it is about to drive
        // one. This is what makes the second half load-bearing rather than
        // decorative.
        let destination = pushed as? any ZoomTransitionDestination
        #expect(destination?.zoomOwnsInteractiveDismissal == true)
        #expect(
            NativePopPolicy.shouldBegin(
                isAtRoot: false,
                isTransitioning: false,
                hidesBackButton: false,
                ownsInteractiveDismissal: destination?.zoomOwnsInteractiveDismissal,
                hasCustomLeadingItem: true,
                leadingItemsSupplementBackButton: false
            ) == false,
            "the native edge pop is refused — so something else MUST be driving"
        )

        // Half two: and something is. Both the recognizer on the surface and
        // the stack's delegate, since a pan with nobody vending an interaction
        // controller pops instantly instead of following the finger.
        let pans = pushed?.view.gestureRecognizers?.filter { $0 is UIPanGestureRecognizer } ?? []
        #expect(!pans.isEmpty, "claimed the dismissal and attached no gesture to honour it")
        #expect(stack.nav.leasedDelegate is InteractiveSlideDismissal,
                "nothing would vend the interaction controller the pan drives")
    }

    /// The dismissal has to outlive the push. It is retained by nothing the
    /// stack holds strongly — a navigation delegate is weak and a gesture
    /// recognizer does not own its target — so a builder that forgot to retain
    /// it would leave a pan whose target is gone, which looks exactly like the
    /// defect above.
    @Test func theDismissalSurvivesTheStackForgettingIt() {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("t1")], from: stack.presenter, origin: origin(hasHero: false)
        )
        // The swipe chain (#1473, #1525) and the side list's edge pulls
        // (#1580) are not the dismissal's.
        let pan = stack.nav.viewControllers.last?.view.gestureRecognizers?
            .compactMap { $0 as? UIPanGestureRecognizer }
            .first { !($0.delegate is SwipeStageArbiter) && !($0.delegate is SnapSideListEdgePull) }

        #expect(pan?.delegate != nil, "the dismissal was released before the first touch")
        #expect(pan?.delegate === (stack.nav.leasedDelegate as? InteractiveSlideDismissal))
    }

    /// The feed owns the whole screen either way it is arrived at.
    @Test func thePlainPushHidesTheTabBar() {
        let stack = Stack()
        #expect(stack.tabs.isTabBarHidden == false, "precondition")

        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("t1")], from: stack.presenter, origin: origin(hasHero: false)
        )

        #expect(stack.tabs.isTabBarHidden, "the bar was left standing over the post")
    }

    /// The opener is showing these posts already, so the destination must not
    /// go dark waiting for its own fetch. Asserted on BOTH presentations: the
    /// flight used to hide the omission by covering the destination with a card
    /// carrying the tile's own pixels.
    @Test(arguments: [true, false])
    func theDestinationArrivesWithItsPageAlreadyRendered(hasHero: Bool) {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("t1")], from: stack.presenter, origin: origin(hasHero: hasHero)
        )

        let destination = stack.nav.viewControllers.last as? any ZoomTransitionDestination
        #expect(destination?.zoomDestinationContentIsReady == true,
                "pushed with nothing to draw until the fetch returns")
    }

    /// An origin that carries no projection still opens — degraded to the slow
    /// hydration, never broken. The seam must not require the seed.
    @Test func anOriginWithNoProjectionStillOpens() {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("t1")],
            from: stack.presenter,
            origin: origin(hasHero: false, stream: [])
        )

        #expect(stack.nav.viewControllers.count == 2)
        #expect(stack.nav.leasedDelegate is InteractiveSlideDismissal)
    }

    // MARK: - The control

    /// A post that DOES have media still flies, and the flight still owns the
    /// stack. Without this, "always push plainly" would pass every test above.
    @Test func aPostWithMediaStillFlies() {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("m1")], from: stack.presenter, origin: origin(hasHero: true)
        )
        // The push hides the dock once its first frame is committed (#2126).
        RunLoopTurn.runPendingNow()

        #expect(stack.nav.leasedDelegate is ZoomTransitionController,
                "a flyable post lost its flight")
        #expect(stack.tabs.isTabBarHidden)
    }

    /// A post opened alone with a flight — a conversation's shared post
    /// (#2721) — is its whole source: one page, and it is the end, so a
    /// vertical swipe there never moves to another post (it closes, #761).
    @Test func aPostFlownAloneIsItsWholeSource() async throws {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("m1")], from: stack.presenter, origin: origin(hasHero: true)
        )
        RunLoopTurn.runPendingNow()
        let feed = try #require(stack.nav.topViewController as? SnapFeedViewController)
        feed.loadViewIfNeeded()
        #expect(feed.orderedIDs == [PostID("m1")], "no feed before or after it")
        for _ in 0..<300 where !feed.isAtEndOfSource { try await Task.sleep(for: .milliseconds(10)) }
        #expect(feed.isAtEndOfSource, """
            loading next: \(feed.viewModel.isLoadingNextPage), settled: \(feed.settledPageIndex), \
            ids: \(feed.orderedIDs)
            """)
    }

    // MARK: - The generic route

    /// The feed reached by `AppRoute.postStream` has no origin to fly from and
    /// no screen-specific object to hang a gesture on, so it must DISCLAIM the
    /// dismissal rather than inherit the claim — otherwise it refuses the only
    /// gesture it has left.
    @Test func aPlainlyBuiltFeedDisclaimsTheDismissalItCannotProvide() {
        let feed = makeBuilder().makeSnapFeedViewController(
            postIDs: [PostID("p1")], ownsInteractiveDismissal: false
        ) as? any ZoomTransitionDestination

        #expect(feed?.zoomOwnsInteractiveDismissal == false)
        #expect(
            NativePopPolicy.shouldBegin(
                isAtRoot: false,
                isTransitioning: false,
                hidesBackButton: false,
                ownsInteractiveDismissal: feed?.zoomOwnsInteractiveDismissal,
                hasCustomLeadingItem: true,
                leadingItemsSupplementBackButton: false
            ),
            "disclaiming has to actually hand the pop back to the platform"
        )
    }

    /// ⚠️ A screen that owns its dismissal DISABLES the stack's edge recognizer
    /// while it is up, rather than relying on the policy refusing it.
    ///
    /// Refusing is not disabling, and the difference is a whole gesture. The
    /// policy already answered "no" for this screen, so the native pop never
    /// popped — but a refused `UIScreenEdgePanGestureRecognizer` is still armed
    /// and takes the touches in the leading strip while it decides, so the
    /// screen's OWN grab was never consulted there. Measured with `-grab-log`: a
    /// drag from x=12 produced no begin decision at all while the same drag at
    /// x=200 produced one — on a post with a carousel and on one without, which
    /// is how the carousel was cleared of a bug it never had.
    ///
    /// Restored on the way out rather than forced back to `true`: the stack's
    /// gesture is not ours, and whatever pushed us may have had its own opinion.
    @Test func aFeedThatOwnsItsDismissalDisablesTheStacksEdgeGesture() {
        let feed = makeBuilder().makeSnapFeedViewController(postIDs: [PostID("p1")])
        let nav = UINavigationController(rootViewController: UIViewController())
        nav.pushViewController(feed, animated: false)
        let pop = nav.interactivePopGestureRecognizer
        pop?.isEnabled = true

        feed.beginAppearanceTransition(true, animated: false)
        feed.endAppearanceTransition()
        #expect(pop?.isEnabled == false)

        feed.beginAppearanceTransition(false, animated: false)
        feed.endAppearanceTransition()
        #expect(pop?.isEnabled == true)
    }

    /// And the unqualified spelling still means what every existing caller
    /// meant by it, so nothing that pairs a flight with this factory silently
    /// starts racing the edge pop.
    @Test func theUnqualifiedFactoryStillClaimsTheDismissal() {
        let feed = makeBuilder().makeSnapFeedViewController(postIDs: [PostID("p1")])
        #expect((feed as? any ZoomTransitionDestination)?.zoomOwnsInteractiveDismissal == true)
    }

    // MARK: - The origin-less caller (Maps text pins)

    /// A caller with NO origin to describe reaches the same presentation with
    /// the same guarantees. This is the seam a Maps text pin uses: it knows post
    /// ids and nothing else, so it cannot fill in a `SnapFeedHeroOrigin`, and
    /// the alternative — its own `pushViewController` — is precisely the
    /// unswipeable screen this suite exists for.
    @Test func anOriginLessPushGetsTheSameDismissal() {
        let stack = Stack()
        stack.builder.pushSnapFeed(postIDs: [PostID("t1")], from: stack.presenter)

        let pushed = try? #require(stack.nav.viewControllers.last)
        #expect(pushed !== stack.presenter, "nothing was pushed")

        // Both halves, exactly as above: the claim AND the gesture honouring it.
        #expect((pushed as? any ZoomTransitionDestination)?.zoomOwnsInteractiveDismissal == true)
        let pans = pushed?.view.gestureRecognizers?.filter { $0 is UIPanGestureRecognizer } ?? []
        #expect(!pans.isEmpty, "claimed the dismissal and attached no gesture to honour it")
        #expect(stack.nav.leasedDelegate is InteractiveSlideDismissal,
                "nothing would vend the interaction controller the pan drives")
    }

    /// And it is a PLAIN push: no flight owns the stack, which is the whole
    /// point of the caller choosing this method over `presentSnapFeedHero`.
    @Test func anOriginLessPushDoesNotFly() {
        let stack = Stack()
        stack.builder.pushSnapFeed(postIDs: [PostID("t1")], from: stack.presenter)
        #expect(!(stack.nav.leasedDelegate is ZoomTransitionController))
    }

    /// ⚠️ A NATIVE PUSH CLOSES WITH THE NATIVE POP (#2015, the owner: a
    /// screen closes the way it opened): whatever page is on screen at the
    /// close — a photograph's `.hero` page included — no flight takes the
    /// pop, and no window either.
    @Test func anOriginLessPushNeverHandsItsPopToAFlight() throws {
        let stack = Stack()
        stack.builder.pushSnapFeed(postIDs: [PostID("t1")], from: stack.presenter)
        let slide = try #require(stack.nav.leasedDelegate as? InteractiveSlideDismissal)
        #expect(slide.heroLandingAcceptsHero?() == false, "a hero page could take this push's close")
        #expect(slide.revealGeometry == nil, "a plain push closes as a window")
        #expect(!slide.revealPresents)
        // Its vertical closes are pulls, released into that same pop (#2045,
        // #2046) — never a page sliding up or down over what is beneath.
        #expect(slide.closesByPull, "a plain push's vertical close still slides")
    }

    // MARK: - List rows (#2243, #2290)

    /// ⚠️ A LIST ROW OF WORDS OPENS WITH THE NATIVE PUSH (#2243), though it
    /// hands over a window: no reveal, and the native push's close — never a
    /// flight for a photograph paged onto, never a window, its vertical
    /// closes pulls.
    @Test func aListTextRowOpensWithTheNativePushAndClosesWithItsPop() throws {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("t1")], from: stack.presenter,
            origin: origin(hasHero: false, textReveal: rowWindow(), opensWithNativePush: true)
        )
        let slide = try #require(stack.nav.leasedDelegate as? InteractiveSlideDismissal)
        #expect(!slide.revealPresents, "a list row opened as a window")
        #expect(slide.revealGeometry == nil, "a list row's push closes as a window")
        #expect(slide.heroLandingAcceptsHero?() == false, "a photograph paged onto could take the close")
        #expect(slide.closesByPull)
    }

    /// The control: words that do not push natively — a tile of words, a
    /// shelf's text card — still open through their window (#2290 removed
    /// only the list card's).
    @Test func aTextTileStillOpensAsTheWindow() throws {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("t1")], from: stack.presenter,
            origin: origin(hasHero: false, textReveal: rowWindow(), opensWithNativePush: false)
        )
        let slide = try #require(stack.nav.leasedDelegate as? InteractiveSlideDismissal)
        #expect(slide.revealPresents == TextRevealInstaller.isEnabled)
        #expect((slide.revealGeometry != nil) == TextRevealInstaller.isEnabled)
    }

    /// The pull lifts only the page — the bar stays — and a release short of
    /// the threshold settles it back where it rested (#2045, #2046).
    @Test func thePullLiftsThePageAndSettlesItBack() throws {
        let stack = Stack()
        stack.builder.pushSnapFeed(postIDs: [PostID("t1"), PostID("t2")], from: stack.presenter)
        for _ in 0..<300 where stack.nav.transitionCoordinator != nil {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        let feed = try #require(stack.nav.viewControllers.last as? SnapFeedViewController)
        feed.view.layoutIfNeeded()
        let list = try #require(feed.view.subviews.compactMap { $0 as? UICollectionView }.first)
        let rest = list.contentOffset.y
        let lift = feed.pullToClose(travel: 200, along: .upward)
        #expect(lift > 0 && lift < 200, "no resistance: \(lift)")
        #expect(abs(list.contentOffset.y - (rest + lift)) < 0.5)
        let indicator = try #require(feed.debugPullIndicator)
        #expect(indicator.direction == .up)
        // Pinned over the toolbar, whatever the lift: never riding behind it.
        let toolbar = stack.nav.toolbar!
        if !stack.nav.isToolbarHidden, toolbar.window != nil, toolbar.bounds.height > 0 {
            let toolbarTop = toolbar.convert(toolbar.bounds, to: feed.view).minY
            #expect(indicator.frame.maxY <= toolbarTop, "the indicator went behind the toolbar")
        }
        let pinned = indicator.center.y
        feed.pullToClose(travel: 120, along: .upward)
        #expect(abs(indicator.center.y - pinned) < 0.5, "the indicator rode the lift")
        feed.endPullToClose(commit: false)
        #expect(feed.debugPullIndicator == nil)
    }

    /// A map marker's place page BENEATH a plain push (#2015): built at once
    /// (its hydration starts), slid under the feed for a DOWNWARD close only;
    /// the rightward close is the plain slide back to the map.
    @Test func aPlainPushCarriesItsPageBeneathForTheDownwardCloseOnly() throws {
        let stack = Stack()
        let place = UIViewController()
        var built = 0
        stack.builder.pushSnapFeed(
            postIDs: [PostID("t1")], from: stack.presenter, sourceIsComplete: true,
            beneath: { _ in
                built += 1
                return place
            }
        )
        #expect(built == 1, "the page beneath was not built at the push")
        // The push's own animation first: UIKit defers a stack rewrite while
        // a transition runs, as a swipe never begins mid-push.
        for _ in 0..<300 where stack.nav.transitionCoordinator != nil {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        let slide = try #require(stack.nav.leasedDelegate as? InteractiveSlideDismissal)
        #expect(slide.heroLandingAcceptsHero?() == false)
        #expect(slide.fallbackSlideAxis == .horizontal)

        slide.prepareForDismissal?(.horizontal)
        #expect(slide.revealGeometry == nil, "the rightward close is not the plain slide")
        slide.onWillBeginPop?(.horizontal)
        #expect(!stack.nav.viewControllers.contains(place), "a rightward close inserted the place page")

        slide.onWillBeginPop?(.vertical)
        let feed = try #require(stack.nav.viewControllers.last)
        let index = try #require(stack.nav.viewControllers.firstIndex(of: place), "a downward close did not insert it")
        #expect(stack.nav.viewControllers[index + 1] === feed, "the place page is not right under the feed")
    }

    /// The downward PULL (#2046): the place page goes under the feed only at
    /// a committed release, and the native pop lands on it; a pull let go
    /// short inserts nothing.
    @Test func aDownwardPullInsertsThePageBeneathOnlyAtACommittedRelease() async throws {
        let stack = Stack()
        let place = UIViewController()
        stack.builder.pushSnapFeed(
            postIDs: [PostID("t1")], from: stack.presenter, sourceIsComplete: true,
            beneath: { _ in place }
        )
        // The push lands first: a release commits only when the pop can run
        // at once. Awaited, not run-loop spun: a spin keeps the main actor
        // and lets a full suite's other tests starve the landing.
        for _ in 0..<1500 where stack.nav.transitionCoordinator != nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(stack.nav.transitionCoordinator == nil, "the push never landed")
        let slide = try #require(stack.nav.leasedDelegate as? InteractiveSlideDismissal)
        let feed = try #require(stack.nav.viewControllers.last as? SnapFeedViewController)
        feed.view.layoutIfNeeded()

        #expect(slide.debugPerformPull(travel: 40, axis: .vertical))
        #expect(!stack.nav.viewControllers.contains(place), "a pull let go short inserted the place page")
        #expect(stack.nav.topViewController === feed)

        #expect(slide.debugPerformPull(travel: 900, axis: .vertical))
        for _ in 0..<1500 where stack.nav.transitionCoordinator != nil || stack.nav.topViewController === feed {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(stack.nav.topViewController === place, "the committed pull did not land on the place page")
    }

    @Test func anOriginLessPushHidesTheTabBar() {
        let stack = Stack()
        #expect(stack.tabs.isTabBarHidden == false, "precondition")

        stack.builder.pushSnapFeed(postIDs: [PostID("t1")], from: stack.presenter)

        #expect(stack.tabs.isTabBarHidden, "the bar was left standing over the post")
    }

    /// Nothing to open is not a presentation. Asserted because the map's
    /// cluster path can produce an empty id list in principle, and a pushed
    /// feed with no posts is a black screen with a back button.
    @Test func anEmptyPushOpensNothing() {
        let stack = Stack()
        stack.builder.pushSnapFeed(postIDs: [], from: stack.presenter)
        #expect(stack.nav.viewControllers.count == 1)
        #expect(stack.tabs.isTabBarHidden == false, "hid the bar for a screen it never pushed")
    }

    /// A presenter outside any stack cannot be pushed from — and must not take
    /// the tab bar down on its way to doing nothing.
    @Test func aPresenterWithNoStackIsANoOp() {
        let stack = Stack()
        let orphan = UIViewController()
        stack.builder.pushSnapFeed(postIDs: [PostID("t1")], from: orphan)
        #expect(stack.nav.viewControllers.count == 1)
        #expect(stack.tabs.isTabBarHidden == false)
    }

    // MARK: - Fixtures

    /// A navigation stack inside a tab bar controller, inside a window — the
    /// shape `presentSnapFeedHero` actually runs in. Off-window the tab bar
    /// controller answers about a bar it never laid out.
    ///
    /// ⚠️ `@MainActor` on the nested type, not inherited from the suite: a
    /// stored property's DEFAULT VALUE is evaluated in the type's own
    /// isolation, and UIKit initialisers are main-actor bound. Without this the
    /// class does not compile, and the diagnostic names the property rather
    /// than the missing annotation.
    @MainActor
    private final class Stack {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let presenter = UIViewController()
        let nav: UINavigationController
        let tabs = UITabBarController()
        let builder = makeBuilder()

        init() {
            nav = UINavigationController(rootViewController: presenter)
            tabs.viewControllers = [nav]
            window.rootViewController = tabs
            window.isHidden = false
            window.layoutIfNeeded()
        }
    }

    private static func makeBuilder() -> FeedFeatureBuilder {
        FeedFeatureBuilder(dependencies: .testing(
            repository: SilentProvider(),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            postDrafts: PostDraftStore(scope: StorageScope()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            viewHistory: PostViewHistoryStore(scope: StorageScope()),
            unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewerProfile: { nil }
        ))
    }

    private func makeBuilder() -> FeedFeatureBuilder { Self.makeBuilder() }

    private func origin(
        hasHero: Bool,
        stream: [GalleryPost]? = nil,
        textReveal: TextRevealOrigin? = nil,
        opensWithNativePush: Bool = false
    ) -> SnapFeedHeroOrigin {
        let post = GalleryPost(
            id: PostID(hasHero ? "m1" : "t1"),
            kind: hasHero ? .photo : .text,
            isRepost: false,
            thumbnailURL: nil,
            caption: "a caption",
            publishedAtMS: 0
        )
        return SnapFeedHeroOrigin(
            post: post,
            stream: stream ?? [post],
            hasHero: hasHero,
            cover: nil,
            style: .listMedia,
            // A rect is offered regardless: the point of `hasHero` is that it is
            // NOT derivable from this closure, which answers the transient
            // "still on screen?" question rather than the permanent one.
            frame: { _ in CGRect(x: 0, y: 0, width: 100, height: 100) },
            isOnScreen: { true },
            setConcealed: { _ in },
            textReveal: textReveal,
            opensWithNativePush: opensWithNativePush
        )
    }

    /// A text row's window, as a list hands one over.
    private func rowWindow() -> TextRevealOrigin {
        TextRevealOrigin(rowFrame: { _ in CGRect(x: 16, y: 300, width: 370, height: 120) }, captionEnd: nil)
    }
}

/// Answers nothing, slowly — so anything the destination renders came from the
/// projection rather than from a fetch that happened to be instant.
private struct SilentProvider: FeedProviding {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage {
        try? await Task.sleep(nanoseconds: 5_000_000_000)
        return FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        throw FeedError.transport(message: "unused")
    }
}
