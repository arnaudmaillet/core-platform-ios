import LaunchArguments

/// The launch arguments Maps reads (#2374): declared here, read
/// through `isPassed` or `value`, never as raw strings.
extension LaunchArgument {
    static let blendFrameLog = LaunchArgument("-blend-frame-log")
    static let currentCountry = LaunchArgument("-current-country")
    static let focusPullSlow = LaunchArgument("-focus-pull-slow")
    static let grabLog = LaunchArgument("-grab-log")
    static let mapIconHud = LaunchArgument("-map-icon-hud")
    static let mapIconHudLog = LaunchArgument("-map-icon-hud-log")
    static let mapIconPolicy = LaunchArgument("-map-icon-policy")
    /// `-map-focus-spot 42|50|55 [seconds]`: in DEBUG, the heard post sits
    /// at that share of the free map's height this launch (#2942), and
    /// glides there that long after launch, for captures; the dashboard's
    /// "Map: focus spot" changes it live.
    static let mapFocusSpot = LaunchArgument("-map-focus-spot")
    /// `-map-ghost <seconds>[,caption]`: in DEBUG, the ghost thumb (#2940)
    /// plays that long after the map is made, owed or not — or, with
    /// `caption`, the Reduce Motion caption — for captures.
    static let mapGhost = LaunchArgument("-map-ghost")
    /// `-map-heard-menu <seconds>`: in DEBUG, the heard face's menu (#2928,
    /// #2995) opens that long after the map loads, its frames logged — the
    /// captures of #2942's clearance check, where no long press can be held.
    static let mapHeardMenu = LaunchArgument("-map-heard-menu")
    /// `-map-style <style>,<theme>,<light>,<palette>`: in DEBUG, the map
    /// starts on that look, with the style picker shown (#2932) — e.g.
    /// `standard,default,dusk,contrast`, or a Studio URL first. A missing or
    /// unknown word keeps the shipped one.
    static let mapStyle = LaunchArgument("-map-style")
    /// `-map-swipe-hold <dx>,<dy>[,<seconds>]`: a one-finger swipe of
    /// (dx, dy) points held on the focused face 10 s after launch — the
    /// scrub's faces (#2931) — lifted after `seconds` if given, for the
    /// simulator's captures, where no touch can be held.
    static let mapSwipeHold = LaunchArgument("-map-swipe-hold")
    /// `-map-swipe-path <pause>:<x>,<y>,<s>;…/…`: scripted one-finger
    /// swipes, the first 10 s after launch — each after its pause, through
    /// its points (a translation reached in `s` seconds), then lifted
    /// (#2948's captures: a turn mid-slide, a touch while a step lands).
    static let mapSwipePath = LaunchArgument("-map-swipe-path")
    /// `-mapbox-theme monochrome`: the Mapbox base in Standard's monochrome
    /// theme instead of faded, for the owner's comparison (#2612).
    static let mapboxTheme = LaunchArgument("-mapbox-theme")
    /// `-maps-a11y-dump`: the Mapbox map builds its VoiceOver elements without
    /// VoiceOver and prints them at every build, in reading order (#2614).
    static let mapsA11yDump = LaunchArgument("-maps-a11y-dump")
    /// `-maps-a11y-activate <n>`: with the dump, activates the n-th element
    /// once, as a VoiceOver double tap does (#2614).
    static let mapsA11yActivate = LaunchArgument("-maps-a11y-activate")
    static let mapsCameraLog = LaunchArgument("-maps-camera-log")
    static let mapsCountryRegion = LaunchArgument("-maps-country-region")
    static let mapsDemoGrab = LaunchArgument("-maps-demo-grab")
    /// `-maps-edge-zoom-demo [out]`: a scripted grab on the edge zoom's right
    /// strip a few seconds after launch — up (or down) about four levels,
    /// held 6 s, let go — logged as `[edge-zoom]` lines, for the simulator's
    /// captures, where no touch can be injected (#2668).
    static let mapsEdgeZoomDemo = LaunchArgument("-maps-edge-zoom-demo")
    /// `-maps-edge-zoom-reveal-log`: the edge zoom rail's tick wave as drawn,
    /// logged after each show and hide (`[edge-zoom] reveal`).
    static let mapsEdgeZoomRevealLog = LaunchArgument("-maps-edge-zoom-reveal-log")
    static let mapsFollowPlace = LaunchArgument("-maps-follow-place")
    static let mapsForceVideo = LaunchArgument("-maps-force-video")
    /// `-maps-hero-live-demo [delay]` (#2926): opens a video
    /// face that is not the heard one, then the heard face — the live
    /// arrivals of the present and the close (`installHeroLiveDemo`).
    static let mapsHeroLiveDemo = LaunchArgument("-maps-hero-live-demo")
    static let mapsLogGate = LaunchArgument("-maps-log-gate")
    static let mapsLogSheets = LaunchArgument("-maps-log-sheets")
    static let mapsLongTitles = LaunchArgument("-maps-long-titles")
    static let mapsMockAntipodes = LaunchArgument("-maps-mock-antipodes")
    static let mapsNavDrag = LaunchArgument("-maps-nav-drag")
    static let mapsNavSweep = LaunchArgument("-maps-nav-sweep")
    static let mapsOfferCountry = LaunchArgument("-maps-offer-country")
    static let mapsOfferLog = LaunchArgument("-maps-offer-log")
    static let mapsOpenFirstPin = LaunchArgument("-maps-open-first-pin")
    static let mapsOpenFirstTextPin = LaunchArgument("-maps-open-first-text-pin")
    static let mapsOpenPost = LaunchArgument("-maps-open-post")
    static let mapsPinFavorite = LaunchArgument("-maps-pin-favorite")
    /// `-maps-play-row [delay]` (#2934): `delay` s after the
    /// map loads (8 by default), plays the row's first person with a ring,
    /// closes the reader 7 s later, and unfolds the row 4 s after that —
    /// the captures of the stories, their close and the ring left.
    static let mapsPlayRow = LaunchArgument("-maps-play-row")
    static let mapsQueryLog = LaunchArgument("-maps-query-log")
    /// `-maps-zoom-timeline`: the zoom's timeline (#2758) — the gesture's
    /// start and end, each query sent, the tile and the counts answered, the
    /// diff applied, the markers drawn — in ms, to stderr (`MapZoomTimeline`).
    static let mapsZoomTimeline = LaunchArgument("-maps-zoom-timeline")
    static let mapsResetFavorites = LaunchArgument("-maps-reset-favorites")
    static let mapsSetRegion = LaunchArgument("-maps-set-region")
    static let mapsSoak = LaunchArgument("-maps-soak")
    /// With `-maps-soak`: every cycle moves the camera first — turns both
    /// ways and past 180°, north, the tilt, the date line both ways, a
    /// pinch — and opens through the faces' own hit test, not a selection
    /// (#2725, `MapsViewController+FaceSoak`).
    static let mapsSoakCamera = LaunchArgument("-maps-soak-camera")
    static let mapsTightRegion = LaunchArgument("-maps-tight-region")
    static let mapsTraceChrome = LaunchArgument("-maps-trace-chrome")
    static let mapsWideRegion = LaunchArgument("-maps-wide-region")
    static let mapsZoomSweep = LaunchArgument("-maps-zoom-sweep")
    static let noFocusPull = LaunchArgument("-no-focus-pull")
    static let openCountryShop = LaunchArgument("-open-country-shop")
    static let postPlace = LaunchArgument("-post-place")
    static let postPlaceCeiling = LaunchArgument("-post-place-ceiling")
    static let postPlaceLevel = LaunchArgument("-post-place-level")
    static let postPlaceSheet = LaunchArgument("-post-place-sheet")
    static let textSwipeDemo = LaunchArgument("-text-swipe-demo")
    static let textSwipeDemoAgain = LaunchArgument("-text-swipe-demo-again")
    static let zoomBlendLog = LaunchArgument("-zoom-blend-log")
    static let zoomDemoGrabVertical = LaunchArgument("-zoom-demo-grab-vertical")
    static let zoomLiveLog = LaunchArgument("-zoom-live-log")
}
