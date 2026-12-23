import LaunchArguments

/// The launch arguments Feed reads (#2374): declared here, read through
/// `isPassed` or `value`, never as raw strings.
extension LaunchArgument {
    static let carouselAudit = LaunchArgument("-carousel-audit")
    static let commentStreamsDelay = LaunchArgument("-comment-streams-delay")
    static let commentsLog = LaunchArgument("-comments-log")
    static let danmakuOutlineInk = LaunchArgument("-danmaku-outline-ink")
    static let danmakuOutlineWidth = LaunchArgument("-danmaku-outline-width")
    static let dismissLockLog = LaunchArgument("-dismiss-lock-log")
    static let dockTrace = LaunchArgument("-dock-trace")
    static let dumpBars = LaunchArgument("-dump-bars")
    static let engageProfile = LaunchArgument("-engage-profile")
    static let feedColdOpen = LaunchArgument("-feed-cold-open")
    static let feedOpenWallet = LaunchArgument("-feed-open-wallet")
    static let gestureLog = LaunchArgument("-gesture-log")
    static let glassLog = LaunchArgument("-glass-log")
    static let grabLog = LaunchArgument("-grab-log")
    static let heroDemoGrab = LaunchArgument("-hero-demo-grab")
    static let landingProbe = LaunchArgument("-landing-probe")
    static let landingSurfaceProbe = LaunchArgument("-landing-surface-probe")
    static let mediaAudit = LaunchArgument("-media-audit")
    static let mediaLog = LaunchArgument("-media-log")
    static let mediaWaitGrace = LaunchArgument("-media-wait-grace")
    static let noCommentSeed = LaunchArgument("-no-comment-seed")
    static let noTextReveal = LaunchArgument("-no-text-reveal")
    static let noToolbar = LaunchArgument("-no-toolbar")
    static let occlusionLog = LaunchArgument("-occlusion-log")
    /// `-panel-stage-log` (#2855): each staged build of a text page's panel
    /// and each mount, timed.
    static let panelStageLog = LaunchArgument("-panel-stage-log")
    /// `-panel-stage-hold <s>` (#2855): no staged build for that long after
    /// the feed first stages — a page swiped onto shows its stand-in, for
    /// the captures.
    static let panelStageHold = LaunchArgument("-panel-stage-hold")
    /// `-paging-hold-log` (#2855): the hold past the last loaded post — each
    /// ask, each page landed or failed, each move on — timed.
    static let pagingHoldLog = LaunchArgument("-paging-hold-log")
    static let pillNoLandingInstall = LaunchArgument("-pill-no-landing-install")
    static let pillProbe = LaunchArgument("-pill-probe")
    /// `-quick-composer-open [hold]` (#2913, #3090): the active page's quick
    /// composer up, as the toolbar's field opens it — tapped, or held for a
    /// voice comment (`hold`).
    static let quickComposerOpen = LaunchArgument("-quick-composer-open")
    /// `-reaction-rail-demo [delay] [react|like|close|stay|pull|pullback|expand|panelreact]`
    /// (#3077, #3078): the active page's ♥ held after `delay` (2.5 s), as a
    /// long press opens the rail; 1.6 s later its first emote tapped
    /// (`react`), its ❤️ tapped — the page's like (`like`) — a tap outside
    /// (`close`, the default) or nothing (`stay`). The panel (#3078), 0.6 s
    /// after the hold: a scripted pull past the threshold, then a tap outside
    /// 2 s later (`pull`); a pull lifted short of it, springing back
    /// (`pullback`); the chevron's tap (`expand`); a pull, then the panel's
    /// third emote tapped (`panelreact`).
    static let reactionRailDemo = LaunchArgument("-reaction-rail-demo")
    static let richMedia = LaunchArgument("-rich-media")
    static let saveElsewhere = LaunchArgument("-save-elsewhere")
    static let scrimWhitePage = LaunchArgument("-scrim-white-page")
    static let scrubLog = LaunchArgument("-scrub-log")
    static let scrubTolerance = LaunchArgument("-scrub-tolerance")
    static let searchOpenCard = LaunchArgument("-search-open-card")
    static let searchOpenPost = LaunchArgument("-search-open-post")
    static let snapAutoDismiss = LaunchArgument("-snap-auto-dismiss")
    static let snapCommentsClose = LaunchArgument("-snap-comments-close")
    static let snapCommentsDemo = LaunchArgument("-snap-comments-demo")
    static let snapCommentsReopen = LaunchArgument("-snap-comments-reopen")
    static let snapFling = LaunchArgument("-snap-fling")
    static let snapFlingBack = LaunchArgument("-snap-fling-back")
    static let snapFlingDwell = LaunchArgument("-snap-fling-dwell")
    static let snapFlingDrive = LaunchArgument("-snap-fling-drive")
    /// `-swipe-trace` (#2855): every page gesture, its owner and its target,
    /// and every main-thread stall (`SnapSwipeTrace`).
    static let swipeTrace = LaunchArgument("-swipe-trace")
    static let snapFlingSteps = LaunchArgument("-snap-fling-steps")
    static let snapPageBackDemo = LaunchArgument("-snap-page-back-demo")
    static let snapPageDemo = LaunchArgument("-snap-page-demo")
    static let snapScrollDemo = LaunchArgument("-snap-scroll-demo")
    static let snapShareDemo = LaunchArgument("-snap-share-demo")
    static let snapSideListOpen = LaunchArgument("-snap-side-list-open")
    static let snapSoundSheet = LaunchArgument("-snap-sound-sheet")
    static let snapStartIndex = LaunchArgument("-snap-start-index")
    static let snapStartPaused = LaunchArgument("-snap-start-paused")
    static let soundSheetOpen = LaunchArgument("-sound-sheet-open")
    static let soundSheetTrace = LaunchArgument("-sound-sheet-trace")
    static let stripBrowse = LaunchArgument("-strip-browse")
    static let stripBrowseRelease = LaunchArgument("-strip-browse-release")
    static let tabbarFlag = LaunchArgument("-tabbar-flag")
    static let textPostComment = LaunchArgument("-text-post-comment")
    static let textPostSend = LaunchArgument("-text-post-send")
    static let textPostType = LaunchArgument("-text-post-type")
    static let textSwipeDemo = LaunchArgument("-text-swipe-demo")
    static let textSwipeDemoHorizontal = LaunchArgument("-text-swipe-demo-horizontal")
    static let tickerDemo = LaunchArgument("-ticker-demo")
    static let tickerTrace = LaunchArgument("-ticker-trace")
    static let tileCardCloseDemo = LaunchArgument("-tile-card-close-demo")
    static let viewportProbe = LaunchArgument("-viewport-probe")
    static let walletDemoBoost = LaunchArgument("-wallet-demo-boost")
    static let walletDemoShot = LaunchArgument("-wallet-demo-shot")
    static let walletDemoUndo = LaunchArgument("-wallet-demo-undo")
    static let zoomBlendLog = LaunchArgument("-zoom-blend-log")
    static let zoomDemoGrabVertical = LaunchArgument("-zoom-demo-grab-vertical")
    static let zoomLiveLog = LaunchArgument("-zoom-live-log")
    static let zoomProfile = LaunchArgument("-zoom-profile")
}
