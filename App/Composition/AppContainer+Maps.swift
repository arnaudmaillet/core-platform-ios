import CacheKit
import Connect
import ChatInterface
import CoreContracts
import CoreModels
import CoreNavigation
#if DEBUG
import DebugDashboard
#endif
import CoreStorage
import EmoteKit
import FeedInterface
import Foundation
import LaunchArguments
import LocalStore
import Maps
import MapsInterface
import MediaCore
import MediaPlayback
import MediaUI
import OSLog
import PlaceInterface
import ProfileData
import SettingsInterface
import UIKit
import Wallet

// Maps (#2375): the map's repositories and builder, the countries, the baked
// icon and preview catalogues, and the mock's animated avatars. Its properties
// are declared in `AppContainer.swift`, since an extension holds no stored
// property; they are built here.
extension AppContainer {
    func makeMapsRepository() -> GeoDiscoveryRepository {
        GeoDiscoveryRepository(
            geoClient: GeoDiscovery_V1_GeoDiscoveryServiceClient(client: authenticatedRPCClient),
            // counter.v1, so each tile's pins carry their LIKE counts and a
            // cluster can wear its most popular member's face.
            counterClient: Counter_V1_CounterServiceClient(client: authenticatedRPCClient)
        )
    }

    func makeMapsFavoritesRepository() -> MapFavoritesRepository {
        MapFavoritesRepository(
            socialGraphClient: SocialGraph_V1_SocialGraphServiceClient(client: authenticatedRPCClient),
            profileClient: Profile_V1_ProfileServiceClient(client: authenticatedRPCClient)
        )
    }

    /// What the map asks of a country: with `-economy`, what the account
    /// opened; while the economy is paused (#3097), every country is open, to
    /// members and guests, on the mock and on the fleet. (Until
    /// backend#1013, the fleet still withholds some countries' posts: the
    /// country is open there, without them.)
    var mapCountryAccess: (any CountryAccess)? {
        Economy.isOn ? countryAccess : OpenCountryAccess(locator: currentCountry)
    }

    /// The countries' standings and unlocks: the mock's (`makeMockCountryAccess`),
    /// nil on a real backend, which carries no unlocks yet, and while the
    /// economy is paused (#3097): nothing reads, seeds or lists the unlocks,
    /// and there is no Shop to sell them.
    func makeCountryAccess() -> CountryAccessService? {
        guard Economy.isOn else { return nil }
        #if MOCK_BACKEND
        if environment == .mock { return makeMockCountryAccess() }
        #endif
        return nil
    }

    func makeCurrentCountry() -> CurrentCountryProvider {
        CurrentCountryProvider(
            // Only the country the server grants opens (B10): it checks the code
            // against the network's GeoIP country.
            verifier: GeoCountryAccessVerifier(
                geoClient: GeoDiscovery_V1_GeoDiscoveryServiceClient(client: authenticatedRPCClient)
            )
        )
    }

    /// The composers' "On the map" choice (#3102): the map's own posts,
    /// borders and position, and the posting profile's Location Sharing.
    func makePostPlaceChoosers() -> any PostPlaceChooserBuilding {
        PostPlaceChooserFactory(dependencies: .init(
            repository: mapsRepository,
            dressPins: mapsBuilder.dressPins,
            imagePipeline: imagePipeline,
            iconCatalog: Self.mapIconProvider,
            previewCatalog: Self.mapPreviewProvider,
            locator: currentCountry,
            areas: Self.postPlaceAreas,
            defaults: postPlaceDefaults,
            // The same ceilings the publish reads (`PostPlaceGate`), so the
            // row says what will be sent.
            rules: { [profileRepository, teenProtections, environment] in
                guard let sharing = try? await profileRepository.locationSharing() else { return nil }
                return PostPlaceRules(
                    isMinor: teenProtections.isMinor, isCityLevel: sharing.cityLevel, isGhost: sharing.ghost,
                    serverKeepsLevels: environment.isMock
                )
            },
            firstRules: { [teenProtections, environment] in
                PostPlaceRules(
                    isMinor: teenProtections.isMinor, isCityLevel: false, isGhost: false,
                    serverKeepsLevels: environment.isMock
                )
            },
            analyticsConsent: { [accountRepository] in await Self.analyticsConsent(from: accountRepository) },
            viewerEvents: viewerEvents,
            makeLocationSharing: { [unowned self] in self.settingsFeature.makeLocationSharingViewController() }
        ))
    }

    func makeMapsFeature() -> MapsFeatureBuilder {
        let standIns = mapStandIns()
        return MapsFeatureBuilder(dependencies: .init(
            repository: mapsRepository,
            // The row's people, a page at a time (#2712): no endpoint pages
            // them yet (arnaudmaillet/core-platform-backend#1000), so the
            // follow graph paged on the device — the mock's on the mock — in
            // the row's order, most active on the map first.
            rowPeople: MapRowPeopleOverGraph(graph: mapsFavoritesRepository, activity: standIns.authorPosts),
            // A follow made anywhere shows in the row at once (#2712).
            followEvents: followGraphEvents,
            imagePipeline: imagePipeline,
            videoPlayback: mapsVideoPlayback,
            feedFeature: { [unowned self] in self.feedFeature },
            openProfile: { [unowned self] id, stub in
                self.router.route(to: .profile(id, stub: stub))
            },
            openConversation: { [unowned self] id, stub in
                self.router.route(to: .messageUser(id, stub: stub))
            },
            // A showcase's pin opens the channel itself (#3053).
            openChannel: { [unowned self] opening in
                self.router.route(to: .channel(opening))
            },
            makeChannel: { [unowned self] opening in
                self.chatFeature.makeFlownChannelViewController(opening: opening)
            },
            openPlace: { [unowned self] link, since in
                self.router.route(to: .place(link, since: since))
            },
            // How many posts each city and country holds (#3103): the
            // server's to count (arnaudmaillet/core-platform-backend#1014),
            // so the mock's alone — a real build shows names, never a number.
            placeCounting: standIns.placeCounting,
            // Where a person's posts stand across the whole map (#2703): no
            // endpoint answers it yet (arnaudmaillet/core-platform-backend#999),
            // so the mock's placements by author, and nothing on the fleet.
            authorPosts: standIns.authorPosts,
            // Mock mode only: fleet pins are real posts and must never wear the
            // stand-in place catalog, however the flag reads.
            seedsMockPlaces: environment.isMock && Self.seedsMapPlaces,
            // Same rule, same reason: a text marker wears its author's face, and
            // the wire has no author to give it
            // (`dev/issues/BACKEND_MAP_PIN_AUTHOR.md`). The mock knows the
            // authorship `RadarPin` omits, so it can answer here; on the fleet this
            // is empty and the marker keeps the glyph.
            mockAuthorAvatars: standIns.authorAvatars,
            // Same rule again, one field further out: a TEXT-ONLY post may carry an
            // animated icon, and the wire has no `icon_id` to give it
            // (`dev/issues/BACKEND_ANIMATED_PIN_ICONS.md`, proposed field 12). The
            // mock knows which posts are text-only; on the fleet this is empty and
            // the marker keeps the author's face. The icon is an EMOTE — the one the
            // caption carries — resolved by `mapIcons` (see `EmoteMapIcons`).
            mockAnimatedIcons: standIns.animatedIcons,
            // Baked previews of a media post's own footage — the decode-free
            // alternative to a player, and the ONLY animated media the map can show
            // without a network: the sheets are in the app bundle, so unlike live
            // playback they owe nothing to `-rich-media`, whose absence leaves every
            // media post pointing at an unplayable `mock://video/...`.
            //
            // No longer behind a launch argument. It was, while the memory cost was
            // an open question; it is now measured. 24 distinct sheets are 4.8 MB on
            // the wire and 65.0 MB if every one were resident at once, against a
            // 64 MB byte-budgeted cache — so full variety GUARANTEES eviction, and
            // eviction was measured holding at 7-9 resident (19.0-24.4 MB) across
            // every run including a 464-marker field. The worst case measured 144
            // markers with 80 sheets advancing at a locked 60fps, and the animation
            // itself costs +1.6 ms of frame mean against animating nothing at all.
            mockPreviewSheets: standIns.previewSheets,
            // ⚠️ The ids above are always handed out, even when the provider
            // handed to the map cannot honour them. That is the whole point of
            // `-map-icons-unavailable`: seeding from an empty catalogue would give
            // no pin an icon id at all, so no marker would wear `.icon` and the
            // fallback would never run — the flag would prove the opposite of what
            // it claims. Here the pins carry ids and the catalogue answers nothing,
            // which is exactly a fleet build, an evicted asset, or a decode that
            // failed.
            iconCatalog: Self.mapIconProvider,
            previewCatalog: Self.mapPreviewProvider,
            countryAccess: mapCountryAccess,
            stakePacks: stakePacks,
            profileItems: profileItems,
            // The viewer's new post is on the map at once (#3108).
            justPublished: justPublishedPosts,
            // A guest has no people: no favourites dock, no Friends / Following.
            isMember: { [unowned self] in self.memberGate.isMember },
            // 13–17: the map's reader is finite (#2926).
            isMinor: { [unowned self] in self.teenProtections.isMinor },
            locator: currentCountry,
            // Mapbox's telemetry follows it (#2614).
            analyticsConsent: { [accountRepository] in await Self.analyticsConsent(from: accountRepository) },
            // The pins of the last viewports, so a cold start opens the map on
            // its markers (#893).
            localStore: localStore,
            // The map's own stores are the active profile's (#2376).
            storageScope: storageScope,
            // A face's Report and Block (#2928): the app's own —
            // the report the feed files, the block a profile makes.
            reporting: profileReportRepository,
            blocking: { [profileRepository] id in try await profileRepository.setBlocked(true, for: id) },
            soundChoice: soundChoice,
            usage: mapUsage
        ))
    }

    /// The map's usage measure (#2935): until
    /// arnaudmaillet/core-platform-backend#1008 lands, the events stay on the
    /// device in debug builds only — with the account's analytics consent,
    /// read again at every session — and nothing is recorded in Release.
    func makeMapUsage() -> any MapUsageRecording {
        #if DEBUG
        MapUsageRecorder(
            consent: { [accountRepository] in await Self.analyticsConsent(from: accountRepository) },
            defaults: .standard, scope: storageScope, now: { Date() }, calendar: .current
        )
        #else
        MapUsageOff()
        #endif
    }

    #if DEBUG
    /// The debug dashboard's "Map usage" (#2935): the session's numbers live,
    /// flag on vs off, and the export.
    func makeMapUsageDebugEntry() -> DebugDashboard.Entry? {
        (mapUsage as? MapUsageRecorder).map(MapUsagePanel.entry(for:))
    }

    /// The debug dashboard's "Map: face corner" (#2949): the slider for k,
    /// until the owner picks one.
    func makeMapFaceCornerDebugEntry() -> DebugDashboard.Entry {
        MapFaceCornerPanel.entry
    }

    /// The debug dashboard's "Map: style" (#3267).
    func makeMapStyleDebugEntry() -> DebugDashboard.Entry {
        MapStylePanel.entry
    }

    /// The base map's look when it is not the shipped one, for a bug report.
    var customMapLook: String? { MapStylePanel.customLook }

    /// The debug dashboard's "Map: teaching" (#2940): the edge zoom hint's
    /// "shown once" marks, and their reset.
    func makeMapTeachingDebugEntry() -> DebugDashboard.Entry {
        MapTeachingPanel.entry()
    }

    /// The debug dashboard's "Map: debug overlay" (#2981): the overlay's
    /// layers over the map, the freeze, the event log's export.
    func makeMapDebugOverlayEntry() -> DebugDashboard.Entry {
        MapDebugOverlayPanel.entry
    }
    #endif

    /// Whether the account gave its analytics consent: false for a guest (no
    /// account to read) and when the record cannot be read — no usage data
    /// leaves without a yes.
    nonisolated static func analyticsConsent(from account: any AccountConsentManaging) async -> Bool {
        do {
            return try await account.consents().analytics.isGiven
        } catch {
            let reason = String(describing: error)
            Logger(subsystem: "cn.wynn.core-platform-ios", category: "maps")
                .info("analytics consent not read, map telemetry off: \(reason, privacy: .public)")
            return false
        }
    }

    #if DEBUG
    /// `-map-icons-unavailable` / `-map-previews-unavailable`: keep the ids,
    /// break the resolution. The floor under an icon face is invisible in a
    /// screenshot of a healthy build, so without these it is only ever pinned by
    /// unit tests.
    static let iconsUnavailable =
        LaunchArgument.mapIconsUnavailable.isPassed()
    static let previewsUnavailable =
        LaunchArgument.mapPreviewsUnavailable.isPassed()
    /// A manifest that does not exist. `AnimatedIconCatalog` answers an absent
    /// manifest with an empty table rather than trapping, so every lookup misses
    /// and every async resolve throws — the real failure path, not a stub.
    private static let unavailableIconCatalog =
        AnimatedIconCatalog(manifest: "mapicons-deliberately-absent")
    /// `-maps-baked-icons`: text posts wear the baked catalogue's icons, the
    /// decomposed placeholders included — see `mockAnimatedIcons`.
    static let wearsBakedIcons =
        LaunchArgument.mapsBakedIcons.isPassed()
    #else
    static let wearsBakedIcons = false
    static let iconsUnavailable = false
    static let previewsUnavailable = false
    #endif

    /// Animated avatars (#1358, #1444): the app's one sheet cache, built
    /// with its resolver and held by the image pipeline (#2506). On the mock,
    /// the sheets of the authors it declares animated (about half), baked
    /// from the map's clip previews in the geometry the backend is asked to
    /// bake (core-platform-backend#945, #948). An animated avatar has no
    /// photo. Off the mock, none until the sheet rendition ships.
    func makeAnimatedAvatars() -> AnimatedAvatars {
        AnimatedAvatars(resolver: animatedAvatarResolver)
    }

    private var animatedAvatarResolver: (any AnimatedAvatarResolving)? {
        #if MOCK_BACKEND
        guard environment == .mock, !Self.previewsUnavailable else { return nil }
        return mockAnimatedAvatarResolver()
        #else
        return nil
        #endif
    }

    /// Baked from real clips by `Tools/IconBaker` — 24 frames at a 172px cell,
    /// which is the 56pt media face at @3x plus the contract's 2px gutter.
    static let mapPreviewCatalog = AnimatedIconCatalog(
        manifest: "mappreviews",
        // ⚠️ 64 MB, not the icons' 24. A preview is 2.71 MB resident against an
        // icon's 0.07 — a shared budget would let the dear one evict the cheap
        // one on every pan. Nineteen previews is 51.5 MB, so this is sized to
        // hold the measured field rather than to a round number.
        memoryBudgetMB: 64,
        // Cut from posts' clips: feed media, not a UI asset (#971). Goes with
        // the feed under memory pressure, ahead of the icons.
        priorityClass: .standard
    )

    /// The baked animated-icon catalogue that ships in the app bundle.
    ///
    /// A stand-in for the CDN the contract describes: production fetches these
    /// by URL from `AnimatedIcon.still_url` / `sheet_url`. Built by
    /// `Tools/IconBaker` — 16 decomposed stills and 5 sheets baked from real
    /// GIFs, every step an integer multiple of a 30 fps base so the whole
    /// catalogue changes on ONE grid.
    static let mapIconCatalog = AnimatedIconCatalog(manifest: "mapicons")

    /// Hands the map's baked icon catalogue to EmoteKit, for the house emotes
    /// drawn from it (`:lol:`, `:blush:`). The map's own catalogue, so nothing
    /// is bundled twice; EmoteKit keeps a matted copy of each sheet it uses
    /// (`EmoteIconMatte` lifts the white paper off). Until this runs those
    /// emotes stay on their stand-in emoji.
    @MainActor
    static func configureEmotes() {
        EmoteEngine.shared.iconCatalog = mapIconCatalog
    }

    /// What the map's markers wear as icon faces: emotes, through EmoteKit,
    /// over the baked catalogue — see `EmoteMapIcons`.
    private static let mapIcons = EmoteMapIcons(catalogue: mapIconCatalog)

    /// `mapIcons`, or under `-map-icons-unavailable` a catalogue that resolves
    /// nothing.
    private static var mapIconProvider: any AnimatedIconProviding {
        #if DEBUG
        if iconsUnavailable { return unavailableIconCatalog }
        #endif
        return mapIcons
    }

    /// `mapPreviewCatalog`, or under `-map-previews-unavailable` a catalogue
    /// that resolves nothing. The map's markers and a shared gallery's video
    /// tiles (#2820) play from it.
    static var mapPreviewProvider: AnimatedIconCatalog {
        #if DEBUG
        if previewsUnavailable { return unavailableIconCatalog }
        #endif
        return mapPreviewCatalog
    }

    /// What the mock knows that the wire does not carry yet (`MapStandIns`):
    /// the mock's own (`mockMapStandIns`), none on a real backend.
    private func mapStandIns() -> MapStandIns {
        #if MOCK_BACKEND
        if environment == .mock { return mockMapStandIns() }
        #endif
        return MapStandIns()
    }
}

/// The map's stand-ins for fields the wire does not carry yet, which only the
/// mock can answer (#2391: built by `mockMapStandIns`, empty off the mock).
struct MapStandIns {
    /// A text marker's author face (`dev/issues/BACKEND_MAP_PIN_AUTHOR.md`).
    var authorAvatars: [PostID: URL] = [:]
    /// A text-only post's animated icon (`dev/issues/BACKEND_ANIMATED_PIN_ICONS.md`).
    var animatedIcons: [PostID: String] = [:]
    /// A media post's baked preview sheet.
    var previewSheets: [PostID: String] = [:]
    /// Where each person's posts stand (#2703, backend#999).
    var authorPosts: any MapAuthorPostLocating = MapAuthorPostsUnavailable()
    /// How many posts each place holds (#3103, backend#1014).
    var placeCounting: any MapPlaceCounting = MapPlaceCountsUnavailable()
}
