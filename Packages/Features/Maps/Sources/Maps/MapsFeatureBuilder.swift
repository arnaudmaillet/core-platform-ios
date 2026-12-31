import CoreLocation
import CoreModels
import CoreNavigation
import CoreStorage
import FeedInterface
import LaunchArguments
import LocalStore
import MapsInterface
import MediaCore
import MediaPlayback
import MediaUI
import PlaceInterface
import UIKit
import WalletInterface

/// The Maps feature's entry point, resolved by the composition root and
/// consumed through `MapsFeatureBuilding` by the app shell.
@MainActor
public struct MapsFeatureBuilder: MapsFeatureBuilding {
    /// Everything the map needs, handed in by the composition root (#2375):
    /// each collaborator the app always wires is required, so forgetting one
    /// fails to compile. The optionals are absent in production on the fleet
    /// (the shop and the country access are the mock's) or when the device
    /// store can't be opened.
    public struct Dependencies {
        /// The tiles' pins and clusters.
        public var repository: any GeoDiscoveryProviding
        /// Where the row reads its people, a page at a time (#2712): the
        /// follow graph paged on the device (`MapRowPeopleOverGraph`) until
        /// arnaudmaillet/core-platform-backend#1000.
        public var rowPeople: any MapRowPeopleSource
        /// The app's one follow channel: a follow made anywhere shows in the
        /// row at once, an unfollow takes the person out (#2712).
        public var followEvents: FollowGraphEvents
        public var imagePipeline: ImagePipeline
        /// A Maps-dedicated player pool (separate from the feed's) for the
        /// live pin previews, so the two surfaces never contend.
        public var videoPlayback: VideoPlaybackController
        /// Resolves the feed builder lazily, so the map can expand a
        /// pin/cluster into the shared snap feed without the composition root
        /// ordering the two features.
        public var feedFeature: () -> any FeedFeatureBuilding
        /// Fires the app's profile destination for a person the map surfaces
        /// (the sub-filter sheet's Profile swipe). Injected rather than
        /// imported so Maps keeps knowing nothing about routes or the Profile
        /// feature.
        public var openProfile: (ProfileID, ProfileIdentityStub?) -> Void
        /// Fires the app's message-this-person destination (the sub-filter
        /// pill menu's Send Message). Injected for the same reason as
        /// `openProfile`.
        public var openConversation: (ProfileID, ProfileIdentityStub?) -> Void
        /// Fires the app's channel destination for a showcase's pin (#3053):
        /// the channel's own thread, not the post about it. Injected for the
        /// same reason as `openProfile`: Maps knows nothing of Messages.
        public var openChannel: (ChannelOpening) -> Void
        /// That same thread, for the map to fly out of the pin (#3229). For
        /// a member: a guest goes through `openChannel`, which asks them in.
        public var makeChannel: (ChannelOpening) -> UIViewController
        /// Fires the app's place page for a favourite place (the row's long
        /// press, #2703). Injected for the same reason as
        /// `openProfile`. With a date, the page lists the posts published
        /// from then on: the ones the centre label counted (#3103).
        public var openPlace: (PlaceLink, _ since: Date?) -> Void
        /// How many posts each city and country holds (#3103): the mock's
        /// until backend#1014; on the fleet, `MapPlaceCountsUnavailable`.
        public var placeCounting: any MapPlaceCounting
        /// Where a person's posts stand across the whole map (#2703): the
        /// flight to their most active group and the row's order. The
        /// mock's placements by author until backend#999; on the fleet,
        /// `MapAuthorPostsUnavailable`.
        public var authorPosts: any MapAuthorPostLocating
        /// Whether tile responses are decorated with the DEBUG place catalog
        /// (`MapMockPlaces`) — the semantic city/country clusters. The
        /// composition root passes its one `seedsMapPlaces` decision here AND
        /// to the mock backend's seeding, so the pins that arrive and the
        /// ladders they wear always agree; false keeps the pins
        /// identity-clean. Release builds ignore it — the catalog does not
        /// exist there.
        public var seedsMockPlaces: Bool
        /// Each mock post's author avatar, keyed by post id — the stand-in for
        /// the author `RadarPin` does not carry. Empty off the mock.
        public var mockAuthorAvatars: [PostID: URL]
        /// Baked animated icons, keyed by post id — text-only posts only.
        ///
        /// Same shape of absence as `mockAuthorAvatars`: `RadarPin` carries no
        /// `icon_id` yet (`dev/issues/BACKEND_ANIMATED_PIN_ICONS.md` proposes
        /// field 12), so mock mode supplies what the wire cannot and
        /// production leaves it empty.
        public var mockAnimatedIcons: [PostID: String]
        /// Baked preview sheets, keyed by post id — MEDIA posts only. Empty
        /// off the mock.
        public var mockPreviewSheets: [PostID: String]
        /// What the markers wear as icon faces.
        public var iconCatalog: any AnimatedIconProviding
        /// The media markers' baked previews.
        public var previewCatalog: AnimatedIconCatalog
        /// Which countries the account has unlocked — see `CountryAccess`.
        /// Every country open while the economy is paused (#3097). Nil: no
        /// country access at all, every country opens and none is sold.
        public var countryAccess: (any CountryAccess)?
        /// What the Shop's Boosts sells — see `StakePackSelling`. Nil on the
        /// fleet, like the shop itself: none is sold.
        public var stakePacks: (any StakePackSelling)?
        /// What the Shop's Profile shelf sells (#944). Nil on the fleet, like
        /// the shop itself: none is sold.
        public var profileItems: (any ProfileItemSelling)?
        /// The viewer's posts published here, before the tiles hold them
        /// (#3108): on the map at once.
        public var justPublished: JustPublishedPosts
        /// Whether the viewer has an account. A guest has no people: no
        /// favourites dock, no Friends / Following rows.
        public var isMember: @MainActor () -> Bool
        /// Whether the viewer is 13–17 (`TeenProtections.isMinor`): their
        /// reader from the map is finite (#2926).
        public var isMinor: @MainActor () -> Bool
        /// Where the device is, for the location arrow and the "See posts
        /// around you" card.
        public var locator: any CurrentCountryLocating
        /// Whether the viewer gave the account's analytics consent (Settings →
        /// Consents): Mapbox's telemetry follows it (#2614). False for a
        /// guest, or when it cannot be read.
        public var analyticsConsent: @Sendable () async -> Bool
        /// The device store (#893): the map opens on the pins of its last
        /// viewports at a cold start. Nil when the device store can't be
        /// opened: the map stays in memory only.
        public var localStore: LocalStore?
        /// The app's one storage scope (#2376): the map's own stores — the
        /// followed places, the people rails, the dock — are the active
        /// profile's.
        public var storageScope: StorageScope
        /// A face's Report (#2928): the post's report, as the
        /// feed files it. Nil: no Report.
        public var reporting: (any ContentReporting)?
        /// A face's Block (#2928): the author blocked, as their
        /// profile blocks them. Nil: no Block.
        public var blocking: (@MainActor (ProfileID) async throws -> Void)?
        /// The viewer's sound choice (#2929): the speaker on the heard face.
        public var soundChoice: SoundChoice
        /// Where the map's usage goes (#2935): the
        /// on-device recorder in debug builds, `MapUsageOff` in Release.
        public var usage: any MapUsageRecording

        public init(
            repository: any GeoDiscoveryProviding,
            rowPeople: any MapRowPeopleSource,
            followEvents: FollowGraphEvents,
            imagePipeline: ImagePipeline,
            videoPlayback: VideoPlaybackController,
            feedFeature: @escaping () -> any FeedFeatureBuilding,
            openProfile: @escaping (ProfileID, ProfileIdentityStub?) -> Void,
            openConversation: @escaping (ProfileID, ProfileIdentityStub?) -> Void,
            openChannel: @escaping (ChannelOpening) -> Void,
            makeChannel: @escaping (ChannelOpening) -> UIViewController,
            openPlace: @escaping (PlaceLink, _ since: Date?) -> Void,
            placeCounting: any MapPlaceCounting,
            authorPosts: any MapAuthorPostLocating,
            seedsMockPlaces: Bool,
            mockAuthorAvatars: [PostID: URL],
            mockAnimatedIcons: [PostID: String],
            mockPreviewSheets: [PostID: String],
            iconCatalog: any AnimatedIconProviding,
            previewCatalog: AnimatedIconCatalog,
            countryAccess: (any CountryAccess)?,
            stakePacks: (any StakePackSelling)?,
            profileItems: (any ProfileItemSelling)?,
            justPublished: JustPublishedPosts,
            isMember: @escaping @MainActor () -> Bool,
            isMinor: @escaping @MainActor () -> Bool,
            locator: any CurrentCountryLocating,
            analyticsConsent: @escaping @Sendable () async -> Bool,
            localStore: LocalStore?,
            storageScope: StorageScope,
            reporting: (any ContentReporting)?,
            blocking: (@MainActor (ProfileID) async throws -> Void)?,
            soundChoice: SoundChoice,
            usage: any MapUsageRecording
        ) {
            self.reporting = reporting
            self.blocking = blocking
            self.repository = repository
            self.rowPeople = rowPeople
            self.followEvents = followEvents
            self.imagePipeline = imagePipeline
            self.videoPlayback = videoPlayback
            self.feedFeature = feedFeature
            self.openProfile = openProfile
            self.openConversation = openConversation
            self.openChannel = openChannel
            self.makeChannel = makeChannel
            self.openPlace = openPlace
            self.placeCounting = placeCounting
            self.authorPosts = authorPosts
            self.seedsMockPlaces = seedsMockPlaces
            self.mockAuthorAvatars = mockAuthorAvatars
            self.mockAnimatedIcons = mockAnimatedIcons
            self.mockPreviewSheets = mockPreviewSheets
            self.iconCatalog = iconCatalog
            self.previewCatalog = previewCatalog
            self.countryAccess = countryAccess
            self.stakePacks = stakePacks
            self.profileItems = profileItems
            self.justPublished = justPublished
            self.isMember = isMember
            self.isMinor = isMinor
            self.locator = locator
            self.analyticsConsent = analyticsConsent
            self.localStore = localStore
            self.storageScope = storageScope
            self.soundChoice = soundChoice
            self.usage = usage
        }
    }

    private let repository: any GeoDiscoveryProviding
    private let rowPeople: any MapRowPeopleSource
    private let followEvents: FollowGraphEvents
    private let imagePipeline: ImagePipeline
    private let videoPlayback: VideoPlaybackController
    private let feedFeature: () -> any FeedFeatureBuilding
    private let openProfile: (ProfileID, ProfileIdentityStub?) -> Void
    private let openConversation: (ProfileID, ProfileIdentityStub?) -> Void
    private let openChannel: (ChannelOpening) -> Void
    private let makeChannel: (ChannelOpening) -> UIViewController
    private let openPlace: (PlaceLink, _ since: Date?) -> Void
    private let placeCounting: any MapPlaceCounting
    private let authorPosts: any MapAuthorPostLocating
    /// The map's favourites (#2703), people and places in one list, shared
    /// with whatever else adds to it — a profile's menu, a place page. Built
    /// here (not injected) because the state it owns is the map's own: no
    /// service vends a favourites list, so the device is the only place it
    /// has ever lived. Handed OUT through `profileFavorites` so the
    /// composition root can give the same instance to another feature.
    private let favorites: MapFavoritesStore
    /// Whose map posts the viewer has seen (#2813), on the device.
    private let seenPeople: MapSeenPeopleStore
    /// Which map posts the viewer has seen and watched (#2926).
    private let seenPosts: MapSeenPosts
    /// The map's visits (#2938): what each opening decides from.
    private let visits: MapVisits
    /// The face menu's corrections, report and block (#2928).
    private let corrections: MapFaceCorrections
    private let reporting: (any ContentReporting)?
    private let blocking: (@MainActor (ProfileID) async throws -> Void)?
    /// The interface-typed seam the composition root hands to other features.
    public var profileFavorites: any MapProfileFavoriting { favorites }
    /// Whether a person has posts on the map (#2713): the search's "View on
    /// map" asks before it leaves. The locator the map's selection reads.
    public var presence: any MapPresenceChecking { MapPresenceOverAuthorPosts(authorPosts: authorPosts) }

    private let countryAccess: (any CountryAccess)?
    private let locator: any CurrentCountryLocating
    private let stakePacks: (any StakePackSelling)?
    private let profileItems: (any ProfileItemSelling)?
    private let justPublished: JustPublishedPosts
    private let isMember: @MainActor () -> Bool
    private let isMinor: @MainActor () -> Bool
    /// Names the places at the seams (#2927).
    private let areaNamer: any MapAreaNaming
    private let analyticsConsent: @Sendable () async -> Bool
    private let soundChoice: SoundChoice
    private let usage: any MapUsageRecording
    /// "Your posts show at neighbourhood level", once per account (#2930).
    private let precisionNotice: MapPrecisionNotice
    /// One for the app's lifetime: every map the builder makes reads and
    /// folds into the same stored pins.
    private let pinsCache: MapPinsLocalCache?
    /// The dock's and the rows' people on the device (#1776).
    private let peopleCache: MapPeopleLocalCache?

    public init(dependencies: Dependencies) {
        let storageScope = dependencies.storageScope
        let localStore = dependencies.localStore
        self.pinsCache = localStore.map(MapPinsLocalCache.init(store:))
        self.peopleCache = localStore.map(MapPeopleLocalCache.init(store:))
        self.justPublished = dependencies.justPublished
        self.isMember = dependencies.isMember
        self.isMinor = dependencies.isMinor
        self.areaNamer = MapboxAreaNamer(token: MapboxAreaNamer.bundleToken())
        self.analyticsConsent = dependencies.analyticsConsent
        self.soundChoice = dependencies.soundChoice
        self.usage = dependencies.usage
        self.locator = dependencies.locator
        self.countryAccess = dependencies.countryAccess
        self.stakePacks = dependencies.stakePacks
        self.profileItems = dependencies.profileItems
        self.iconCatalog = dependencies.iconCatalog
        self.previewCatalog = dependencies.previewCatalog
        self.repository = dependencies.repository
        self.rowPeople = dependencies.rowPeople
        self.followEvents = dependencies.followEvents
        self.imagePipeline = dependencies.imagePipeline
        self.videoPlayback = dependencies.videoPlayback
        self.feedFeature = dependencies.feedFeature
        self.openProfile = dependencies.openProfile
        self.openConversation = dependencies.openConversation
        self.openChannel = dependencies.openChannel
        self.makeChannel = dependencies.makeChannel
        self.openPlace = dependencies.openPlace
        self.placeCounting = dependencies.placeCounting
        self.authorPosts = dependencies.authorPosts
        self.favorites = MapFavoritesStore(scope: storageScope)
        self.seenPeople = MapSeenPeopleStore(scope: storageScope)
        self.seenPosts = MapSeenPosts(scope: storageScope)
        self.visits = MapVisits(scope: storageScope)
        self.corrections = MapFaceCorrections(scope: storageScope)
        self.reporting = dependencies.reporting
        self.blocking = dependencies.blocking
        self.precisionNotice = MapPrecisionNotice(scope: storageScope)
        #if DEBUG
        favorites.resetIfAsked()
        #endif
        #if DEBUG || LOAD_SUITE
        // ⚠️ ONE DECORATION, TWO STAND-INS, and both are the same shape of
        // absence: `RadarPin` carries neither a place (`BACKEND_GAPS` §18) nor
        // an author (`dev/issues/BACKEND_MAP_PIN_AUTHOR.md`), so mock mode
        // supplies each from what the mock dataset knows and production leaves
        // both nil. Folded into one closure so a pin is decorated once.
        let places = dependencies.seedsMockPlaces
        let avatars = dependencies.mockAuthorAvatars
        let icons = dependencies.mockAnimatedIcons
        let previews = dependencies.mockPreviewSheets
        if places || !avatars.isEmpty || !icons.isEmpty || !previews.isEmpty {
            self.placeDecoration = { pins in
                let tagged = places ? MapMockPlaces.decorate(pins) : pins
                return tagged.map { pin in
                    // TEXT ONLY, both of them, and the guard is here rather
                    // than in the seed so a caller cannot hand in a media post
                    // by accident. A media pin has a cover; a second answer to
                    // "what is this" painted over it is not a feature.
                    // A MEDIA pin gets a preview of its own footage; a TEXT pin
                    // gets an icon or an avatar. The two populations are
                    // disjoint by construction, which is what stops a marker
                    // ever carrying both.
                    guard pin.isText else {
                        let base = pin.postID.rawValue.split(separator: "#").first.map(String.init)
                        let sheet = previews[pin.postID]
                            ?? base.flatMap({ previews[PostID($0)] })
                        #if DEBUG
                        // `-maps-log-sheets`: the ONE question four rounds of
                        // fixture archaeology never actually asked — does a
                        // sheet id reach this pin? The HUD's `sheets=` counts
                        // ADVANCING sheets, so it reads zero for a marker that
                        // is wearing one perfectly, and every conclusion drawn
                        // from it was unfounded.
                        if LaunchArgument.mapsLogSheets.isPassed() {
                            print("[sheet] \(pin.postID.rawValue) kind=\(pin.kind)"
                                  + " sheet=\(sheet ?? "nil") seeded=\(previews.count)")
                        }
                        #endif
                        guard let sheet else { return pin }
                        return pin.previewing(sheet)
                    }
                    var decorated = pin
                    let avatarBase = pin.postID.rawValue.split(separator: "#").first.map(String.init)
                    if let avatar = avatars[pin.postID]
                        ?? avatarBase.flatMap({ avatars[PostID($0)] }) {
                        decorated = decorated.wearing(avatar)
                    }
                    // The `#n` suffix is `-maps-mock-density`'s replication
                    // marker. Falling back to the base id is what lets a dense
                    // field wear icons at all — the seed is keyed by the ids the
                    // DATASET knows, and a clone is not one of them. Each copy
                    // still gets its own phase, because that comes from the full
                    // id, so a replicated field animates out of step rather than
                    // as one block.
                    let base = pin.postID.rawValue.split(separator: "#").first.map(String.init)
                    if let icon = icons[pin.postID]
                        ?? base.flatMap({ icons[PostID($0)] }) {
                        decorated = decorated.showing(icon)
                    }
                    return decorated
                }
            }
        } else {
            self.placeDecoration = { $0 }
        }
        #else
        self.placeDecoration = { $0 }
        #endif
    }

    /// What the view model runs over every tile response — the place
    /// decoration in DEBUG mock mode, identity everywhere else.
    private let placeDecoration: ([MapPin]) -> [MapPin]
    /// The same, for the "On the map" preview (#3102), which shows the map's
    /// own posts.
    public var dressPins: ([MapPin]) -> [MapPin] { placeDecoration }
    private let iconCatalog: any AnimatedIconProviding
    private let previewCatalog: AnimatedIconCatalog

    public func makeMapViewController() -> UIViewController {
        let feedFeature = feedFeature
        let map = MapsViewController(
            viewModel: MapsViewModel(
                repository: repository,
                decorate: placeDecoration,
                localCache: pinsCache,
                justPublished: justPublished
            ),
            rowPeople: rowPeople,
            followEvents: followEvents,
            favorites: favorites,
            seenPeople: seenPeople,
            imagePipeline: imagePipeline,
            iconCatalog: iconCatalog,
            previewCatalog: previewCatalog,
            videoPlayback: videoPlayback,
            // A marker's or a cluster's posts are everything it has: the feed
            // knows its last post is the end, and a swipe up there closes it
            // (#628).
            makeSnapFeed: { postIDs, onward in
                // The reader goes on past them (#2926).
                if let onward { return feedFeature().makeSnapFeedViewController(postIDs: postIDs, onward: onward) }
                return feedFeature().makeSnapFeedViewController(
                    postIDs: postIDs, ownsInteractiveDismissal: true, sourceIsComplete: true
                )
            },
            // The same feed, arrived at by the platform's own slide — what a
            // marker opens with under Reduce Motion. A complete set too (#674):
            // every route a marker opens by knows its last post is the end.
            // Every non-media marker opens this way since #2015. `beneath`
            // carries the semantic cluster's place page through, so a
            // text-faced city or country dismisses downward into it like a
            // media-faced one does.
            pushPlainSnapFeed: { postIDs, presenter, beneath, opening, onward in
                if let onward {
                    feedFeature().pushSnapFeed(postIDs: postIDs, from: presenter, onward: onward, opening: opening)
                    return
                }
                feedFeature().pushSnapFeed(
                    postIDs: postIDs, from: presenter, sourceIsComplete: true, beneath: beneath, opening: opening
                )
            },
            prewarm: { ids in await feedFeature().prewarmPosts(ids) },
            prewarmTextOpenings: { ids in feedFeature().prewarmTextOpenings(ids) },
            warmPlayback: { id, seconds in feedFeature().warmPlayback(of: id, at: seconds) },
            heardSound: { id in feedFeature().heardSound(of: id) },
            startHeardPlayback: { id in feedFeature().startHeardPlayback(of: id) },
            openProfile: openProfile,
            openConversation: openConversation,
            openChannel: openChannel,
            makeChannel: makeChannel,
            openPlace: openPlace,
            authorPosts: authorPosts,
            countryAccess: countryAccess,
            stakePacks: stakePacks,
            profileItems: profileItems,
            isMember: isMember,
            // Always: the locked guest map's card is its only way out, on
            // the fleet too, where there is no country access yet (#564).
            // Members there still see no location controls without it.
            locator: locator,
            soundChoice: soundChoice,
            precisionNotice: precisionNotice,
            homeTapNotice: MapHomeTapNotice()
        )
        // The dock's and the rows' people open on their last list (#1776).
        map.peopleCache = peopleCache
        // The usage measure (#2935).
        map.usage.recorder = usage
        // Who posted what (#2925): the posts themselves, as the feed holds
        // them — `RadarPin` carries no author.
        map.mvp.postAuthors = MapPostAuthors(load: { ids in
            MapPostAuthorsOverFeed.authors(await feedFeature().galleryPosts(ids))
        })
        let postAuthors = map.mvp.postAuthors
        postAuthors?.captionEdits = feedFeature().observeCaptionEdits { [weak postAuthors] id, text in
            postAuthors?.rewriteCaption(text, of: id)
        }
        map.mvp.seenPosts = seenPosts
        map.mvp.visits = visits
        map.mvp.isMinor = isMinor
        map.mvp.areaNamer = areaNamer
        map.mvp.places.counting = placeCounting
        map.mvp.corrections = corrections
        map.mvp.reporting = reporting
        map.mvp.blocking = blocking
        #if DEBUG
        map.mvp.mediaWall = MapMediaWallButton { feedFeature().makeMediaWall() }
        #endif
        // The row's stories (#2934): the posts the feed holds.
        map.mvp.galleryPosts = { ids in await feedFeature().galleryPosts(ids) }
        map.mvp.heldGalleryPost = { id in feedFeature().heldGalleryPost(id) }
        // Nothing plays on the map (`AvatarMotionPolicy`).
        map.traitOverrides.avatarMotionScreen = .map
        map.applyAnalyticsConsent(analyticsConsent)
        return map
    }
}

extension MapsFeatureBuilder {
    /// What a place's page wears beside its name: its country's round flag,
    /// LARGE (a city wears its country's, as its marker's border does), and
    /// its subtitle — a country's continent, a city's country; neither for a
    /// place in no country (at sea) — and its share link, for its QR code.
    static func placeIdentity(
        of place: MapPlace, countryCode: String, centre: CLLocationCoordinate2D? = nil, since: Date? = nil,
        favorites: MapFavoritesStore
    ) -> PlaceIdentity? {
        let country = CountryAtlas.shared.country(code: countryCode)
        let link = shareURL(of: place, countryCode: countryCode, centre: centre)
        return PlaceIdentity(
            flag: country.flatMap { FlagPalette.largeRoundFlag(for: $0.code) ?? FlagPalette.image(for: $0.code) },
            subtitle: country.map { place.kind == .country ? $0.continent : $0.name },
            shareURL: link,
            query: placeQuery(of: place, countryCode: countryCode, centre: centre), since: since,
            dockPin: link.map {
                dockPin(for: MapFavoritePlace(url: $0.absoluteString, name: place.name), store: favorites)
            }
        )
    }

    /// The place page's "Add to Map Favourites" (#1598, #2703), bound to the
    /// map's favourites: the place by its public link, the one identity every
    /// route agrees on.
    static func dockPin(
        for place: MapFavoritePlace, store: MapFavoritesStore
    ) -> ClusterGalleryFollowing {
        return ClusterGalleryFollowing(
            isFollowing: { store.contains(.place(place)) },
            toggle: { store.toggle(.place(place)) }
        )
    }

    /// The place as the server lists its posts (#643): a country by its code,
    /// a city by its marker's centre. Nil when neither is known (at sea).
    static func placeQuery(of place: MapPlace, countryCode: String, centre: CLLocationCoordinate2D?) -> PlaceQuery? {
        switch place.kind {
        case .country:
            return countryCode.isEmpty ? nil : .country(countryCode)
        case .city:
            return centre.map { .city(latitude: $0.latitude, longitude: $0.longitude) }
        }
    }

    /// A place's public web address (#985): what the server lists its posts
    /// by — a country's code, a city's point with its name — on
    /// `AppRoute.webHost` (`PlaceLink`). Never the mock's own `MapPlace.id`,
    /// which no other device or mode could open. Nil when the place has
    /// neither (at sea).
    static func shareURL(of place: MapPlace, countryCode: String, centre: CLLocationCoordinate2D?) -> URL? {
        placeLink(of: place, countryCode: countryCode, centre: centre)?.url
    }

    static func placeLink(of place: MapPlace, countryCode: String, centre: CLLocationCoordinate2D?) -> PlaceLink? {
        switch place.kind {
        case .country:
            return countryCode.isEmpty ? nil : .country(code: countryCode.uppercased())
        case .city:
            return centre.map {
                .city(latitude: $0.latitude, longitude: $0.longitude, name: place.name,
                      countryCode: countryCode.isEmpty ? nil : countryCode.uppercased())
            }
        }
    }

    /// A place's page opened from a link (#985): alone, its posts from the
    /// server page by page, its identity from the atlas — a country's name,
    /// flag and continent; a city's name, its country's flag and name. Nil
    /// for a country the atlas does not know.
    /// `since`: the posts published from then on alone, the ones the map's
    /// centre label counted (#3103); nil, all of them.
    /// `storageScope`: the app's one (#2376), whose profile's favourites the
    /// page's "Add to Map Favourites" writes.
    public static func placePage(
        for link: PlaceLink, since: Date? = nil, place placeFeature: any PlaceFeatureBuilding, storageScope: StorageScope
    ) -> UIViewController? {
        let place: MapPlace
        let countryCode: String
        let centre: CLLocationCoordinate2D?
        switch link {
        case .country(let code):
            guard let country = CountryAtlas.shared.country(code: code) else { return nil }
            place = MapPlace(id: "country:" + code.lowercased(), name: country.name, kind: .country)
            countryCode = code
            centre = nil
        case .city(let latitude, let longitude, let name, let code):
            place = MapPlace(id: "city:" + name.lowercased(), name: name, kind: .city)
            countryCode = code ?? ""
            centre = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
        guard let identity = placeIdentity(
            of: place, countryCode: countryCode, centre: centre, since: since,
            favorites: MapFavoritesStore(scope: storageScope)
        ) else { return nil }
        return placeFeature.makePlacePage(title: place.galleryTitle, identity: identity)
    }
}
