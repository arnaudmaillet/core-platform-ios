import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import EntityStore
import FeedInterface
import MediaCore
import MediaPlayback
import PlaceInterface
import PostGrid
import PostSurfaces
import Transitions
import UIKit

/// The Place feature's entry point (#2381), resolved by the composition root
/// and consumed through `PlaceFeatureBuilding` by Maps and the app shell.
///
/// The place page opens posts in the feed's reader, and its posts are the
/// feed's hydration (so every post the app already holds is a cache hit):
/// both come from the feed, through its interface and the closure the shell
/// hands in. What a place IS stays the map's (`PlaceIdentity`).
@MainActor
public final class PlaceFeatureBuilder: PlaceFeatureBuilding {
    /// Everything the place page needs, handed in by the composition root
    /// (#2375): each collaborator the app always wires is required, so
    /// forgetting one fails to compile.
    public struct Dependencies {
        /// The reader the page opens posts in, and the posts the app holds.
        public var feed: any FeedFeatureBuilding
        /// The feed's hydration of a set of posts, with their counts.
        public var hydrate: @Sendable ([PostID]) async throws -> [GalleryPost]
        /// A place's posts past the map's pins (#643).
        public var placePosts: any PlacePostsListing
        public var imagePipeline: ImagePipeline
        /// The app's one player pool.
        public var videoPlayback: VideoPlaybackController
        /// The app's one wallet, the same the map's toolbar shows, and the
        /// same sheet its badge opens.
        public var wallet: any WalletStaking
        /// What the viewer has given each post (#3216), the app's one copy. Nil
        /// while a like costs a point: a post takes no reactions then.
        public var reactions: PostReactions?
        public var makeWalletSheet: @MainActor () -> UIViewController
        /// Whether the viewer is shown a balance at all (a guest is not).
        public var showsBalance: @MainActor () -> Bool
        public var entities: any EntityReading & EntityWriting
        public var router: any Router
        /// The cards' relation marks (#2300): the feed's own, so a place's
        /// cards match every other.
        public var authorMarks: PostAuthorMarks
        /// The tiles' comment warm-up (#2002): the feed's own. Nil when the
        /// feed was built without its comments.
        public var postOpenWarm: PostOpenWarm?
        /// The app's one memory of each screen's sections (#1774, #2376).
        public var presence: SectionPresenceStore
        /// The app's one saved pile and record of withheld posts (#2376): the
        /// page's cards and pushed lists read the ones every feed does.
        public var bookmarks: PostBookmarkStore
        public var unavailablePosts: UnavailablePosts

        public init(
            feed: any FeedFeatureBuilding,
            hydrate: @escaping @Sendable ([PostID]) async throws -> [GalleryPost],
            placePosts: any PlacePostsListing,
            imagePipeline: ImagePipeline,
            videoPlayback: VideoPlaybackController,
            wallet: any WalletStaking,
            reactions: PostReactions?,
            makeWalletSheet: @escaping @MainActor () -> UIViewController,
            showsBalance: @escaping @MainActor () -> Bool,
            entities: any EntityReading & EntityWriting,
            router: any Router,
            authorMarks: PostAuthorMarks,
            postOpenWarm: PostOpenWarm?,
            presence: SectionPresenceStore,
            bookmarks: PostBookmarkStore,
            unavailablePosts: UnavailablePosts
        ) {
            self.feed = feed
            self.hydrate = hydrate
            self.placePosts = placePosts
            self.imagePipeline = imagePipeline
            self.videoPlayback = videoPlayback
            self.wallet = wallet
            self.reactions = reactions
            self.makeWalletSheet = makeWalletSheet
            self.showsBalance = showsBalance
            self.entities = entities
            self.router = router
            self.authorMarks = authorMarks
            self.postOpenWarm = postOpenWarm
            self.presence = presence
            self.bookmarks = bookmarks
            self.unavailablePosts = unavailablePosts
        }
    }

    private let feed: any FeedFeatureBuilding
    private let hydrate: @Sendable ([PostID]) async throws -> [GalleryPost]
    private let placePosts: any PlacePostsListing
    private let imagePipeline: ImagePipeline
    private let videoPlayback: VideoPlaybackController
    private let wallet: any WalletStaking
    private let reactions: PostReactions?
    private let makeWalletSheet: @MainActor () -> UIViewController
    private let showsBalance: @MainActor () -> Bool
    private let entities: any EntityReading & EntityWriting
    private let router: any Router
    private let authorMarks: PostAuthorMarks
    private let postOpenWarm: PostOpenWarm?
    private let presence: SectionPresenceStore
    private let bookmarks: PostBookmarkStore
    private let unavailablePosts: UnavailablePosts
    /// The balance the pushed screens' header wears: only where likes move
    /// (#2336).
    private var balanceWallet: (any WalletStaking)? { showsBalance() ? wallet : nil }

    public init(dependencies: Dependencies) {
        presence = dependencies.presence
        bookmarks = dependencies.bookmarks
        unavailablePosts = dependencies.unavailablePosts
        feed = dependencies.feed
        hydrate = dependencies.hydrate
        placePosts = dependencies.placePosts
        imagePipeline = dependencies.imagePipeline
        videoPlayback = dependencies.videoPlayback
        wallet = dependencies.wallet
        reactions = dependencies.reactions
        makeWalletSheet = dependencies.makeWalletSheet
        showsBalance = dependencies.showsBalance
        entities = dependencies.entities
        router = dependencies.router
        authorMarks = dependencies.authorMarks
        postOpenWarm = dependencies.postOpenWarm
    }

    /// The place page a shared link opens (#985): alone, its posts from the
    /// place's own pages.
    public func makePlacePage(title: String, identity: PlaceIdentity) -> UIViewController {
        // No pins: the map no longer hands any (#2689, #2700). The page's
        // pins path stays until it is removed on its own.
        let postIDs: [PostID] = []
        let gallery = PlaceProfileViewController(
            postIDs: postIDs,
            placeName: title,
            identity: identity,
            imagePipeline: imagePipeline,
            videoPlayback: videoPlayback,
            // The same balance the map's toolbar shows, and the same sheet it
            // opens — one wallet instance app-wide, because `WalletStore`'s
            // change post is scoped to the instance.
            wallet: wallet, reactions: reactions,
            makeWalletSheet: makeWalletSheet,
            showsBalance: showsBalance(),
            entities: entities,
            // Every member the app already holds, drawn before the hydration
            // (#1863) — all of them or none (`PlaceProfileViewController`).
            heldMembers: Self.allHeld(postIDs.map { feed.heldGalleryPost($0) }),
            loadPosts: { [hydrate] in
                // The feed's hydration, so every member the app holds is a
                // cache hit. Unranked: the profile applies its own
                // popularity order (`PlaceProfileViewController.ranked`).
                try await hydrate(postIDs)
            },
            // Past the pins (#643): the place's own pages, hydrated the same way.
            loadMore: identity.query.map { [placePosts, hydrate, since = identity.since] query in
                { token in
                    let page = try await placePosts.placePostIDs(query, since: since, after: token)
                    let posts = page.ids.isEmpty
                        ? []
                        : try await hydrate(page.ids)
                    return PlacePostsPage(posts: posts, nextPageToken: page.next)
                }
            },
            presence: presence,
            bookmarks: bookmarks,
            withheldPosts: unavailablePosts,
            openPost: { [feed] presenter, origin, ids in
                feed.presentSnapFeedHero(postIDs: ids, from: presenter, origin: origin)
            }
        )
        // No `gallery.title`: the place's name lives on the BANNER, in its
        // identity row, and does not dock — a bar title set here would sit at
        // full strength over it.
        // Loading starts with the page, before the push lands.
        gallery.beginLoading()
        // The cards' author bands wear the relation mark (#2300).
        gallery.authorMarks = authorMarks
        // The titles' pushes — For You's own pushed screens, with the header
        // they wear there (`PushedScreenHeader`).
        let staking = PostCardStaking(wallet: wallet, reactions: reactions, entities: entities, saves: bookmarks)
        let openHero: (UIViewController, SnapFeedHeroOrigin, [PostID]) -> Void = { [feed] presenter, origin, ids in
            feed.presentSnapFeedHero(postIDs: ids, from: presenter, origin: origin)
        }
        gallery.makePostList = { [self] in
            let list = PushedPostListViewController(
                kind: .popular, imagePipeline: imagePipeline, videoPlayback: videoPlayback,
                bookmarks: bookmarks, withheldPosts: unavailablePosts,
                staking: staking,
                header: PushedScreenHeader(wallet: balanceWallet, makeWalletSheet: makeWalletSheet, router: router),
                openPost: openHero
            )
            list.postOpenWarm = postOpenWarm
            list.authorMarks = authorMarks
            return list
        }
        gallery.makeGallery = { [self] in
            let pushed = DiscoverGalleryViewController(
                imagePipeline: imagePipeline, videoPlayback: videoPlayback,
                bookmarks: bookmarks, withheldPosts: unavailablePosts,
                header: PushedScreenHeader(wallet: balanceWallet, makeWalletSheet: makeWalletSheet, router: router),
                staking: staking,
                openPost: openHero
            )
            pushed.postOpenWarm = postOpenWarm
            return pushed
        }
        // A place's tiles warm their posts' first comments (#2002).
        gallery.postOpenWarm = postOpenWarm
        return gallery
    }

    /// Every post, or none: a place's corpus drawn from what is held only
    /// when it is whole (#1863). Pure.
    nonisolated static func allHeld(_ posts: [GalleryPost?]) -> [GalleryPost] {
        let held = posts.compactMap { $0 }
        return held.count == posts.count ? held : []
    }
}
