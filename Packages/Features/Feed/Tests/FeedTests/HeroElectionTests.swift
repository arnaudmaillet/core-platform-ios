import CoreModels
import CoreNavigation
import CoreStorage
import FeedInterface
import MediaCore
import PostGrid
import PostSurfaces
import Testing
import Transitions
import UIKit
@testable import Feed

/// Which TRANSITION a post is opened with, decided at the builder — the seam
/// every gallery (For You, profile, cluster) funnels through.
///
/// `PlainPushDismissalTests` pins the no-hero degradation and its gestures;
/// this suite pins the elections it leaves open: a text post gets the plain
/// push from any origin (#3019), a feed that can page arms a slide close
/// beside its flight on both axes, and the flight's ownership of the stack
/// ends with the return — the delegate slot and the concealed tile both
/// handed back. All of it is stack-transaction and wiring state, per the headless
/// rule: nothing here waits on an animation.
@MainActor
struct HeroElectionTests {
    // MARK: - The text election

    /// A text post opens with the plain push (#3019): the slide's driver owns
    /// the stack, and its close is the pop — never handed to a hero.
    @Test func aTextPostGetsThePlainPush() throws {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("t1")], from: stack.presenter, origin: origin(hasHero: false)
        )

        let slide = try #require(stack.nav.leasedDelegate as? InteractiveSlideDismissal)
        #expect(slide.heroLandingAcceptsHero?() == false)
        #expect(slide.closesByPull)
    }

    // MARK: - The gallery presenter's axis split

    /// ⚠️ A POST OPENED FROM THE PLACE PAGE GOES HOME ON BOTH AXES.
    ///
    /// It used to split them: the vertical grab flew home while the horizontal
    /// one ESCAPED past the gallery to the map. That read as a level being
    /// skipped, so a post opened from a place now returns to that place either
    /// way, and leaving the place for the map is the place's own gesture.
    ///
    /// Two drivers, not three: the flight, armed on both axes, and the
    /// slide close beside it for the pages the flight refuses. A THIRD slide
    /// would be the escape come back — which is what this counts.
    @Test func aGalleryOpenedPostGoesHomeOnBothAxes() throws {
        let stack = Stack()
        let gallery = UIViewController()
        stack.nav.pushViewController(gallery, animated: false)
        #expect(gallery.navigationController === stack.nav, "precondition: gallery on the stack")

        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("m1"), PostID("m2")], from: gallery, origin: origin(hasHero: true)
        )

        #expect(stack.nav.viewControllers.count == 3, "precondition: the post was pushed")
        #expect(stack.nav.viewControllers.contains(gallery),
                "nothing may drop the gallery from the stack any more")
        #expect(ZoomTransitionController.debugMostRecent != nil,
                "the flight controller was DEALLOCATED — its retainer cycle broke")
        // ⚠️ THE SLIDE CLOSE OWNS THE SLOT, not the flight — it is
        // installed last, on purpose, so that it hears every pop and hands the
        // ones it does not own straight back. A flight holding the slot itself
        // would never let a `.card` page begin a dismissal at all, which is the
        // defect this driver exists to cure.
        let owner = try #require(stack.nav.leasedDelegate as? InteractiveSlideDismissal,
                                 "the slide close must be the one UIKit asks")
        #expect(owner.debugSavedDelegate is ZoomTransitionController,
                "it took the slot from the flight and saved nothing to give back")
        let pushed = try #require(stack.nav.viewControllers.last)
        // The swipe chain (#1473, #1525: the side list, the author) and the
        // list's edge pulls (#1580) are not a way home.
        let pans = pushed.view.gestureRecognizers?
            .filter { $0 is UIPanGestureRecognizer && !($0.delegate is SwipeStageArbiter)
                && !($0.delegate is SnapSideListEdgePull) } ?? []
        #expect(pans.count == 2,
                "expected the flight and the slide close, found \(pans.count)")
        let slides = pans.compactMap { $0.delegate as? InteractiveSlideDismissal }
        #expect(slides.count == 1, "a second slide is the escape come back")
        let close = try #require(slides.first)
        #expect(close.arbitratesWithHeroGrab,
                "the close must claim only the pages the flight refuses")

        // ⚠️ EVERY AXIS NEEDS A TENANT FOR EVERY KIND, and this is the property
        // that actually matters — not who is armed where.
        //
        // The flight refuses `.card` before it looks at an axis, so the slide
        // close is the only driver that can take those pages; arm it on one
        // axis and the OTHER axis has nothing at all on it for a viewer who
        // has paged onto a text post. The drag then does nothing — no slide,
        // no native pop, because this push disclaimed that too. Shipped twice: once on the map, and once here when the
        // close's narrowing outlived the escape it was narrowed for.
        #expect(close.debugArmedAxes == [.horizontal, .vertical],
                "an axis with no slide tenant is an axis a text page cannot leave on")
    }

    /// The control: a feed of ONE post cannot page onto words, so it carries
    /// exactly one pan — the grab, armed on both axes.
    @Test func aFeedOfOnePostAttachesExactlyOneGrab() throws {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("m1")], from: stack.presenter, origin: origin(hasHero: true)
        )

        let pushed = try #require(stack.nav.viewControllers.last)
        // The swipe chain (#1473, #1525: the side list, the author) and the
        // list's edge pulls (#1580) are not a way home.
        let pans = pushed.view.gestureRecognizers?
            .filter { $0 is UIPanGestureRecognizer && !($0.delegate is SwipeStageArbiter)
                && !($0.delegate is SnapSideListEdgePull) } ?? []
        #expect(pans.count == 1)
    }

    // MARK: - The return hands everything back

    /// What the return CLOSES OUT: the delegate slot back to whoever owned it
    /// before the push, the tile unconcealed, the tab bar restored.
    ///
    /// The closure is invoked directly rather than through a real pop: an
    /// animated push never completes in a headless host (the repo's
    /// headless-transition rule), so UIKit defers the pop and `didShow`'s
    /// stack check reads the feed as still up — an artifact, not a behaviour.
    /// WHEN the closure fires is pinned where it is decidable:
    /// `ZoomTransitionRoutingTests.didShowRoutesToExactlyOneHook`
    /// (CoreNavigation). This pins WHAT it does.
    @Test func theReturnRestoresTheDelegateAndTheTile() throws {
        let stack = Stack()
        let previousDelegate = StubNavDelegate()
        stack.nav.delegate = previousDelegate
        var concealment: [Bool] = []
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("m1")], from: stack.presenter,
            origin: origin(hasHero: true, setConcealed: { concealment.append($0) })
        )
        let transition = try #require(stack.nav.leasedDelegate as? ZoomTransitionController)
        #expect(stack.nav.leasedDelegate !== previousDelegate, "precondition: the flight took the slot")
        // The push hides the dock once its first frame is committed (#2126).
        RunLoopTurn.runPendingNow()
        #expect(stack.tabs.isTabBarHidden, "precondition: the push took the bar down")

        transition.onSourceReturned?()

        #expect(stack.nav.leasedDelegate === previousDelegate,
                "the delegate slot was not handed back to its previous owner")
        #expect(concealment.last == false,
                "the tile was left concealed after the flight that hid it ended")
        // The tab bar deliberately goes unasserted here: `restoreTabBar`
        // rightly refuses while a flight destination is still top, and a
        // headless host cannot complete the pop that would clear it (the
        // stuck animated push swallows even a `setViewControllers`). The
        // bar's return is observed where it is real — the Hero UI suites.
    }

    // MARK: - Fixtures

    @MainActor
    private final class Stack {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let presenter = UIViewController()
        let nav: UINavigationController
        let tabs = UITabBarController()
        let builder = FeedFeatureBuilder(dependencies: .testing(
            repository: SilentElectionProvider(),
            imagePipeline: ImagePipeline(fetcher: SilentElectionFetcher()),
            postDrafts: PostDraftStore(scope: StorageScope()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            viewHistory: PostViewHistoryStore(scope: StorageScope()),
            unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewerProfile: { nil }
        ))

        init() {
            nav = UINavigationController(rootViewController: presenter)
            tabs.viewControllers = [nav]
            window.rootViewController = tabs
            window.isHidden = false
            window.layoutIfNeeded()
        }
    }

    private final class StubNavDelegate: NSObject, UINavigationControllerDelegate {}

    private func origin(
        hasHero: Bool,
        setConcealed: @escaping (Bool) -> Void = { _ in }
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
            stream: [post],
            hasHero: hasHero,
            cover: nil,
            style: .listMedia,
            frame: { _ in CGRect(x: 0, y: 0, width: 100, height: 100) },
            isOnScreen: { true },
            setConcealed: setConcealed
        )
    }
}

private struct SilentElectionFetcher: ImageFetching {
    func fetchImageData(for url: URL) async throws -> Data { Data() }
}

/// Answers nothing, slowly — anything the destination renders came from the
/// projection, and the gallery's eager load cannot race the assertions.
private struct SilentElectionProvider: FeedProviding {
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

/// A marker's flight source, reduced to the four answers `presentSnapFeedHero`
/// actually needs to arm an escape. Nothing here flies: the suite asserts the
/// WIRING (which drivers exist, and how they arbitrate), per this file's
/// headless rule that nothing waits on an animation.
@MainActor
private final class StubZoomSource: ZoomTransitionSource {
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect {
        CGRect(x: 0, y: 0, width: 56, height: 56)
    }

    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { StubFlightCard() }
    func setZoomSourceHidden(_ hidden: Bool) {}
}

private final class StubFlightCard: UIView, ZoomFlightCard {
    var zoomRestingCornerRadius: CGFloat { 12 }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) {}
}
