import LaunchArguments

/// The launch arguments Maps reads (#2374): declared here, read
/// through `isPassed` or `value`, never as raw strings.
extension LaunchArgument {
    static let blendFrameLog = LaunchArgument("-blend-frame-log")
    static let currentCountry = LaunchArgument("-current-country")
    static let focusPullSlow = LaunchArgument("-focus-pull-slow")
    static let grabLog = LaunchArgument("-grab-log")
    /// `-map-edge-zoom-demo [out]`: with `-map-edge-zoom`, a scripted grab on
    /// the right strip a few seconds after launch — up (or down) about four
    /// levels, held 6 s, let go — logged as `[edge-zoom]` lines, for the
    /// simulator's captures, where no touch can be injected (#2668).
    static let mapEdgeZoomDemo = LaunchArgument("-map-edge-zoom-demo")
    /// `-map-edge-zoom-reveal-log`: with the edge zoom, the rail's tick wave
    /// as drawn, logged after each show and hide (`[edge-zoom] reveal`).
    static let mapEdgeZoomRevealLog = LaunchArgument("-map-edge-zoom-reveal-log")
    static let mapIconHud = LaunchArgument("-map-icon-hud")
    static let mapIconHudLog = LaunchArgument("-map-icon-hud-log")
    static let mapIconPolicy = LaunchArgument("-map-icon-policy")
    /// `-map-live-pick-speed <pt/s>`: the speed under which the featured post
    /// follows the map (`MapLivePick.Constants`, 250 by default), for the
    /// owner to tune on the device (#2621).
    static let mapLivePickSpeed = LaunchArgument("-map-live-pick-speed")
    static let mapVideoConcurrency = LaunchArgument("-map-video-concurrency")
    /// `-mapbox-road-labels-off`: the Mapbox base without its road names, for
    /// the owner to judge (#2612).
    static let mapboxRoadLabelsOff = LaunchArgument("-mapbox-road-labels-off")
    /// `-mapbox-theme monochrome`: the Mapbox base in Standard's monochrome
    /// theme instead of faded, for the owner's comparison (#2612).
    static let mapboxTheme = LaunchArgument("-mapbox-theme")
    /// `-maps-a11y-dump`: the Mapbox map builds its VoiceOver elements without
    /// VoiceOver and prints them at every build, in reading order (#2614).
    static let mapsA11yDump = LaunchArgument("-maps-a11y-dump")
    /// `-maps-a11y-activate <n>`: with the dump, activates the n-th element
    /// once, as a VoiceOver double tap does (#2614).
    static let mapsA11yActivate = LaunchArgument("-maps-a11y-activate")
    static let mapsBandingLog = LaunchArgument("-maps-banding-log")
    static let mapsCameraLog = LaunchArgument("-maps-camera-log")
    static let mapsCountryRegion = LaunchArgument("-maps-country-region")
    static let mapsDemoGrab = LaunchArgument("-maps-demo-grab")
    static let mapsFlagLog = LaunchArgument("-maps-flag-log")
    static let mapsFollowPlace = LaunchArgument("-maps-follow-place")
    static let mapsForceVideo = LaunchArgument("-maps-force-video")
    static let mapsLogGate = LaunchArgument("-maps-log-gate")
    static let mapsLogSheets = LaunchArgument("-maps-log-sheets")
    static let mapsLongTitles = LaunchArgument("-maps-long-titles")
    static let mapsNavDrag = LaunchArgument("-maps-nav-drag")
    static let mapsNavSweep = LaunchArgument("-maps-nav-sweep")
    static let mapsNoClustering = LaunchArgument("-maps-no-clustering")
    static let mapsOfferCountry = LaunchArgument("-maps-offer-country")
    static let mapsOfferLog = LaunchArgument("-maps-offer-log")
    static let mapsOpenFirstCluster = LaunchArgument("-maps-open-first-cluster")
    static let mapsOpenFirstMediaCluster = LaunchArgument("-maps-open-first-media-cluster")
    static let mapsOpenFirstPin = LaunchArgument("-maps-open-first-pin")
    static let mapsOpenFirstTextCluster = LaunchArgument("-maps-open-first-text-cluster")
    static let mapsOpenFirstTextPin = LaunchArgument("-maps-open-first-text-pin")
    static let mapsOpenHierarchyCluster = LaunchArgument("-maps-open-hierarchy-cluster")
    static let mapsOpenPlace = LaunchArgument("-maps-open-place")
    static let mapsOpenPost = LaunchArgument("-maps-open-post")
    static let mapsOpenSubfilterSheet = LaunchArgument("-maps-open-subfilter-sheet")
    static let mapsPinFavorite = LaunchArgument("-maps-pin-favorite")
    static let mapsQueryLog = LaunchArgument("-maps-query-log")
    static let mapsReconcileThrottle = LaunchArgument("-maps-reconcile-throttle")
    static let mapsResetFavorites = LaunchArgument("-maps-reset-favorites")
    static let mapsResetFollowedPlaces = LaunchArgument("-maps-reset-followed-places")
    static let mapsSetRegion = LaunchArgument("-maps-set-region")
    static let mapsSoak = LaunchArgument("-maps-soak")
    static let mapsSubfilterRemove = LaunchArgument("-maps-subfilter-remove")
    static let mapsTightRegion = LaunchArgument("-maps-tight-region")
    static let mapsToggleSubfilter = LaunchArgument("-maps-toggle-subfilter")
    static let mapsTraceChrome = LaunchArgument("-maps-trace-chrome")
    static let mapsTraceMenu = LaunchArgument("-maps-trace-menu")
    static let mapsWideRegion = LaunchArgument("-maps-wide-region")
    static let mapsZoomSweep = LaunchArgument("-maps-zoom-sweep")
    static let noFocusPull = LaunchArgument("-no-focus-pull")
    static let openCountryShop = LaunchArgument("-open-country-shop")
    static let textSwipeDemo = LaunchArgument("-text-swipe-demo")
    static let textSwipeDemoAgain = LaunchArgument("-text-swipe-demo-again")
    static let zoomBlendLog = LaunchArgument("-zoom-blend-log")
    static let zoomDemoGrabVertical = LaunchArgument("-zoom-demo-grab-vertical")
    static let zoomLiveLog = LaunchArgument("-zoom-live-log")
}
