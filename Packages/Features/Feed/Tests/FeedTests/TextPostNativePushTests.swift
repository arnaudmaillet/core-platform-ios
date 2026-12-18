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

/// ⚠️ A TEXT POST OPENS WITH UIKIT'S OWN PUSH, FROM EVERY SURFACE (#3019, the
/// owner 2026-12-18), and a media post keeps its hero.
///
/// Every surface outside the map opens a post through ONE seam,
/// `presentSnapFeedHero`, handing it the origin it built: a profile's or a
/// place's grid tile, a list row, a shelf's card, a sound sheet's tile, a
/// wallet stake's row, a channels page's row, a conversation's bubble, a
/// notification's row. So the rule is held here, once, for the origin shape
/// each of those surfaces hands over — and for a surface that claims a hero
/// for a text post, which must not get one either.
///
/// "No custom transition" is read off the stack, headlessly: no flight leased
/// the delegate slot, nothing vends an animator for the push (nil is UIKit's
/// own push), and the pop is the plain push's — never handed to a hero.
@MainActor
struct TextPostNativePushTests {
    /// The origin shapes the surfaces hand over: style, a disc's or a tile's
    /// own corner, and whether the surface found a picture to fly.
    enum Surface: String, CaseIterable, CustomTestStringConvertible {
        /// A profile's, a place's or Discover's grid tile; a post set's.
        case gridTile
        /// A vertical list's row, a pushed list's.
        case listRow
        /// A shelf's card (the hashtag page, a place's rows).
        case shelfCard
        /// The sound sheet's 12 pt squircle tile.
        case soundSheetTile
        /// The wallet's stake row, a channels page's row, a conversation's
        /// status page: a still in a list.
        case listStill
        /// A surface that says it HAS a hero for a text post — what no
        /// surface may get one for.
        case claimsAHero

        var testDescription: String { rawValue }

        var style: SnapFeedHeroStyle { self == .gridTile ? .tile : .listMedia }
        var cornerRadius: CGFloat? { self == .soundSheetTile ? 12 : nil }
        var cornerCurve: CALayerCornerCurve? { self == .soundSheetTile ? .continuous : nil }
    }

    // MARK: - Text posts: the stack's own push

    @Test(arguments: Surface.allCases)
    func aTextPostOpensWithTheNativePush(from surface: Surface) throws {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("t1")], from: stack.presenter, origin: origin(kind: .text, from: surface)
        )

        #expect(stack.nav.viewControllers.count == 2, "the text post was not pushed")
        let pushed = try #require(stack.nav.viewControllers.last)
        // No flight owns the stack.
        #expect(!(stack.nav.leasedDelegate is ZoomTransitionController), "a text post flew")
        // The slot is the plain push's driver, which vends NO animator for the
        // push: nil is UIKit's own slide in from the side.
        let slide = try #require(stack.nav.leasedDelegate as? InteractiveSlideDismissal)
        let animator = slide.navigationController(
            stack.nav, animationControllerFor: .push, from: stack.presenter, to: pushed
        )
        #expect(animator == nil, "a custom animator opened a text post: \(String(describing: animator))")
        // And the close follows the opening: the pop, whatever page the feed
        // shows by then — never handed to a hero.
        #expect(slide.heroLandingAcceptsHero?() == false, "a hero could take a text post's close")
        #expect(slide.closesByPull, "a text page's vertical close is the push's pull")
    }

    // MARK: - Media posts: the hero, unchanged

    @Test(arguments: Surface.allCases.filter { $0 != .claimsAHero })
    func aMediaPostStillFlies(from surface: Surface) {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("m1")], from: stack.presenter, origin: origin(kind: .photo, from: surface)
        )
        RunLoopTurn.runPendingNow()

        #expect(stack.nav.viewControllers.count == 2)
        // The flight owns the stack — directly, or through the slide close
        // armed beside it for the pages it cannot carry.
        let owner = stack.nav.leasedDelegate
        let flight = (owner as? ZoomTransitionController)
            ?? ((owner as? InteractiveSlideDismissal)?.debugSavedDelegate as? ZoomTransitionController)
        #expect(flight != nil, "a media post lost its hero: \(String(describing: owner))")
    }

    // MARK: - The rule, as a table

    @Test func theOpeningRuleFliesOnlyAPictureWithMotion() {
        let text = origin(kind: .text, from: .claimsAHero)
        let photo = origin(kind: .photo, from: .gridTile)
        let offScreen = origin(kind: .photo, from: .gridTile, hasHero: false)
        #expect(!SnapFeedOpening.flies(text, reducesMotion: false), "a text post flew")
        #expect(SnapFeedOpening.flies(photo, reducesMotion: false))
        #expect(!SnapFeedOpening.flies(photo, reducesMotion: true), "Reduce Motion flew")
        #expect(!SnapFeedOpening.flies(offScreen, reducesMotion: false), "nothing to fly from, and it flew")
    }

    // MARK: - Fixtures

    private func origin(kind: GalleryPost.Kind, from surface: Surface, hasHero: Bool? = nil) -> SnapFeedHeroOrigin {
        let isText = kind == .text
        let post = GalleryPost(
            id: PostID(isText ? "t1" : "m1"),
            kind: kind,
            isRepost: false,
            thumbnailURL: nil,
            caption: "a caption",
            publishedAtMS: 0
        )
        return SnapFeedHeroOrigin(
            post: post,
            stream: [post],
            // A surface finds a picture to fly for media; `claimsAHero` claims
            // one for words too.
            hasHero: hasHero ?? (!isText || surface == .claimsAHero),
            cover: nil,
            style: surface.style,
            frame: { _ in CGRect(x: 16, y: 300, width: 120, height: 160) },
            isOnScreen: { true },
            setConcealed: { _ in },
            cornerRadius: surface.cornerRadius,
            cornerCurve: surface.cornerCurve
        )
    }

    /// A navigation stack in a tab bar controller, in a window — the shape
    /// `presentSnapFeedHero` runs in (`PlainPushDismissalTests.Stack`).
    @MainActor
    private final class Stack {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let presenter = UIViewController()
        let nav: UINavigationController
        let tabs = UITabBarController()
        let builder = FeedFeatureBuilder(dependencies: .testing(
            repository: SilentProvider(),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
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
}

/// Answers nothing: the destination renders from the origin's projection.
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
