import CoreLocation
import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import FeedInterface
import LaunchArguments
import LocalStore
import MapsInterface
import MediaCore
import MediaPlayback
import MediaUI
import PlaceInterface
import PostGrid
import Transitions
import UIKit
import WalletInterface

/// The Home tab's surface: a full-bleed map (`MapCanvas`, Mapbox behind it) that re-queries lightweight pins whenever the user settles a
/// pan/zoom, and applies the result as a minimal identity diff so untouched
/// markers never flicker.
///
/// This VC is a thin dispatcher — the query, cancellation, and diffing live
/// in `MapsViewModel`; the region→viewport math lives in `MapViewport`; the
/// engine lives behind the canvas (#2611).
/// The pin-tap hero transition and the live-preview video pool arrive in Step B
/// (the `didSelect` and annotation-view seams are marked below).
final class MapsViewController: UIViewController {
    #if DEBUG
    /// `-maps-offer-country` ran (#1600).
    var didDebugOfferCountry = false
    #endif
    /// Internal (not private) only for the +QA hooks.
    let viewModel: MapsViewModel
    /// Where the row reads its people, a page at a time (#2712; the follow
    /// graph on the device until backend#1000).
    let rowPeople: any MapRowPeopleSource
    /// The app's follow channel: a follow made anywhere shows in the row at
    /// once (#2712).
    let followEvents: FollowGraphEvents?
    /// Keeps the row filled and in step (#2712).
    lazy var rowFeed = makeRowFeed()
    /// The people muted from the row, for the session.
    var mutedPeople = MapMutedPeople()
    /// The map MVP's pieces (#2920): one holder.
    let mvp = MapMVPState()
    /// The map coming in at a launch (#3196).
    let launchArrival = MapLaunchArrival()
    /// The favourites (#2703): people and places in one list, the builder's
    /// one store, shared with a profile's menu and a place page so they
    /// cannot disagree about who is one. Internal for the extensions.
    let favorites: MapFavoritesStore
    /// Whose map posts the viewer has seen (#2813): the row's rings. Nil: none.
    let seenPeople: MapSeenPeopleStore?
    let imagePipeline: ImagePipeline
    /// The baked animated-icon catalogue, or `nil` where the surface has none.
    ///
    /// Separate from `imagePipeline` on purpose. Icons are decoded WHOLE
    /// (downsampling a sprite grid lands every frame boundary mid-pixel) and
    /// budgeted by BYTES rather than by count (a sheet is up to 1.7 MB, so the
    /// pipeline's `countLimit = 300` would never evict), and they must not go
    /// through `decodeDownsampled` at all — that call never returns on HEIC
    /// under concurrent load in the iOS 26 simulator.
    /// Internal (not private) only for the +QA hooks.
    let iconCatalog: (any AnimatedIconProviding)?
    /// Baked previews of a MEDIA post's own footage — the decode-session-free
    /// alternative to attaching a player. Separate catalogue from the icons'
    /// because the two have different cell sizes and very different byte costs
    /// (2.71 MB resident per preview against 0.07 MB per icon), so one budget
    /// could not serve both without the cheap one being evicted by the dear one.
    /// Internal (not private) only for the +QA hooks.
    let previewCatalog: AnimatedIconCatalog?
    /// Re-dresses every marker when the device changes its motion policy.
    ///
    /// ⚠️ Read at INSTALL time, so this is not optional: without it a field
    /// dressed before the user enabled Low Power keeps animating at full rate
    /// for the rest of the session — the exact failure the setting exists to
    /// prevent. And it must RE-DRESS rather than "reinstall if not running",
    /// which can only promote a marker and never demote one.
    /// The player pool: the Shop's country cards play from it, and the debug
    /// readout tells DECODERS from surfaces with it (internal for +QA).
    var videoPool: VideoPlaybackController?
    #if DEBUG
    /// Internal (not private) only for the +QA hooks.
    var iconDebugHUD: MapIconDebugHUD?
    #endif
    /// Builds the snap feed a pin/cluster tap expands into (reuses the Feed
    /// feature via `FeedFeatureBuilding.makeSnapFeedViewController`), going
    /// on past its first posts (#2926).
    let makeSnapFeed: ([PostID], SnapFeedOnward?) -> UIViewController
    /// Pushes that same feed with the platform's own slide, for a marker with
    /// nothing to fly. Goes through the feed's `pushSnapFeed` seam rather than
    /// this controller calling `pushViewController` itself: the pushed feed
    /// refuses the stack's native edge pop, so the swipe-back has to be
    /// attached and retained with it, and that belongs where the other two
    /// surfaces already get it.
    /// The last argument builds the screen a VERTICAL dismissal lands on
    /// (the semantic cluster's place page), or `nil` for a plain marker
    /// (#2015: every non-media marker opens this way now). Then what the
    /// first page will be, read off the marker's face (#2723), and how it goes
    /// on (#2926).
    let pushPlainSnapFeed: (
        [PostID], UIViewController, ((UIViewController) -> UIViewController)?, SnapFeedOpeningPage, SnapFeedOnward?
    ) -> Void
    /// Warms the given posts into the shared cache so a tap opens instantly.
    let prewarm: ([PostID]) async -> Void
    /// Warms the openings of the text posts among them (#2855): the comments
    /// a text page opens on.
    let prewarmTextOpenings: ([PostID]) -> Void
    /// Opens someone's profile (the sub-filter sheet's Profile swipe). A
    /// closure, not a router: the Maps package stays navigation-agnostic —
    /// the shell decides that this means the `.profile` route, exactly as it
    /// does for the avatar and compose bar items.
    let openProfile: (ProfileID, ProfileIdentityStub?) -> Void
    /// Starts (or resumes) a thread with someone the map surfaces — the pill
    /// menu's Send Message. Injected for the same reason as `openProfile`:
    /// Maps stays ignorant of routes and of the Messages feature.
    let openConversation: (ProfileID, ProfileIdentityStub?) -> Void
    /// Opens a channel's own thread from its showcase's pin (#3053).
    let openChannel: (ChannelOpening) -> Void
    /// The same thread, to fly out of the pin (#3229); nil without channels.
    let makeChannel: ((ChannelOpening) -> UIViewController)?
    /// Opens a favourite place's page (the row's long press, the sheet's):
    /// the app's `.place` route, injected like `openProfile`.
    /// With a date, the page lists the posts published from then on: the
    /// ones the centre label counted (#3103).
    let openPlace: (PlaceLink, _ since: Date?) -> Void
    /// Where a person's posts stand across the whole map (#2703, the mock's
    /// until backend#999): the flight and the row's order.
    let authorPosts: any MapAuthorPostLocating
    /// What the map does with the row's selection: the filter, the flight,
    /// the no-post toast (`MapSelectionFollower`).
    lazy var selectionFollower = makeSelectionFollower()
    /// The current viewport's prefetch, cancelled when the map settles elsewhere.
    var prewarmTask: Task<Void, Never>?
    /// Starts a post's page player at touch-down on its marker (#646).
    let warmPlayback: (PostID, TimeInterval?) -> (any FeedPlaybackWarm)?
    /// The player a finger on a marker started, until the post opens or the
    /// touch gives up (`MapTouchDownWarm`).
    let touchDownWarm = MapTouchDownWarm()
    /// The top three's heard face (#2769): the one that plays live, with its
    /// sound (`MapsViewController+Heard`).
    lazy var heardFace = MapHeardFace(sound: heardSound, start: startHeardPlayback)
    let heardSound: (PostID) -> FeedHeardSound?
    let startHeardPlayback: (PostID) -> (any FeedHeardPlayback)?
    /// The viewer's sound choice (#2929): the speaker on the heard face.
    /// Nil: no speaker (tests, previews).
    let soundChoice: SoundChoice?
    /// The speaker on the heard face (`MapsViewController+Heard`).
    lazy var soundToggle: MapSoundToggle? = makeSoundToggle()
    /// "Your posts show at neighbourhood level", once per account (#2930).
    /// Nil: never said (tests, previews).
    let precisionNotice: MapPrecisionNotice?
    let homeTapNotice: MapHomeTapNotice?
    /// The map is leaving (its tab, a push): the heard face stops at once.
    var isHeardSuspended = false
    /// Runaway guard: cap the sweep of visible posts warmed at once.
    static let prewarmCap = 16
    /// The flight in progress, held for its life; its close-out is the
    /// session's (`HeroPushSession`).
    var activeSession: HeroPushSession?
    /// The "one flight at a time" latch, and the flight's controller.
    /// Internal (not private) only for the +QA hooks.
    var activeTransition: ZoomTransitionController? { activeSession?.controller }
    /// The card-shaped close that rides alongside the flight, for the posts
    /// the flight cannot carry (see `attachCardCloseAlongsideFlight`). Held
    /// because `UINavigationController.delegate` is weak and nothing else
    /// would keep this driver alive to see its own swipe; released by its
    /// `onFeedPopped`.
    var cardClose: InteractiveSlideDismissal?
    /// True from the moment a plain push is fired until the map is back on
    /// screen. It does for that path exactly what `activeTransition` does for
    /// the flight: the faces' tap and a programmatic `selectMarker` can
    /// both fire for ONE tap, and without a guard the second one pushes a
    /// second copy of the feed.
    /// Whether the map may be touched, and whether a tap may open anything —
    /// see `MapOpenGate`. It replaces two booleans that were set in three
    /// branches and released from five unrelated places, and it is the ONLY
    /// thing that writes the map's interaction.
    /// Internal so the extensions (+MapViewDelegate, +QA) reach it; only the
    /// gate transitions here and in +MapViewDelegate write it.
    var openGate = MapOpenGate() {
        didSet {
            applyMapInteraction()
            #if DEBUG
            // `-maps-log-gate`: every state the map's lock passes through.
            //
            // ⚠️ WITHOUT IT, "the map is dead to taps" and "the map is fine" look
            // identical from outside — which is exactly how a reversed present
            // bricked it for a whole session without anyone being able to say
            // what had happened.
            if oldValue != openGate,
               LaunchArgument.mapsLogGate.isPassed() {
                print("[gate] \(oldValue.state) -> \(openGate.state) "
                      + "canOpen=\(openGate.canOpen ? "Y" : "n") "
                      + "inert=\(openGate.mapIsInert ? "Y" : "n")")
            }
            // The soak's clock is the gate, not a timer: "the map is ready
            // again" has exactly one honest definition and this is it.
            if oldValue.canOpen == false, openGate.canOpen { advanceSoakIfNeeded() }
            #endif
        }
    }
    private let appObservers = NotificationTokens()
    #if DEBUG
    /// Internal (not private) only for the +QA hooks.
    var didDebugOpenPin = false
    /// `-maps-soak <cycles>`: opens a marker, closes it, opens the next, N times.
    ///
    /// ⚠️ THE MAP WAS THE ONE SURFACE WITH NO SOAK, and the reason was
    /// mechanical: every `-maps-open-*` hook is a ONE-SHOT LATCH
    /// (`didDebugOpenPin`), so nothing could iterate this seam at all. Every
    /// leak, every stuck lock and every retained driver on the map→post→map
    /// round trip was therefore unmeasurable by construction, whatever the
    /// census said.
    ///
    /// Deterministic order, by post id: the canvas's own marker order is
    /// undefined, and a soak that opens a different sequence on every run
    /// compares two different runs.
    ///
    /// Internal (not private) only for the +QA hooks, like the three below.
    var soakCyclesRemaining = 0
    var soakCursor = 0
    /// Bumped every time a cycle starts, so a watchdog can tell "still on the
    /// cycle I was watching" from "already moved on".
    var soakGeneration = 0
    /// One pending re-check at a time, so a shut gate cannot stack timers.
    var soakRetryScheduled = false
    /// The camera soak's count (#2725, `-maps-soak-camera`).
    var faceSoak = FaceSoakTally()
    #endif

    /// The map engine, behind its seam (#2611): Mapbox's, in every build
    /// since #2675 (`makeCanvas`).
    /// Internal (not private) only for the +QA hooks.
    let canvas: any MapCanvas
    /// The engine's view, where the map's chrome and gestures meet it.
    var mapView: UIView { canvas.view }
    /// The world's country borders and the chosen one (`MapCountryLayer`).
    var countryLayer: any MapCountryLayer { canvas.countries }
    /// Which countries this account has unlocked — only their posts are on
    /// the map. Nil: every country is open (the fleet, until the backend
    /// carries unlocks).
    /// Internal (not private) only for the +QA hooks.
    let countryAccess: (any CountryAccess)?
    /// Where the device is: the bar's location arrow and the "See posts
    /// around you" card. Nil shows neither.
    let locator: (any CurrentCountryLocating)?
    /// What the Shop's Boosts sells (the ×100 cartridge pack); nil sells none.
    let stakePacks: (any StakePackSelling)?
    /// What the Shop's Profile shelf sells (#944); nil sells none.
    let profileItems: (any ProfileItemSelling)?
    /// Whether the viewer has an account. A guest follows no one, so the
    /// favourites dock and the people rows stay empty for them.
    let isMember: @MainActor () -> Bool
    /// The country each pin stands in, looked up once per post: the atlas
    /// test is point-in-polygon, and the reconcile runs on every settle.
    var pinTerritories: [PostID: PostTerritory] = [:]
    /// A pick waiting to become a flight and an offer (`mapTapped`).
    var pendingOffer: DispatchWorkItem?
    /// The open offer, if any.

    weak var offerSheet: CountryUnlockSheetViewController?
    /// The open offer's camera bookkeeping — where the map was before it,
    /// whether closing flies back there, whether a cancelled close reframes
    /// (`MapCountryOfferState`).
    var offerState = MapCountryOfferState()
    /// The ONE row floating above the tab bar (#2703): 🔍, the favourites,
    /// everyone the viewer follows. Pinned above the tab bar (the map itself
    /// is full-bleed and draws under it).
    /// Internal (not private) only for the +QA hooks.
    let filterBar = MapFilterBarView()
    /// Vertical stack of [locationControls, filterBar]: the row keeps its
    /// seat above the tab bar (it's the stack's bottom edge that is pinned).
    /// Internal (not private) only for the +QA hooks.
    let barsStack = UIStackView()
    /// The row above the filter bars: the "See posts around you" card while
    /// nothing is open (guest mode §3.1).
    let locationControls = MapLocationControlsView()
    /// The location button the shell puts in the top bar while location is
    /// not allowed (#3162, #3241).
    lazy var locateItem = MapLocateBarItem(
        traits: { [weak self] in self?.navigationController?.navigationBar.traitCollection ?? .current },
        onTap: { [weak self] in self?.locateTapped() }
    )
    /// What a tap on it does: where the map goes, and what it waits for.
    lazy var locateFlight = makeLocateFlight()
    /// Told when the button comes or goes (#3241).
    var onLocateItemChange: (() -> Void)?

    // MARK: Guest location lock (#564)

    /// A guest without location roams the world at country level (#1907,
    /// `MapDepthClamp`), with the bar's "Allow location" as the way out
    /// (`GuestLocationOffering`). See `guestLocationLocked(isMember:permission:)`.
    var isGuestLocked = false
    /// Told when the guest's location offer comes or goes (#1907).
    var onGuestLocationOfferChange: ((Bool) -> Void)?
    /// The dark veil over the locked map, above the map and below the bars, so
    /// the location card stays on top of it.
    /// The deepest band the viewer may reach (#1907): the country band for
    /// a guest without location, everything otherwise.
    lazy var depthClamp = MapDepthClamp(canvas: canvas)
    /// The world view is framed once the map has a size: framed in
    /// `viewDidLoad`, before it has one, the map picks a continent instead.
    var needsWorldView = false
    /// The bars' offset from the view's raw bottom edge; see `syncBarsPosition`.
    var barsBottomConstraint: NSLayoutConstraint!
    /// The bottom the bars rest on: the one with the tab bar showing (#2852).
    var barsRest = MapBarsRest()
    /// The row's people on the device (#1776): the screen opens on them,
    /// then revalidates. Set by the builder before the view loads; nil keeps
    /// them for the session.
    var peopleCache: MapPeopleLocalCache?
    /// The usage measure (#2935): its recorder, set by the builder, and what
    /// the screen tracks between two events (`MapsViewController+Usage`).
    let usage = MapUsageScreen()
    /// The raw pin model, updated from each diff. Clustering is computed from
    /// this: the map itself never holds raw pins, only the engine's markers, so
    /// the query/diff layer stays a pure model feed with no engine coupling.
    var pins: [PostID: MapPin] = [:]
    /// The markers currently on the map, keyed by a stable identity: a
    /// `MapAnnotation` keys off its post id (`p:<id>`, see
    /// `reconcileMarkers`). Excludes markers the canvas is still seeing out.
    var displayed: [String: any MapMarker] = [:]

    /// Debounce so a continuous pan fires one query on settle, not per frame.
    var pendingQuery: DispatchWorkItem?
    static let settleDelay: TimeInterval = 0.25
    /// When to ask while the map moves, and whether the rest's ask may go at
    /// once (#2758).
    var movingQueries = MapMovingQueryPlan()

    /// True between `regionWillChange` and `regionDidChange` — i.e. while a
    /// zoom/pan is animating. The cluster layout depends on the zoom level, so
    /// it is recomputed on the settle, not mid-flight.
    var isRegionTransitioning = false
    /// A diff folded into the model during a transition still owes a layout;
    /// this asks the settle to run one.
    var layoutPending = false
    #if DEBUG
    /// Cheap "did the corpus move" probe for the churn readout only.
    var lastReconciledPinFingerprint = 0
    #endif
    /// A sensible default until location permission / deep-linking lands: central
    /// Paris at neighbourhood zoom (also where the mock dataset seeds its pins).
    /// Internal (not private) only for the +QA hooks.
    static let defaultRegion = MapRegion(
        center: CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522),
        span: MapSpan(latitudeDelta: 0.09, longitudeDelta: 0.09)
    )

    init(
        viewModel: MapsViewModel,
        rowPeople: any MapRowPeopleSource,
        followEvents: FollowGraphEvents?,
        favorites: MapFavoritesStore,
        seenPeople: MapSeenPeopleStore? = nil,
        imagePipeline: ImagePipeline,
        iconCatalog: (any AnimatedIconProviding)? = nil,
        previewCatalog: AnimatedIconCatalog? = nil,
        videoPlayback: VideoPlaybackController,
        makeSnapFeed: @escaping ([PostID], SnapFeedOnward?) -> UIViewController,
        pushPlainSnapFeed: @escaping (
            [PostID], UIViewController, ((UIViewController) -> UIViewController)?, SnapFeedOpeningPage, SnapFeedOnward?
        ) -> Void,
        prewarm: @escaping ([PostID]) async -> Void,
        prewarmTextOpenings: @escaping ([PostID]) -> Void,
        warmPlayback: @escaping (PostID, TimeInterval?) -> (any FeedPlaybackWarm)? = { _, _ in nil },
        heardSound: @escaping (PostID) -> FeedHeardSound? = { _ in nil },
        startHeardPlayback: @escaping (PostID) -> (any FeedHeardPlayback)? = { _ in nil },
        openProfile: @escaping (ProfileID, ProfileIdentityStub?) -> Void,
        openConversation: @escaping (ProfileID, ProfileIdentityStub?) -> Void,
        openChannel: @escaping (ChannelOpening) -> Void = { _ in },
        makeChannel: ((ChannelOpening) -> UIViewController)? = nil,
        openPlace: @escaping (PlaceLink, _ since: Date?) -> Void = { _, _ in },
        authorPosts: any MapAuthorPostLocating = MapAuthorPostsUnavailable(),
        countryAccess: (any CountryAccess)? = nil,
        stakePacks: (any StakePackSelling)? = nil,
        profileItems: (any ProfileItemSelling)? = nil,
        isMember: @escaping @MainActor () -> Bool = { true },
        locator: (any CurrentCountryLocating)? = nil,
        soundChoice: SoundChoice? = nil,
        precisionNotice: MapPrecisionNotice? = nil,
        homeTapNotice: MapHomeTapNotice? = nil,
        canvas: (any MapCanvas)? = nil
    ) {
        self.soundChoice = soundChoice
        self.precisionNotice = precisionNotice
        self.homeTapNotice = homeTapNotice
        self.isMember = isMember
        self.locator = locator
        self.countryAccess = countryAccess
        self.stakePacks = stakePacks
        self.profileItems = profileItems
        self.viewModel = viewModel
        self.rowPeople = rowPeople
        self.followEvents = followEvents
        self.favorites = favorites
        self.seenPeople = seenPeople
        self.imagePipeline = imagePipeline
        self.iconCatalog = iconCatalog
        self.previewCatalog = previewCatalog
        self.videoPool = videoPlayback
        self.makeSnapFeed = makeSnapFeed
        self.pushPlainSnapFeed = pushPlainSnapFeed
        self.prewarm = prewarm
        self.prewarmTextOpenings = prewarmTextOpenings
        self.warmPlayback = warmPlayback
        self.heardSound = heardSound
        self.startHeardPlayback = startHeardPlayback
        self.openProfile = openProfile
        self.openConversation = openConversation
        self.openChannel = openChannel
        self.makeChannel = makeChannel
        self.openPlace = openPlace
        self.authorPosts = authorPosts
        self.canvas = canvas
            ?? Self.makeCanvas(imagePipeline: imagePipeline, iconCatalog: iconCatalog, previewCatalog: previewCatalog)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Behind the map, black in both appearances (#3135): what shows round
        // it as it steps back under a flight, as round the tab slide. The
        // canvas has a ground of its own (`MapboxCanvasView`), so a map not
        // drawn yet shows none of it.
        view.backgroundColor = .black
        #if DEBUG
        installIconDebugHUD()
        installNavigationSweep()
        installNavigationDrag()
        installZoomSweep()
        #endif
        // No title, deliberately: the map is the tab's whole surface and
        // names itself; the header band belongs to its controls — the
        // compose "+", the wallet badge, the bell. (The tab bar still says
        // "Home"; that label lives on `UITab`, not here.)
        // ⚠️ THE BAR WEARS A TRANSPARENT APPEARANCE, STATED. Every other
        // screen keeps UIKit's default and is bare because its list hides the
        // top edge effect (`prefersClearTopEdge`). This screen has no scroll
        // view for the bar to track (`contentScrollView(for: .top)` nil), and
        // with nothing to track UIKit fell back to the bar's own material: a
        // 116pt `_UIBarBackground` slab with a hard edge, the one header in
        // the app still wearing one. Stated transparent, the slab is gone.
        let bare = BackIndicatorStyle.barAppearance()
        bare.configureWithTransparentBackground()
        navigationItem.standardAppearance = bare
        navigationItem.scrollEdgeAppearance = bare
        navigationItem.compactAppearance = bare
        configureMapView()
        bindViewModel()
        observeAppLifecycle()
        observeFavoriteChanges()
        restoreRow()
        loadRow()
        // The visit's opening (#2938): where the map was left, or the
        // viewer's own area after a long absence.
        canvas.setRegion(openLaunchVisit(), animated: false)
        launchArrival.cover(canvas)
        // The pins of the last viewports, on the first frame (#893): offline,
        // the map is not empty; online, the first query revalidates them in
        // place. Not under the locked guest veil, which shows no pins.
        if !isGuestLocked {
            viewModel.restoreStoredPins()
        }
        #if DEBUG
        runDebugLaunchHooks()
        #endif
        #if DEBUG || LOAD_SUITE
        watchHeldObjects()
        startLoadRunIfAsked()
        #endif
    }

    override func viewDidLayoutSubviews() {
        #if DEBUG
        // ⚠️ Every pass, not once. `viewDidLoad` adds the map and its chrome
        // AFTER this HUD, so a single `addSubview` puts the instrument
        // underneath the thing it is instrumenting — and the failure looks like
        // the flag not working rather than like a z-order.
        if let iconDebugHUD { view.bringSubviewToFront(iconDebugHUD) }
        #endif
        super.viewDidLayoutSubviews()
        syncBarsPosition()
        frameWorldIfNeeded()
        // The MVP's marks and faces follow the row (#2921).
        (canvas as? MapboxCanvas)?.refreshCalmChrome()
        // The row moved: its names over space too (#3137).
        filterBar.refreshNameInks(animated: false)
    }

    /// The bars' offset is DERIVED from the safe area, so it has to be
    /// recomputed whenever the safe area moves — not only when something else
    /// happens to schedule a layout pass.
    ///
    /// Measured: a feed pushed plainly hides the tab bar (bottom inset 83 → 34),
    /// the bars re-pin 49pt lower while the map is off screen, and the bar comes
    /// back on the completed pop — restoring the inset without invalidating this
    /// view's layout. Nothing then re-ran `syncBarsPosition`, so the map came
    /// back with its filter pills sitting exactly behind the restored tab bar:
    /// present, laid out, and invisible. The flight path never showed it: the
    /// bars' constant is frozen at its resting value for the whole flight.
    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        syncBarsPosition()
    }

    /// Re-pins the filter bars to the bottom they rest on (`MapBarsRest`: the
    /// safe area's bottom WITH the tab bar showing, #2852), but only while no
    /// hero flight is in progress — see `barsBottomConstraint` for why that
    /// matters.
    ///
    /// ⚠️ NOT THE CURRENT SAFE AREA while the bar is hidden. A text post's
    /// close ran on the bar-less safe area and the bar came back only in
    /// `viewDidAppear`, after the landing: traced, the bars sat at y 728
    /// through the whole close, then the bottom went 34 → 83 in one frame and
    /// they jumped to 679 over the bar.
    ///
    /// ⚠️ NOR WHILE IT COMES BACK (#2875): the rest is a floor. A "Release to
    /// go back" close showed the bar while this view still had the bar-less
    /// bottom, and that reading used to replace the rest: the row dropped
    /// 49 pt, then rode back up with the bar.
    func syncBarsPosition() {
        guard activeTransition == nil else { return }
        let tabs = tabBarController
        let bottom = barsRest.bottom(
            safeAreaBottom: view.safeAreaInsets.bottom, width: view.bounds.width,
            barShows: tabs.map { !$0.isTabBarHidden } ?? false,
            barHeight: tabs?.tabBar.bounds.height ?? 0,
            hasTabBar: tabs != nil && navigationController?.viewControllers.first === self
        )
        let target = -(bottom + Spacing.sm)
        // Guarded: assigning inside a layout pass schedules another one.
        guard abs(barsBottomConstraint.constant - target) > 0.01 else { return }
        barsBottomConstraint.constant = target
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // The heard face plays again, from where its page left it (#2769).
        isHeardSuspended = false
        refreshHeardFace()
        // Back from a reader opened from the map (#2926): its
        // count first (#2935).
        usageReaderClosed()
        readerDidClose()
        usageSessionStart()
        // A tab root always shows the bar (#769).
        ensureAppTabBarAsTabRoot()
        // Where the viewer's posts show, said once (#2930).
        if isMember(), precisionNotice?.takeIfDue() == true {
            Feedback.info(MapPrecisionNotice.message, from: self, id: "map.precision")
        } else {
            sayHomeTapIfDue()
        }
        #if DEBUG
        debugOfferCountryIfRequested()
        #endif
        // Kick the first query; coalesces with any region-settle callback.
        scheduleQuery()
        // Any marker a departed flow concealed comes back now. The window
        // reveal hides the tapped marker and un-hides it on ITS return leg —
        // but a feed that dismissed INTO the place page never runs that leg,
        // and the page's own pop landed on a map missing its cluster
        // (recorded on video, 2026-08-31). Every transition is over by
        // `viewDidAppear`, so a blanket un-hide can't flash under a flying
        // card; a hero return has already un-hidden its own marker and this
        // is a no-op there.
        for marker in canvas.markers {
            canvas.setMarkerHidden(false, for: marker)
        }
        // Whatever a transition left the engine holding
        // (`MapboxCanvas.hostDidAppear`).
        canvas.hostDidAppear()
        // ⚠️ AND THE GATE, for the same reason and in the same place: every
        // transition is over by here. It is the backstop for endings nobody
        // wired — a place page popping home, a multi-pop, a cross-tab return —
        // and it is what makes a forgotten release a frame of dead map rather
        // than a session of it.
        openGate.appearedAtRoot()
        // WHEN ON THE MAP, THE TAB BAR IS ALWAYS THERE. The map is a tab ROOT:
        // there is no state in the product where an on-screen map has no dock
        // under it, so it asserts one rather than trusting whichever departing
        // flow was supposed to hand it back. The flows above hide the bar on
        // their way out and each restores it on exactly one of its several
        // endings; a path nobody wired — the place page popping home, which the
        // shell's restores skipped while it was read as a full-bleed surface —
        // left the map docked to nothing.
        //
        // `viewDidAppear` and NOT `viewWillAppear`: UIKit runs the latter at
        // interactive-pop BEGIN, so an unconditional restore there would show
        // the bar over the feed and strand it there when the grab is cancelled.
        // By here every transition is over and the assertion is safe.
        //
        // Through UIKit, on its animation, a turn later (an inline un-hide from
        // `viewDidAppear` was measured never to render) — and never an alpha:
        // native chrome is UIKit's (see `TabBarRevealPolicy`). Normally a
        // no-op: the feed's close has shown the bar already.
        barsStack.alpha = 1
        tabBarController?.showTabBarNativelyNextTurn()
        releaseStaleTransitionNextTurn()
    }

    /// ⚠️ THE BACKSTOP'S MISSING HALF. Everything above is put back on any
    /// return, whoever finished it — but not the flight itself. A return that
    /// reached neither `onSourceReturned` nor a close's `dismissalDidEnd` left
    /// `activeTransition` set for the rest of the session: the previews never
    /// resumed (`viewWillAppear` skips them while a flight is up) and the bars
    /// stayed frozen at their in-flight inset.
    ///
    /// A turn later, and only if still set: the normal close-outs run at the
    /// stack's `didShow`, which UIKit delivers AFTER this appearance, and
    /// releasing the controller before it would free it mid-callback.
    private func releaseStaleTransitionNextTurn() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let stale = activeSession,
                  let nav = navigationController, nav.topViewController === self,
                  nav.transitionCoordinator == nil
            else { return }
            stale.close(.abandoned)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // Left for a push, another tab or a cover: the heard face stops now
        // (#2769) — sound out, player back to the pool.
        isHeardSuspended = true
        refreshHeardFace()
        launchArrival.leave()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Covered by the row's stories, the opening's flight landed: the row
        // keeps the face of the person in front on show from now on (#2934).
        if let session = mvp.reader, session.stories != nil { storiesRowFollowsUnderReader(session) }
        // Another tab, or a pushed map popped: the session ends (#2935).
        usageDidDisappear()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // A follow older than 24 h drops to its group as the map comes back
        // (#2712).
        rowFeed.refreshClock()
        // ⚠️ THE GATE IS NOT RELEASED HERE, and it used to be. UIKit runs
        // `viewWillAppear` at interactive-pop BEGIN, so from the first
        // millimetre of a grab until it was cancelled the map believed nothing
        // was open — a tap in that window opened a second post over the first.
        // `viewDidAppear` is where every transition is genuinely over, and this
        // file already says so three comments below for the tab bar.
        if activeTransition != nil {
            // A return owes the bottom chrome back.
            //
            // The FILTER BARS are this screen's own views, inside its view:
            // back at full opacity now, where the flight's dim veils them and
            // the presenter's recede carries them — a fade of their own would
            // double the dim. Their constant was frozen at its resting value
            // for the flight (`syncBarsPosition`), so they already sit where the
            // dock will have them. A cancelled grab takes them down again.
            //
            // The TAB BAR is UIKit's: shown through its API, on its animation,
            // once the close is committed — at the release for a grab, after
            // the landing for a pop nobody announced. The feed asks for the
            // same thing itself (`SnapFeedViewController.revealDockBeforePop`);
            // whichever comes first shows it. See `TabBarRevealPolicy`.
            barsStack.alpha = 1
            revealBottomChromeWhenAllowed(returnsFromFullBleed: true) { [weak self] _ in
                self?.tabBarController?.showTabBarNatively()
            }
        }
    }

    /// Follows the favourites whenever the list changes — including when it
    /// changed on ANOTHER screen. A profile's menu and a place page write the
    /// same store, and this map may already be loaded behind them: without
    /// this the row would keep yesterday's list until the tab was rebuilt,
    /// which reads as the button having done nothing. The item moves in
    /// place, no reload (#2712).
    private func observeFavoriteChanges() {
        appObservers.add(NotificationCenter.default.addObserver(
            forName: MapFavoritesStore.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // The row refuses an update that would not change it.
            MainActor.assumeIsolated { _ = self?.rowFeed.favoritesChanged() }
        })
    }

    // MARK: - Favourite places (#1598, #2703)

    /// Flies to a favourite place (#2703): a city centred at the street in
    /// the band the chrome leaves, in the selection's one ease; a country
    /// framed as the shop frames it (its offer when locked) — a street of a
    /// country is no place.
    func fly(to place: MapFavoritePlace) {
        guard let url = URL(string: place.url), let link = PlaceLink(url: url) else { return }
        locateFlight.cancel()
        switch link {
        case .country(let code):
            showCountry(code)
        case .city(let latitude, let longitude, _, _):
            let centre = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            canvas.setVisibleRect(
                MapAuthorFlight.frame(place: centre, size: view.bounds.size, insets: chromeInsets),
                motion: MapSelectionFollower.flight
            )
        }
    }

    /// The room the chrome takes over the map: the top bar, the row (and the
    /// card above it) with the tab bar under it, and the side margins.
    /// What a flight frames inside, and what counts as "in view".
    var chromeInsets: UIEdgeInsets {
        let rowTop = barsStack.frame.minY > 0 ? barsStack.frame.minY : view.bounds.height - view.safeAreaInsets.bottom
        return UIEdgeInsets(
            top: view.safeAreaInsets.top + Spacing.sm,
            left: Spacing.lg,
            bottom: max(view.bounds.height - rowTop, view.safeAreaInsets.bottom) + Spacing.sm,
            right: Spacing.lg
        )
    }

    private func makeSelectionFollower() -> MapSelectionFollower {
        MapSelectionFollower(authorPosts: authorPosts, actions: .init(
            viewport: { [weak self] in
                guard let self else { return .init(visible: .world, size: .zero, insets: .zero) }
                return .init(visible: canvas.visibleRect, size: view.bounds.size, insets: chromeInsets)
            },
            camera: { [canvas] in canvas.camera },
            // Its diffs lay out at once, mid-flight too (#2712; every diff
            // does since #2758).
            // A filter lays the faces again (#2863): the layout a camera move
            // held is not the map's any more.
            applyFilter: { [weak self] filter, posts in
                self?.canvas.releaseHeldLayout()
                self?.viewModel.filterChanged(filter, showing: posts)
            },
            move: { [weak self] rect, motion in
                self?.locateFlight.cancel()
                self?.canvas.setVisibleRect(rect, motion: motion)
            },
            // Back to the camera from before the selection (#2712 §4).
            restore: { [weak self] camera, motion in self?.canvas.setCamera(camera, motion: motion) },
            flyToPlace: { [weak self] url in
                guard let self, let place = filterBar.content.place(url) else { return }
                fly(to: place)
            },
            // The row shows what the map follows again: no selection applied.
            revert: { [weak self] selection in self?.filterBar.setSelection(selection) },
            toast: { [weak self] message in
                guard let self else { return }
                Feedback.info(message, from: self, id: "map.noPosts")
            },
            // The folded row's chips, and the person seen (#2813).
            landed: { [weak self] selection, posts in self?.rowLanded(selection, posts: posts) }
        ))
    }

    private func observeAppLifecycle() {
        activity.follow(self) { [weak self] from, state in
            guard let self else { return }
            if state == .background {
                // The app leaves: the heard face stops (#2769).
                refreshHeardFace()
                // The session ends with the app in the background (#2935).
                usageSessionEnd()
            } else if from == .background {
                // Back from Settings with location allowed: unlocked (#564).
                updateGuestLock(animated: true)
                showPublishedWhileAway()
                refreshHeardFace()
                usageForeground()
            }
        }
    }

    private func configureMapView() {
        // The engine's base style and markers are its own
        // (`MapboxCanvas.init`).
        canvas.delegate = self
        canvas.showsCompass = true
        mapView.pin(to: view)
        #if DEBUG
        installChromeTrace()
        #endif
        wireEdgeZoomChrome()
        installTabSwitchExit()
        wireTopThreeChrome()
        wireHeardFace()
        configureFilterBar()
        configureCountries()
        installMVPPeople()
        installPlaces()
        installAheadPosts()
        showPlaceTitle()
        installFaceMenu()
        installSpaceInks()
        installUsage()
        #if DEBUG
        mvp.mediaWall?.attach(to: self)
        #endif
    }

    // MARK: - The picture the viewer is leaving

    /// What a flight home to `annotation` has to dissolve away, asked when the
    /// dismissal stages.
    ///
    /// The ARRIVAL is `postIDs(of:).first` — the marker's representative, which
    /// is also the post the flight opened from, because that is the order the
    /// feed was seeded in. The map never substitutes: the marker the viewer
    /// tapped has not moved and is what they expect to fall back onto, so what
    /// adapts is the card's departure face, never its landing.
    func returnCover(
        to anchor: MapHeroAnchor, leaving feed: UIViewController?
    ) -> MapReturnCover {
        let settled = feed as? any SnapFeedSettleReporting
        let departure = settled?.settledPostID
        // A row face (#2934) stands for no post: the page always dissolves.
        let arrival = anchor.marker.flatMap { Self.postIDs(of: $0).first }
        let cover = MapReturnCover.resolve(
            departure: departure,
            arrival: arrival,
            mediaPage: settled?.settledMediaPage,
            // ⚠️ THE FEED'S OWN STILL FIRST, and the map's thumbnail only as a
            // fallback.
            //
            // Both are "the departure's picture" and they are not
            // interchangeable in the card. The card takes off FULL SCREEN and
            // aspect-fills whatever it is handed: the page's own still is
            // already that shape, so it lands 1:1 and reads as the picture the
            // viewer is looking at, anchored in the window. A marker's
            // thumbnail is a small square — filled into a 402x874 card it is a
            // magnified fragment, which is the crop this was reported as.
            //
            // The fallback still earns its place, though it earns it less
            // often than it used to: a video page answers now, so what is left
            // here is a text page and an unrealized cell, where a marker's
            // cover is better than nothing.
            picture: { [weak self] id in
                settled?.settledCoverImage ?? self?.cachedPicture(for: id)
            }
        )
        #if DEBUG
        // `-zoom-blend-log`: which row of the product rule this flight took.
        //
        // Worth a channel of its own because the rows fail in opposite,
        // equally quiet ways — `none` where a blend was due is a cut nobody
        // reads as a bug, and a blend where `none` was due is a slightly soft
        // landing. The ids are printed too: a `none` is only correct if the
        // two of them actually match.
        if LaunchArgument.zoomBlendLog.isPassed() {
            print("[zoom-blend] departure=\(departure?.rawValue ?? "nil")"
                + " arrival=\(arrival?.rawValue ?? "nil") cover=\(cover.debugRow)")
        }
        #endif
        return cover
    }

    /// A post's cover, if it is already in memory.
    ///
    /// A rendered marker first: it holds the decoded image the viewer has been
    /// looking at, and reading it costs nothing. Otherwise the pipeline's cache,
    /// which is a peek and never a fetch — resolving a cover is on the first
    /// frame of a gesture, and a flight that waited on the network would stall
    /// under the finger.
    private func cachedPicture(for postID: PostID) -> UIImage? {
        if let annotation = displayed[Self.singleIdentity(postID)],
           let image = canvas.markerCard(for: annotation)?.wholeCover {
            return image
        }
        guard let url = pictureURL(of: postID) else { return nil }
        return imagePipeline.cachedImage(for: url)
    }

    /// A post's cover: the map's pin, else the post the feed holds — a row's
    /// story is not always on the map (#2934). Nil for a text post.
    private func pictureURL(of postID: PostID) -> URL? {
        if let pin = pins[postID] ?? aheadPin(postID) { return pin.isText ? nil : pin.thumbnailURL }
        return mvp.heldGalleryPost?(postID)?.thumbnailURL
    }

    /// The same answer, allowed to take as long as a fetch — the row
    /// `cachedPicture` had to decline.
    ///
    /// Every member of a cluster is a post the map knows the URL of, but only
    /// the representative ever had a marker, so the others were never fetched:
    /// paging into one and dismissing is precisely the case that comes back
    /// empty. Reports at most once, and only if it actually got a picture, so
    /// the flight's own `none` stands when this comes back with nothing.
    func awaitReturnCover(
        to anchor: MapHeroAnchor,
        leaving feed: UIViewController?,
        then report: @escaping (MapReturnCover) -> Void
    ) {
        guard let departure = (feed as? any SnapFeedSettleReporting)?.settledPostID,
              departure != anchor.marker.flatMap({ Self.postIDs(of: $0).first }),
              let url = pictureURL(of: departure)
        else { return }
        Task { [imagePipeline] in
            guard let image = try? await imagePipeline.image(for: url) else { return }
            report(.picture(image))
        }
    }

    /// A post's picture for a flight's card — the row's stories too (#2934):
    /// from memory, else loaded and handed to `late` (nil: a peek only).
    func flightPicture(_ url: URL, late: ((UIImage) -> Void)?) -> UIImage? {
        if let image = imagePipeline.cachedImage(for: url) { return image }
        guard let late else { return nil }
        Task { [imagePipeline] in
            guard let image = try? await imagePipeline.image(for: url) else { return }
            late(image)
        }
        return nil
    }

    /// Re-points and re-faces a marker already on the map for its pin's
    /// latest content.
    func update(_ annotation: any MapMarker, to pin: MapPin) {
        let isChanged = (annotation as? MapAnnotation).map { $0.pin != pin } ?? true
        (annotation as? MapAnnotation)?.update(pin: pin)
        canvas.refreshMarker(annotation)
        if isChanged { applyTextTiles(on: [annotation]) }
    }

    /// Screen points per map point at the current region — the projection the
    /// engine grids in. Guarded so a zero-width rect (before first layout)
    /// can't divide by zero (`MapCanvas.zoomScale`).
    var currentZoomScale: Double { canvas.zoomScale }
}

#if DEBUG
// MARK: - QA wrappers
//
// Thin doors for `MapsViewController+QA.swift` onto methods with side effects,
// which stay private.
extension MapsViewController {
    func debugShowCountry(_ code: String) { showCountry(code) }
    func debugOffer(_ country: CountryAtlas.Country) { offer(country) }
    func debugBeginPlaybackWarm(for annotation: MapAnnotation) { beginPlaybackWarm(for: annotation) }
    func debugGateAppearedAtRoot() { openGate.appearedAtRoot() }
}
#endif

extension MapsViewController: GuestLocationOffering {
    var offersGuestLocation: Bool { isGuestLocked }

    func allowGuestLocation() { locateTapped() }
}

extension MapsViewController: MapViewerRefreshing {
    /// Signed in or out: the row's people and favourites were someone else's.
    func viewerDidChange() {
        // A guest who signed up while locked: unlocked at once (#564).
        updateGuestLock(animated: true)
        rowFeed.viewerChanged()
    }
}
