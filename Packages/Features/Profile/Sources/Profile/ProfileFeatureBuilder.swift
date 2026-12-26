import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import FeedInterface
import LocalStore
import MapsInterface
import MediaCore
import MediaPlayback
import PostGrid
import ProfileData
import ProfileInterface
import SettingsInterface
import UIKit
import UploadInterface

/// What the profile reads and writes on the profiles: the profile itself,
/// its share link (#412) and its banner. One repository answers all of it
/// (`ProfileRepository`): composed here, so the wiring is checked by the
/// compiler instead of asked at run time (#2375).
public typealias ProfileFeatureRepository = ProfileProviding & ShareLinkManaging & ProfileBannerManaging

/// The profile feature's entry point, resolved by the composition root and
/// consumed through `ProfileFeatureBuilding` by the app shell.
@MainActor
public struct ProfileFeatureBuilder: ProfileFeatureBuilding {
    /// Everything the profile screens need, handed in by the composition
    /// root (#2375). Each collaborator the app always wires is required, so
    /// forgetting one fails to compile; the cross-feature ones (Feed's grid
    /// and reader, the map's pins, Chat's channels) included.
    public struct Dependencies {
        /// The profiles, their share links and banners.
        public var repository: any ProfileFeatureRepository
        /// Files moderation reports from the profile's overflow menu.
        public var reporting: any ContentReporting
        /// The share sheet's quick-send row.
        public var shareTargeting: any ProfileShareTargeting
        /// A profile's posts, pinned posts and tabs.
        public var gallery: any ProfileGalleryProviding
        /// The followers / following lists behind the header's counters.
        public var relationships: any ProfileRelationshipsProviding
        public var imagePipeline: ImagePipeline
        public var router: any Router
        /// Multi-profile switching for the account (lists profiles, switches
        /// active).
        public var switching: any ProfileSwitching
        /// Settings and Account (#2382), through its interface: the own
        /// profile's gear, and Edit Profile's Account Type and list privacy
        /// rows.
        public var settings: any SettingsFeatureBuilding
        /// The gem-shop items a profile wears (#944): Edit Profile's Video
        /// Banner row. Nil outside mock mode (the fleet carries no
        /// ownership yet): the row is hidden.
        public var profileItems: (any ProfileItemAccess)?
        /// The device store (#893): the viewer's own profile and the
        /// profiles they visited open on their last content at a cold start.
        /// Nil when the store can't be opened: the cache stays in memory.
        public var localStore: LocalStore?
        /// Which tabs each profile had last time (#1773), the viewer's saved
        /// pile and viewing history: the app's one of each (#2376).
        public var presence: SectionPresenceStore
        public var bookmarks: PostBookmarkStore
        public var viewHistory: PostViewHistoryStore
        /// The shared player pool, so profile video autoplays on the same
        /// terms as every other surface.
        public var videoPlayback: VideoPlaybackController
        /// The map's favourites, for the "…" menu's "Add to Map Favourites"
        /// row: the SAME list the map's row reads (#2703).
        public var mapFavorites: any MapProfileFavoriting
        /// One profile of the account's unread notifications (#2034), for
        /// the switcher's rows and the Profile tab's dot.
        public var unreadNotifications: @MainActor @Sendable (ProfileID) async -> Int?
        /// Flies a tapped gallery post into the feed's reader.
        public var openFeedHero: ([PostID], UIViewController, SnapFeedHeroOrigin) -> Void
        /// For You's grid page (#1273): the pages the profile's posts are
        /// drawn on. `savesPosts` offers the save control.
        public var makePostGridPage: (_ style: PostGridPageStyle, _ savesPosts: Bool) -> any PostGridPage
        /// The channels a profile owns (#2232): Chat's read. Nil with
        /// `-channels` off (or nil answered): no profile has a Channels tab.
        public var makeProfileChannels: (@MainActor () -> (any ProfileChannelsProviding)?)?
        /// The new channel's sheet (Chat's, the "+" menu's), for the own
        /// Channels tab's "Create a Channel" (#2232). Nil with `-channels`
        /// off: the row isn't offered.
        public var makeChannelCreation: (@MainActor () -> UIViewController?)?
        /// What a Channels row's Join / Request / Open does: the app's one
        /// source, the showcase cards' own (#2506).
        public var channelActions: ChannelEmbedActionsSource
        /// The gallery cards' like chips: the app's one wallet, with its
        /// live post counts (#896).
        public var makeCardStaking: @MainActor () -> PostCardStaking
        /// What the app knows of a person about to be opened (#1859): the
        /// route's stub, completed from the app's store.
        public var knownIdentity: @MainActor (ProfileID, ProfileIdentityStub?) -> ProfileIdentityStub?
        /// The app's one follow-change channel: the header's Follow button
        /// and the followers lists keep agreeing with a follow made anywhere
        /// else.
        public var followEvents: FollowGraphEvents
        /// A post of the viewer's own the server deleted here (#896): the
        /// feeds and For You drop it too.
        public var onPostDeleted: @MainActor (PostID) -> Void
        /// The author's posts published here, before the server lists them
        /// (#3108): in their gallery at once.
        public var justPublished: JustPublishedPosts
        /// The app's viewer channel (#2376): the shared cache forgets on a
        /// viewer change, the switchers publish a switch on it, and every
        /// profile screen follows that switch.
        public var viewerEvents: ViewerEvents
        /// The gallery menus' "Turn on / off notifications" (#2715): the
        /// app's one store, nil while `-post-comment-bell` is off.
        public var commentFollows: PostCommentFollowStore?
        /// The card of the author's posts on their way (#3107), drawn by Upload.
        public var makeOutgoingPosts: @MainActor () -> any OutgoingPostsCard
        /// The map's "+", for the empty profile's first post (#3115). Nil
        /// answered until the shell stands.
        public var createEntry: @MainActor @Sendable () -> (any CreateEntry)?

        public init(
            repository: any ProfileFeatureRepository,
            reporting: any ContentReporting,
            shareTargeting: any ProfileShareTargeting,
            gallery: any ProfileGalleryProviding,
            relationships: any ProfileRelationshipsProviding,
            imagePipeline: ImagePipeline,
            router: any Router,
            switching: any ProfileSwitching,
            settings: any SettingsFeatureBuilding,
            profileItems: (any ProfileItemAccess)?,
            localStore: LocalStore?,
            presence: SectionPresenceStore,
            bookmarks: PostBookmarkStore,
            viewHistory: PostViewHistoryStore,
            videoPlayback: VideoPlaybackController,
            mapFavorites: any MapProfileFavoriting,
            unreadNotifications: @escaping @MainActor @Sendable (ProfileID) async -> Int?,
            openFeedHero: @escaping ([PostID], UIViewController, SnapFeedHeroOrigin) -> Void,
            makePostGridPage: @escaping (_ style: PostGridPageStyle, _ savesPosts: Bool) -> any PostGridPage,
            makeProfileChannels: (@MainActor () -> (any ProfileChannelsProviding)?)?,
            makeChannelCreation: (@MainActor () -> UIViewController?)?,
            channelActions: ChannelEmbedActionsSource,
            makeCardStaking: @escaping @MainActor () -> PostCardStaking,
            knownIdentity: @escaping @MainActor (ProfileID, ProfileIdentityStub?) -> ProfileIdentityStub?,
            followEvents: FollowGraphEvents,
            onPostDeleted: @escaping @MainActor (PostID) -> Void,
            justPublished: JustPublishedPosts,
            viewerEvents: ViewerEvents,
            commentFollows: PostCommentFollowStore?,
            makeOutgoingPosts: @escaping @MainActor () -> any OutgoingPostsCard,
            createEntry: @escaping @MainActor @Sendable () -> (any CreateEntry)?
        ) {
            self.repository = repository
            self.reporting = reporting
            self.shareTargeting = shareTargeting
            self.gallery = gallery
            self.relationships = relationships
            self.imagePipeline = imagePipeline
            self.router = router
            self.switching = switching
            self.settings = settings
            self.profileItems = profileItems
            self.localStore = localStore
            self.presence = presence
            self.bookmarks = bookmarks
            self.viewHistory = viewHistory
            self.videoPlayback = videoPlayback
            self.mapFavorites = mapFavorites
            self.unreadNotifications = unreadNotifications
            self.openFeedHero = openFeedHero
            self.makePostGridPage = makePostGridPage
            self.makeProfileChannels = makeProfileChannels
            self.makeChannelCreation = makeChannelCreation
            self.channelActions = channelActions
            self.makeCardStaking = makeCardStaking
            self.knownIdentity = knownIdentity
            self.followEvents = followEvents
            self.onPostDeleted = onPostDeleted
            self.justPublished = justPublished
            self.viewerEvents = viewerEvents
            self.commentFollows = commentFollows
            self.makeOutgoingPosts = makeOutgoingPosts
            self.createEntry = createEntry
        }
    }

    private let repository: any ProfileFeatureRepository
    /// Files moderation reports from the profile's overflow menu.
    private let reporting: any ContentReporting
    /// Supplies the share sheet's quick-send row.
    private let shareTargeting: any ProfileShareTargeting
    private let gallery: any ProfileGalleryProviding
    /// Serves the followers / following lists behind the header's counters.
    private let relationships: any ProfileRelationshipsProviding
    /// One store for every profile screen: the gallery filter is a GLOBAL
    /// user preference, so all view models read and write the same place.
    private let galleryPreferences = GalleryPreferences()
    /// The viewer's saved pile: the app's one (#2376), a view over the
    /// EntityStore's saved fact (#896), so a save made in a feed is on the
    /// gallery's cards. See `PostBookmarkStore`.
    private let bookmarks: PostBookmarkStore
    /// What the viewer viewed (#1344): the app's one pile, which the feeds
    /// record into (#2376).
    private let viewHistory: PostViewHistoryStore
    /// Which tabs each profile had last time (#1773): the app's one store
    /// (#2376).
    private let presence: SectionPresenceStore
    /// Last-known profiles, shared by every profile screen so a switch to one
    /// already seen renders instantly. One per app, like the preferences;
    /// backed by the device store when the app hands one in (#893).
    private let cache: ProfileCache
    /// Followers, Following and Friends on the device (#1776).
    private let relationshipsCache: ProfileRelationshipsLocalCache?
    private let imagePipeline: ImagePipeline
    private let router: any Router
    /// Multi-profile switching for the account (lists profiles, switches active).
    private let switching: any ProfileSwitching
    /// Settings and Account (#2382), through its interface: the own
    /// profile's gear, and Edit Profile's Account Type and list privacy rows.
    private let settings: any SettingsFeatureBuilding
    /// The gem-shop items a profile wears (#944): Edit Profile's Video
    /// Banner row. Nil (outside mock mode) hides the row.
    private let profileItems: (any ProfileItemAccess)?
    /// The shared player pool, so profile video autoplays on the same terms
    /// as every other surface.
    private let videoPlayback: VideoPlaybackController
    /// The map's favourites, for the "…" menu's row (#2703).
    private let mapFavorites: any MapProfileFavoriting
    /// One profile of the account's unread notifications (#2034), for the
    /// switcher's rows and the Profile tab's dot.
    private let unreadNotifications: @MainActor @Sendable (ProfileID) async -> Int?
    /// Flies a tapped gallery post into the unified feed.
    private let openFeedHero: ([PostID], UIViewController, SnapFeedHeroOrigin) -> Void
    /// For You's grid page, built by the composition root (#1273): the
    /// profile has no grid of its own any more.
    private let gridPageFactory: ProfileGridPageFactory
    /// The channels a profile owns (#2232): Chat's read. Nil, or nil
    /// answered (the channels off), and no profile has a Channels tab.
    private let makeProfileChannels: (@MainActor () -> (any ProfileChannelsProviding)?)?
    /// The new channel's sheet, for the own Channels tab's "Create a
    /// Channel" (#2232). Nil: the row isn't offered.
    private let makeChannelCreation: (@MainActor () -> UIViewController?)?
    /// What a Channels row's buttons do (#2506).
    private let channelActions: ChannelEmbedActionsSource
    /// Builds a gallery's card staking with the app's live post counts
    /// (#896): a like in the feed shows on the profile's cards.
    private let makeCardStaking: @MainActor () -> PostCardStaking
    /// What the app knows of a person about to be opened (#1859): the route's
    /// stub, completed from the app's store (`EntityStore.knownIdentity`).
    private let knownIdentity: @MainActor (ProfileID, ProfileIdentityStub?) -> ProfileIdentityStub?
    /// The app's one follow-change channel: the header's Follow button and
    /// the followers lists keep agreeing with a follow made anywhere else.
    /// The shared cache hears it from the moment the builder exists, not
    /// from the first profile made (#1670): a request asked from a feed's
    /// "+" before any profile was opened must still reach the one opened next.
    private let followEvents: FollowGraphEvents
    /// A post of the viewer's own the server deleted here (#896): the
    /// composition root writes it to the app's `EntityStore`, so the feeds and
    /// For You drop the post. (Settings → Recently Deleted restores, through
    /// `SettingsAssembly`.)
    private let onPostDeleted: @MainActor (PostID) -> Void
    private let justPublished: JustPublishedPosts
    /// Keeps the gallery kept for the next visit up to date while no screen of
    /// the author's is alive to (`ProfileCache.add`).
    private let publishedObservation: StoreObservation
    /// The app's viewer channel (#2376), for the switchers and the screens.
    private let viewerEvents: ViewerEvents
    /// The gallery menus' notifications row (#2715); nil: none.
    private let commentFollows: PostCommentFollowStore?
    private let makeOutgoingPosts: @MainActor () -> any OutgoingPostsCard
    private let createEntry: @MainActor @Sendable () -> (any CreateEntry)?

    public init(dependencies: Dependencies) {
        presence = dependencies.presence
        bookmarks = dependencies.bookmarks
        viewHistory = dependencies.viewHistory
        cache = ProfileCache(viewerEvents: dependencies.viewerEvents, store: dependencies.localStore)
        relationshipsCache = dependencies.localStore.map(ProfileRelationshipsLocalCache.init(store:))
        repository = dependencies.repository
        reporting = dependencies.reporting
        shareTargeting = dependencies.shareTargeting
        gallery = dependencies.gallery
        relationships = dependencies.relationships
        imagePipeline = dependencies.imagePipeline
        router = dependencies.router
        switching = dependencies.switching
        settings = dependencies.settings
        profileItems = dependencies.profileItems
        videoPlayback = dependencies.videoPlayback
        mapFavorites = dependencies.mapFavorites
        unreadNotifications = dependencies.unreadNotifications
        openFeedHero = dependencies.openFeedHero
        gridPageFactory = dependencies.makePostGridPage
        makeProfileChannels = dependencies.makeProfileChannels
        makeChannelCreation = dependencies.makeChannelCreation
        channelActions = dependencies.channelActions
        makeCardStaking = dependencies.makeCardStaking
        knownIdentity = dependencies.knownIdentity
        followEvents = dependencies.followEvents
        onPostDeleted = dependencies.onPostDeleted
        justPublished = dependencies.justPublished
        viewerEvents = dependencies.viewerEvents
        commentFollows = dependencies.commentFollows
        makeOutgoingPosts = dependencies.makeOutgoingPosts
        createEntry = dependencies.createEntry
        cache.observe(followEvents)
        publishedObservation = dependencies.justPublished.observe { [cache, unowned posts = dependencies.justPublished] in
            let byAuthor = Dictionary(grouping: posts.awaited(on: .gallery), by: \.author.id)
            for (author, entries) in byAuthor { cache.add(entries.map { GalleryPost(published: $0) }, to: author) }
        }
    }

    private func makeSwitcherFactory() -> ProfileSwitcherMenuFactory {
        ProfileSwitcherMenuFactory(
            switching: switching, imagePipeline: imagePipeline, unreadCount: unreadNotifications,
            viewerEvents: viewerEvents
        )
    }

    /// The counter row's destination, shared by both profile entry points —
    /// the viewer's own profile and any routed-to one — so the two can't drift.
    private func makeRelationshipsFactory() -> (
        (ProfileRelationshipsViewModel.Subject, RelationshipDirection) -> UIViewController
    ) {
        { [imagePipeline, router, followEvents, relationshipsCache, relationships] subject, direction in
            ProfileRelationshipsViewController(
                viewModel: ProfileRelationshipsViewModel(
                    subject: subject,
                    repository: relationships,
                    router: router,
                    direction: direction,
                    followEvents: followEvents,
                    deviceCache: relationshipsCache
                ),
                imagePipeline: imagePipeline
            )
        }
    }

    public func makeProfileSwitcher() -> ProfileSwitcherPresenting? {
        makeSwitcherFactory()
    }

    public func makeCurrentUserProfileViewController(
        onLogout: (() -> Void)?,
        identityStub: ProfileIdentityStub?,
        trayPlacement: ProfileTrayPlacement
    ) -> UIViewController {
        let repository = repository
        let controller = ProfileViewController(
            viewModel: ProfileViewModel(
                repository: repository,
                // Harmless here: the pin is never offered on your own profile
                // (you cannot follow yourself), so this is wired for symmetry
                // rather than for a button that could appear.
                mapFavorites: mapFavorites,
                reporting: reporting,
                gallery: gallery,
                galleryPreferences: galleryPreferences,
                // Own profile only — the Saved tab exists nowhere else, and a
                // store handed to a profile that cannot show one would be a
                // dependency nothing reads.
                bookmarks: bookmarks,
                // The History tab's pile (#1344): the own profile's only.
                viewHistory: viewHistory,
                source: .currentUser,
                router: router,
                cache: cache,
                followEvents: followEvents,
                shareLinks: repository,
                justPublished: justPublished,
                postDeleted: onPostDeleted
            ),
            imagePipeline: imagePipeline,
            videoPlayback: videoPlayback,
            makeGridPage: gridPageFactory,
            presence: presence,
            shareTargeting: shareTargeting,
            onLogout: onLogout,
            makeEditViewController: { [imagePipeline, gallery, profileItems, settings] profile, onSaved in
                let editor = EditProfileViewController(
                    viewModel: EditProfileViewModel(
                        repository: repository, seed: profile,
                        banner: repository, gallery: gallery, items: profileItems,
                        onSaved: onSaved
                    ),
                    imagePipeline: imagePipeline
                )
                editor.onOpenAccountType = { [weak editor] in
                    editor?.navigationController?.pushViewController(settings.makeAccountTypeViewController(), animated: true)
                }
                editor.onOpenPrivacy = { [weak editor] in
                    editor?.navigationController?.pushViewController(settings.makeListPrivacyViewController(), animated: true)
                }
                return editor
            },
            // Both are account management, so both ride on `onLogout`: a
            // routed arrival gets the profile without the global actions. Edit
            // Profile is deliberately NOT gated — editing your own bio is a
            // profile action, and it is safe at any stack depth.
            makeSettingsViewController: onLogout.map { [settings] onLogout in
                { settings.makeSettingsViewController(onLogout: onLogout) }
            },
            switcherFactory: onLogout == nil ? nil : makeSwitcherFactory(),
            makeRelationshipsViewController: makeRelationshipsFactory(),
            identityStub: identityStub,
            trayPlacement: trayPlacement,
            channels: makeChannelsModel(isOwnProfile: true),
            makeChannelCreation: makeChannelCreation,
            viewerEvents: viewerEvents
        )
        controller.feedHero = openFeedHero
        controller.staking = makeCardStaking()
        controller.commentFollows = commentFollows
        controller.galleryPager.outgoingPosts = makeOutgoingPosts()
        controller.galleryPager.firstPost = FirstPostInvitation(entry: createEntry)
        return controller
    }

    /// The Channels tab's model for one profile screen, or nil with no
    /// channels to read.
    private func makeChannelsModel(isOwnProfile: Bool) -> ProfileChannelsViewModel? {
        guard let provider = makeProfileChannels?() else { return nil }
        return ProfileChannelsViewModel(
            provider: provider, isOwnProfile: isOwnProfile, offersCreation: makeChannelCreation != nil,
            actions: channelActions
        )
    }

    /// The identity a routed profile opens with: the stub, completed.
    private func identity(of source: ProfileViewModel.Source, stub: ProfileIdentityStub?) -> ProfileIdentityStub? {
        guard case .profile(let id) = source else { return stub }
        return knownIdentity(id, stub)
    }

    public func invalidateGallery(of author: ProfileID) {
        cache.removeGallery(for: author)
    }

    public func makeProfileViewController(for profileID: ProfileID, identityStub: ProfileIdentityStub?) -> UIViewController {
        makeRoutedProfileViewController(source: .profile(profileID), lookup: nil, identityStub: identityStub)
    }

    public func makeProfileViewController(
        resolving reference: ProfileReference,
        lookup: @escaping ProfileLookingUp
    ) -> UIViewController {
        // The same screen as an author's profile, on the same skeleton: only
        // the id it loads arrives a round trip later (#800).
        makeRoutedProfileViewController(source: .lookup(reference), lookup: lookup, identityStub: nil)
    }

    private func makeRoutedProfileViewController(
        source: ProfileViewModel.Source,
        lookup: ProfileLookingUp?,
        identityStub: ProfileIdentityStub?
    ) -> UIViewController {
        // Idempotent: the cache hears the follow channel from the first
        // routed profile on (the channel is set after this builder is made).
        cache.observe(followEvents)
        let known = identity(of: source, stub: identityStub)
        let viewModel = ProfileViewModel(
            repository: repository,
            mapFavorites: mapFavorites,
            reporting: reporting,
            gallery: gallery,
            galleryPreferences: galleryPreferences,
            source: source,
            router: router,
            cache: cache,
            followEvents: followEvents,
            lookup: lookup,
            justPublished: justPublished,
            // A routed profile can be the viewer's own (a link to it).
            postDeleted: onPostDeleted
        )
        viewModel.identity = known
        let controller = ProfileViewController(
            viewModel: viewModel,
            imagePipeline: imagePipeline,
            videoPlayback: videoPlayback,
            makeGridPage: gridPageFactory,
            presence: presence,
            shareTargeting: shareTargeting,
            onLogout: nil,
            makeRelationshipsViewController: makeRelationshipsFactory(),
            identityStub: known,
            // `isOwnProfile` follows the view model's source: a routed
            // profile is read as someone's page, even the viewer's (#2232).
            channels: makeChannelsModel(isOwnProfile: viewModel.isOwnProfile),
            viewerEvents: viewerEvents
        )
        controller.feedHero = openFeedHero
        controller.staking = makeCardStaking()
        controller.commentFollows = commentFollows
        return controller
    }

    public func viewerAvatarImage() async -> UIImage? {
        guard let url = (try? await repository.currentUserProfile())?.avatarURL else { return nil }
        return try? await imagePipeline.image(for: url, size: .avatar)
    }
}
