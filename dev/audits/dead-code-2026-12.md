# Dead code, unused flags and launch arguments, orphaned assets (audit, 2026-12)

Issue: #2946, step 1 (the report) · Author: Claude (agent session), for the owner · Read at `develop` `7eeb2a489` (2026-12-15) · Nothing is removed here: step 2's batched pull requests do that, from this report.

> Since this report: #3019 deleted the text window and the map's text flight, with `-no-text-reveal`, `-text-reveal-plain`, `-text-reveal-log`, `-text-grab-demo`, `PostListOpening` and `makeWindowStandIn`. #3151 deleted the subtitles' ground, with `-comment-blur`, `-danmaku-outline-ink` and `-danmaku-outline-width`. Their rows below are history.
>
> 2026-12-27, step 2, batches 3 and 5 (App; Profile, ProfileData, Settings, Search, Chat, Upload, ShareSheet, Auth), from a fresh scan at `42f80a33a`. Removed: `-search-no-gesture-gate`; the declarations nothing references (`SearchTabCoordinator`, `PendingScreenViewController` and single members); the test seams no test reads; and what only its own tests kept alive (`AuthError.loginFailure`, `EditorSelectorLayout.leadingCapped`, `MediaEditHistory.forget` and `forgetEverything`, three aliases of Profile's). Kept: `-idle-calm-off`, which the filming scripts and the map's UI tests pass; the wallet's members, while the economy is paused; the seams and copy of groups and channels; the teen mode's.
>
> 2026-12-27 and 2026-12-28, three of the pending variants, on the owner's decision (« oui, supprime les trois anciennes variantes »). Removed: `-glass-play-mark` with its prototype (`GlassPlayMark`), and `-mapbox-theme` with the monochrome base. And `-snap-layout-classic` with the classic media page (`SnapPageLayout`, the toolbar's author pill, save and repost, the "No comments yet" row, the dated caption); `-pill-no-landing-install` went with that pill. Text posts keep their own column. Their rows below are history.
>
> 2026-12-31, step 2, batches 1 and 2 (Feed and the reader; Core and Kit), from a fresh scan on top of #3246, #3247 and #3248. Removed: the switches `-foryou-backdrop-off`, `-tabbar-flag`, `-scrub-tolerance`, `-list-jump-unpinned`, `-top-fade-clearance-off` and the three `-theme-*` rules, each with its losing arm; `-glass-log`, which nothing read once its card went; the types nothing builds (`GlassSegmentRow`, `GlassMenuButton`, `SnapGlassCardView`, `LikesHeartOverlay`, `InlineFilterTrayView`, `HTTPClient`, `PersonBarItems`, `BrandNeutrals`, `TouchFilter`) or that only their own tests built (`PostGridMosaic`, `MediaOnlyFeedProvider`, `HeroBarTitle`, `PinnedSectionTracker`), with those tests; and the members nothing calls. Kept: `-still-video-backdrop`, the still arm of a cost still to be measured on a device (#3228); the filled glyphs no screen draws yet, which are the owner's family (#2954); the unused `debug…` test seams; `StickerLoopView`, `EmoteStripView`, `ImageContentView` and `RowImageLoads`, whose place is a product or a loading decision. Batch 4 (the map) is left, with `-maps-follow-place`, `-maps-long-titles` and `-no-focus-pull`.
>
> 2027-01-01, step 2, batch 4 (the map). Removed: `-maps-follow-place` and `-maps-long-titles`, which nothing read, and `-no-focus-pull` with its losing arm; the canvas's markers "on their way out" (`departingMarkers`, `reclaimMarker`), always empty since #2675; the layout paid before a push (`zoomPrepareForPresentation`, `prepareForHeroPresentation`), which only For You called; `ScrollIntoView.offset(toCentre:)`, which only its tests called, with those tests; and the members nothing calls. `-maps-pin-favorite` reads its declaration. The comments that still spoke of clusters on the map say what it does now. Kept: `MapFacesShaderMath` and `isClearOfHalo`, the tests' twins of the shader and of the palette's rule; `ShopGoalItems`, the gem goal's, hidden with the economy (#3094); `MapUsageEvent.anonymised`, the 13–17 accounts' rule (#2933), for the teen mode's own pass. Left for a batch of its own, since it changes the hero's core and the map's open gate: the landing on an intermediate screen (`setDismissSource`, `onDismissedToIntermediate`, `HeroPushSession.Ending.toIntermediate`, `MapOpenGate.State.intermediate`), which no screen has registered since the cluster gallery went. Their rows below are history.

The owner, 2026-12-15: "I think we need an audit of what's dead and unused in the code". This report lists every debug flag and every launch argument with a status, the Swift declarations no code uses, the assets and resources no code names, and what the removed features left behind. Each finding names its evidence. Where the evidence does not settle a question, the status is **pending** and the question is the owner's.

## In numbers

| What | Scanned | Finding |
|---|---|---|
| Debug flags (the dashboard, `DebugFlags.all`) | 27 | 7 **pending**, 3 **rejected**, 8 **dev tool**, 9 in their own issues (#2943, #2944, #2945) |
| Launch arguments | 418 declared (`LaunchArgument("-…")`) + 32 read raw | declared: 2 **dead**, 10 **rejected**, 4 **pending**, 394 **dev tool**, 8 in their own issues; raw: 3 **rejected**, 1 **pending**, 28 **dev tool**; 209 are named by no script, doc or test; 31 are declared in more than one package |
| Swift declarations (every `func`, `var`, `let`, type and `case` outside tests and generated code) | all of `Packages/*/Sources` and `App/` | 93 **dead candidates** referenced nowhere, 73 unused test seams, 143 production declarations read only by their tests; 26 false positives set aside by hand |
| Asset-catalog entries | 616 (474 flag images, 139 symbols, 3 others) | **0 orphaned** |
| Bundled media and resources | 302 media files, 11 resource files | **0 orphaned** media (79 retired mock clips kept on purpose); 1 tool fixture no code names |
| Localised strings (`Localizable.strings`) | 26 keys | **0 unused**: all are push `loc-key`s the server sends |
| Mock services (`Mock*` types) | every one | **0 unused** types; 6 mock members referenced nowhere, one of them the teen mode's (§ 3) |

## The owner's list: the pending flags

Only what needs the owner's decision. Each line is a recommendation, not a decision.

| Flag or argument | What it switches | Recommendation |
|---|---|---|
| `-snap-layout-classic` (#2651) | The full-screen media post as it was before #2651 | **Remove** the classic media layout: the new layout has been the default since 2026-12-02, and the owner kept the classic one only as a fallback. Text posts keep the classic page, which stays. |
| `-snap-dark-reader` (#2879) | The full-screen reader dark on every post | **Adopt**: make it the reader's only look and remove the light text-page path. The owner's device OK of 2026-12-13 ("c'est bon pour #2879") approved the dark reader; nothing records the default yet. |
| `-post-comment-bell` (#2715) | The text page's bell that follows a post's comments | **Adopt once backend#1002 lands** (following a post on the server); until then the mock is the only source, so keep the flag. The owner's device OK of 2026-12-09 covers the client. |
| `-group-chats` (#2211) | Groups in Messages | **Keep the flag** until the groups-and-channels epic is decided as a whole; it is open. |
| `-channels` (#2211) | Channels, their showcases and the profile's Channels tab | **Keep the flag**, as `-group-chats`; decide both together. |
| `-voice-posts` (#2204) | A text post's caption as a voice | **Keep the flag** until the voice-posts epic (open) is decided. |
| `-text-reveal-plain` (#124) | Whether the text page counter-translates its caption to the row's during the reveal (the dashboard's description, "native push", is wrong: that is `-no-text-reveal`) | **Reject**: keep the anchored reveal that ships by default, remove the switch, and fix the dashboard text if it stays. |
| `-glass-play-mark` (#1369) | The paused clip's play mark as a Liquid Glass triangle | **Reject**: #1369 recommended dropping it as a default and keeping the flag for a device look (2026-10-19); no look followed in two months. |
| `-avplayer-render` (no issue recorded; `VideoRenderFlags`) | The legacy `AVPlayerLayer` render path, the sample-buffer renderer's escape hatch, which CI keeps covered by running the MediaPlayback suite a second time (`AVSBDL_RENDER=0`) | **Decide whether the legacy path is still an escape hatch.** If not, remove it with its second CI run; if so, keep it as a dev tool. |
| `-mapbox-theme` (#2612) | The Mapbox base in the monochrome theme | **Reject**, unless the owner still compares bases: #2612's decision (2026-11-30) kept `faded` as the default and left monochrome "available"; no script, doc or test run passes it. |
| `-mapbox-road-labels-off` (#2612) | The Mapbox base without road names | **Reject**, as `-mapbox-theme`. |
| `-comment-blur` (#560, read raw) | The media page's comment surfaces on a blur material instead of the black wash | **Reject**: an experiment of 2026-10 (PR #602) that never became the default; #2339 has since removed the danmaku's capsules, so check what it still changes before removing it. |

## Out of scope: their own issues

Listed with the status "own issue", and not counted in step 2 here:
- `-tab-swipe`: #2943.
- `-map-snapped-nav`, `-map-zoom-tilt`, `-map-heard-media-large`, `-map-edge-zoom`, `-map-spread-hidden`, and the zoom tilt's harness `-map-zoom-tilt-run`: #2944.
- `-map-mvp` and every pre-MVP map path: #2945. On `develop`, that is `-map-swipe-target`, `-map-swipe-draw`, `-map-swipe-target-tick`, the free mode's `-map-free-demo` and `-map-free-indicator`, and `-map-swipe-hold`, which needs `-map-swipe-target`. `-map-mvp` itself is not on `develop` yet (the MVP branches).
- Snapped navigation and everything only it used: **removed by #3037** (2026-12-19), which makes free navigation (#2996) the map's only navigation, Debug and Release, no flag. Gone with it: the steps, the satellites and their crown, the aim and its cue, the reach, the corridor, the scrub, the trail, the step's bell, rebound and lean, the "Posts" rotor, the ghost thumb that taught the step, the focus spot's trial, the debug overlay's swipe reach and gesture trace, the usage measure's step, scrub and rebound counts, and the arguments `-map-free-nav`, `-map-swipe-hold`, `-map-swipe-path`, `-map-ghost`, `-map-focus-spot`, `-map-heard-text-scrub`, `-map-heard-text-leave` and `-maps-mock-antipodes` (the reach's two-post world); the dashboard's "Map: focus spot" and "Map: free navigation". The rows below are as read at `7eeb2a489`.
- The teen mode (its own removal pass): `-mock-supervision`, `-mock-screen-time-used`, `-supervision-report-interval`, `-supervision-open`, and the declarations of `TeenProtections`, `MockSupervisionService` and the supervision screens. The § 3 tables still list what the scan found there, marked.

## Method and limits

**Reproducible, from the tracked files only:** `python3 dev/audits/dead_code_scan.py <launch-args|decls|assets|strings|fixtures>` prints JSON. It needs Python 3 and git, never builds, and reads `git ls-files`. Periphery is not installed on this Mac and none was installed for this audit; the scan is the equivalent the issue allows, and its limits are below.

- **Launch arguments.** Every `static let name = LaunchArgument("-x")` and every `DebugFlags.all` entry. *Read by*: the code (comments stripped) that names `.name` in the declaring package, `DebugFlags.isOn("-x")`, or the raw string `"-x"` anywhere in non-test Swift (a helper such as `debugArgumentValue("-x")` reads it without the declaration). *Named in*: UI tests, scripts (`Scripts/`, `.github/`, `*.sh`, `*.py`), package tests, docs (`*.md`) and schemes. *Issue*: the issue numbers in the declaration's comment, in the comment above its first reader, and in the subject of the commit that first added the string (one pass over `git log -p`). An argument no code reads is **dead**.
- **Declarations.** Every `func`, `var`, `let`, `class`, `struct`, `enum`, `protocol`, `typealias`, `actor` and `case` declared in a non-test, non-generated Swift file. A declaration is a candidate when its name appears nowhere else in non-test code (comments stripped), nor in a plist or storyboard. Overrides, `@objc`, `@IBAction`, `@main` and the names UIKit and AVFoundation call (delegate and data-source methods, `layoutSubviews`, …) are skipped. **Limits:**
  - a name shared with anything else (another type's member, a local) counts as used: the scan **misses** dead code with a common name. It finds the clear cases, not all of them;
  - a requirement of an Apple or third-party protocol that is not in the skip list shows up as dead. Each such case below was checked by hand and set aside as a false positive (26);
  - reflection, `#selector`, key paths built from strings and `NSClassFromString` are invisible to it. A search for each candidate's name as a string literal and inside `#selector(…)` found none;
  - it does not prove reachability: code read only from another dead piece is not found until that piece goes. Step 2 should re-run the scan after each removal batch.
- **Assets.** Every entry of every `*.xcassets` that ships: named by a string literal, by a generated asset symbol (`.camelName`), or by a name built at run time; the flags' names are built from country codes (`code.uppercased()`, `+ "-large"`), so they are checked against `countries.json` instead. Bundled media are checked against the code and the mock clips' manifest (`clips.json`).
- **Strings, fixtures.** The keys of `Localizable.strings` against the Swift code; resource files under `Resources/`, `Fixtures/`, `Mocks/` against their names in code.
- **Statuses.** *Dead* comes from the scan alone. *Rejected* and *adopted* come only from a recorded decision: an issue's body or comment (read on GitHub with `gh issue view`), a merged pull request that made the other arm the default, or the code's own comment recording the measured choice. *Dev tool* is a trace, a log, a probe, a scripted demo, a state seed or reset, a lab, a capture or a cache switch. Anything else is *pending*.

## 1. The debug flags (the dashboard)

`DebugFlags.all` (`Packages/Kit/LaunchArguments/Sources/LaunchArguments/DebugFlags.swift`) lists 27 flags. The launch argument turns each on; in DEBUG the dashboard's switch persists it; Release reads the argument alone. *Issue* names the issue and the pull request that brought it.

| Flag | What it does | Issue | Read by | Status | Evidence |
|---|---|---|---|---|---|
| `-channels` | Channels | #2213, #2222 | `App/Composition/AppContainer+Chat.swift:159` +6 | **pending** | #2211 is an open epic |
| `-console-capture` | Console capture from launch | #2131, #2135 | `DebugSections.swift:161` | **dev tool** | log capture |
| `-group-chats` | Group chats | #2213, #2214, #2215 | `App/Composition/AppContainer+Chat.swift:158` +2 | **pending** | #2211 is an open epic |
| `-idle-calm-off` | Idle calm off | #580, #650 | `App/SceneDelegate.swift:74` | **rejected** | the before of #580/#650, closed |
| `-map-edge-zoom` | Map: edge zoom | #2668, #2671 | `Canvas/MapFlags.swift:100` | **own issue (#2944)** |  |
| `-map-heard-media-large` | Map: the heard media large | #2811, #2818 | `Canvas/MapFlags.swift:48` | **own issue (#2944)** |  |
| `-map-snapped-nav` | Map: snapped navigation | #2803, #2807 | `Canvas/MapFlags.swift:37` | **own issue (#2944)** |  |
| `-map-spread-hidden` | Map: hidden posts spread | #2818, #2822, #2825 | `Canvas/MapFlags.swift:90` | **own issue (#2944)** |  |
| `-map-swipe-draw` | Map: draw the bow | #2832, #2837 | `Canvas/MapFlags.swift:70` | **own issue (#2945)** |  |
| `-map-swipe-target` | Map: the swipe's target | #2832, #2837 | `Canvas/MapFlags.swift:60` | **own issue (#2945)** |  |
| `-map-swipe-target-tick` | Map: tick on the swipe's target | #2832, #2837 | `Canvas/MapFlags.swift:80` | **own issue (#2945)** |  |
| `-map-zoom-tilt` | Map: zoom tilt | #2668, #2672 | `Canvas/MapFlags.swift:110` | **own issue (#2944)** |  |
| `-post-comment-bell` | Post comment bell | #2715, #2739 | `App/Composition/AppContainer+Notifications.swift:74` | **pending** | device OK 2026-12-09; backend#1002 open |
| `-profile-many-tabs` | Profile: many tabs | #2694, #2708 | `Views/ProfileTab.swift:115` | **dev tool** | demo tabs for the selector, #2694 |
| `-pull-refresh-trace` | Pull to refresh trace | #2254 | `Components/Loader/PullRefreshTrace.swift:26` | **dev tool** | a trace, #2235 |
| `-snap-dark-reader` | Snap: dark reader | #2879, #2889 | `Snap/SnapChromeTheme.swift:24` | **pending** | device OK 2026-12-13, no default decided, #2879 |
| `-snap-layout-classic` | Snap: classic layout | #2651, #2657 | `Snap/SnapPageLayout.swift:28` | **pending** | kept by the owner as a fallback, #2651 |
| `-sound-cache-remote` | Remote mock sounds | #1068, #1077 | `App/Composition/MockBackend/MockPostSoundProvider.swift:200` | **dev tool** | mock media source |
| `-still-video-backdrop` | Still video backdrops | #271 | `Cells/LiveMediaBackdrop.swift:100` | **rejected** | the still arm of #271's measure; live shipped |
| `-tab-swipe` | Swipe between tabs | #2821, #2826 | `TabSwitch.swift:31` | **own issue (#2943)** |  |
| `-text-reveal-plain` | Plain text-post push | #124 | `Snap/TextRevealInstaller.swift:56` | **pending** | a taste A/B never settled; dashboard text wrong |
| `-top-fade-clearance-off` | Titled top-edge clearance off | #2240, #2255 | `Foundation/TopFadeClearance.swift:91` | **rejected** | the before of #2240, fixed and closed |
| `-top-fade-trace` | Titled top-edge trace | #2255 | `Foundation/TopFadeClearance.swift:441` | **dev tool** | a trace, #2240 |
| `-use-local-fleet` | Local fleet | — | `App/AppEnvironment.swift:26` | **dev tool** | local backend |
| `-video-cache-remote` | Remote mock clips | #895, #1000 | `App/Composition/MockBackend/AppContainer+MockMedia.swift:141` | **dev tool** | mock media source |
| `-viewport-share` | Viewport share trace | #1914, #1937 | `ViewportShare.swift:312` | **dev tool** | a log, #1914 |
| `-voice-posts` | Voice posts | #2206, #2210, #2221 | `App/Composition/AppContainer.swift:113` +2 | **pending** | #2204 is an open epic |

**The evidence, flag by flag** (issues read with `gh issue view` on 2026-12-15):
- `-snap-layout-classic`: #2651's body, reworded 2026-12-02 to what the owner approved: the new layout is the default, "the classic screen stays behind `-snap-layout-classic`". The owner's words in the validation comment: "garde l'ancien layout derrière en flag". A decision to keep it, so not *rejected* here; whether to drop it now is the owner's.
- `-snap-dark-reader`: #2879 was written "behind a flag to compare on device first"; its comment of 2026-12-13 records the owner's device OK, "c'est bon pour #2879". No comment says the dark reader becomes the default, so *pending*, with a recommendation to adopt.
- `-post-comment-bell`: #2715's comments record the owner's device OK of 2026-12-09 ("ok ca fonctionne") and that the backend need, backend#1002, stays open.
- `-group-chats`, `-channels`, `-voice-posts`: their epics, #2211 and #2204, are open.
- `-profile-many-tabs`: #2694's last comment lists it as "a DEBUG 'Profile: many tabs' switch": six empty demo tabs to see the selector with many tabs. A lab, so *dev tool*.
- `-still-video-backdrop`: PR #271 (merged 2026-09-27) made the live band the default after measuring it against the still, and names `-still-video-backdrop` as the still arm of that measure. *Rejected*: the still band stays for neighbour pages, only the switch goes.
- `-text-reveal-plain`: read by `TextRevealInstaller.matchesAnchor`. Its own comment: "A matter of taste that no argument settles, so the prototype exposes both." No decision recorded, so *pending*. ⚠️ The dashboard describes it as "Text posts open with the native push, no window", which is what `-no-text-reveal` does (§ 2), not this flag.
- `-top-fade-clearance-off`: the dashboard calls it "the before of #2240"; #2240 was fixed by PR #2255 and closed on 2026-11-26. *Rejected*.
- `-idle-calm-off`: the off switch of #650's idle calm (decoration rests after 30 s). #580's comment of 2026-10-07 records "the decisions taken today" that #650 applies, and #580 closed as resolved on 2026-10-13. *Rejected*.
- `-viewport-share`, `-pull-refresh-trace`, `-top-fade-trace`: logs and traces (#1914 names `-viewport-share` its "Debug log"). `-video-cache-remote`, `-sound-cache-remote`: where the mock serves its media from. `-console-capture`, `-use-local-fleet`: log capture and the local backend. *Dev tools*.

## 2. The launch arguments

418 arguments are declared as `LaunchArgument("-…")`, 31 of them in more than one package (a declaration is internal to its module, so a package that reads an argument declares it again). 32 more are read as raw strings, with no declaration (§ 2.5). Nearly all are what they look like: traces, logs, probes, scripted demos, state seeds and resets, labs and mock switches.

### 2.1 Dead

| Argument | Declared in | Why dead |
|---|---|---|
| `-maps-follow-place` | `Maps/LaunchArgument+Maps.swift:44` | Declared, read nowhere; named by no script, doc or test. From the cluster gallery's place profile (#121), before the clusters went (#2675). |
| `-maps-long-titles` | `Maps/LaunchArgument+Maps.swift:48` | Declared, read nowhere; named by no script, doc or test. From the map's sub-filter sheet (#61). |

One more declaration is unused while its argument lives: `LaunchArgument.mapsPinFavorite` (`-maps-pin-favorite`) is read raw by `MapsViewController+QA.swift:142` through `debugArgumentValue("-maps-pin-favorite")`. Step 2 either reads it through the declaration or removes the declaration.

### 2.2 Rejected: the losing arm of a decided comparison

| Argument | Read by | The comparison, and the evidence |
|---|---|---|
| `-no-text-reveal` | `TextRevealInstaller.isEnabled` | The plain push the text reveal replaced. The reveal is on in every build (Release returns `true`); its comment keeps the switch "as the way back". |
| `-foryou-backdrop-off` | `PagedTabBar.swift:184` | Its comment: "TRUE, after measuring the alternative". Also a For You leftover by name (§ 5). |
| `-hero-blur-material` | `HeroBannerFade.swift:1092` (#331) | Its comment: "the public-API alternative this view rejected … Never shipped". |
| `-tabbar-flag` | `SnapFeedAssembly+HeroOpening.swift:225` (#107) | Its comment: "the A/B this decision rests on" (the hand-managed hide against `hidesBottomBarWhenPushed`). |
| `-list-jump-unpinned` | `PostGridPageView.swift:2897` (#323) | Its comment: it "asks for the old behaviour" of the pushed list's pin. |
| `-search-no-gesture-gate` | `SearchResultsViewController.swift:678` (#154) | Its comment: "AN A/B SWITCH" for the gesture gate, which shipped. |
| `-no-focus-pull` | `PinCardView.swift:995` (#625) | The arm without the live video's focus pull, which shipped. |
| `-scrub-tolerance` | `SnapCellPlayback.swift:338` | Its comment: "for the A/B"; the frame-accurate scrub (zero tolerance) shipped (#270). |
| `-danmaku-outline-ink`, `-danmaku-outline-width` | `SnapCommentTickerView.swift:1182` | #2339's comparison of the outline's ink and width ("the PR shows the three side by side, says which it keeps"); #2339 closed on 2026-11-12. |
| `-theme-tab` (raw, § 2.5) | `Palette.resolve` | #1169: the selected tab is neutral, "decided … The flag keeps the accent variant for comparison only". |
| `-theme-counters`, `-theme-rings` (raw, § 2.5) | `Palette.resolve` | The code records both as decided: the counters in the primary ("decided, #2062"), the story ring as the gradient ("decided 2026-10-14"). |

### 2.3 Pending

`-glass-play-mark`, `-avplayer-render`, `-mapbox-theme`, `-mapbox-road-labels-off`, and the raw `-comment-blur` (#560, an experiment from 2026-10 that never became the default; check what it still changes since #2339 took the danmaku's capsules away). They are on the owner's list at the top, with `-comment-blur` added there as a reject.

### 2.4 Own issues

`-map-zoom-tilt-run` (#2944); `-map-free-demo`, `-map-free-indicator`, `-map-swipe-hold` (#2945); `-mock-supervision`, `-mock-screen-time-used`, `-supervision-report-interval`, `-supervision-open` (the teen mode's pass).

### 2.5 Read raw, with no declaration

`LaunchArgumentReadGuardTests` holds a baseline of these. All are dev tools except the three `-theme-*` rules (§ 2.2) and `-comment-blur` (§ 2.3). Step 2 declares the ones it keeps.

| Argument(s) | Read by | What |
|---|---|---|
| `-mock-latency`, `-mock-fail`, `-mock-fail-code`, `-mock-fail-rate` | `CoreNetworkingMocks/SimulatedConditions.swift` | The mock network's latency and failures |
| `-mock-outage`, `-mock-ack-loss`, `-mock-ack-loss-rate`, `-mock-upload-fail` | `CoreNetworkingMocks/MockNetworkFaults.swift` | The mock's timed outage, lost acks, failed uploads |
| `-cache-audit-interval`, `-cache-signal` | CacheKit | The cache audit's period; a faked system signal (memory, power, network, thermal) |
| `-comments-sheet-shapes` | `Feed/Snap/CommentsSheetShape.swift` | The catalogue of a picture's shapes under the comments sheet (#2184, #2195) |
| `-comment-blur` | `Feed/Snap/CommentBlur.swift` | ⚠️ Pending: the comment surfaces on a blur material (#560) |
| `-theme-tab`, `-theme-counters`, `-theme-rings` | `DesignSystem/Tokens/Palette.swift` | ⚠️ Rejected: the accent rules' comparisons (#1169) |
| `-maps-camera-distance`, `-maps-camera-pitch`, `-maps-open-delay`, `-maps-touch-lead`, `-maps-row-menu-audit`, `-maps-select-filter`, `-offer-country`, `-show-country` | `Maps/MapsViewController+QA.swift` | The map's QA hooks: camera, tap timing (#646, #654), the row's menu and selection, the country offer |
| `-tile-card-close-demo-horizontal` | `Feed/Snap/SnapFeedAssembly+HeroOpening.swift:360` | The card close demo's horizontal axis |
| `-upload-album`, `-upload-pick`, `-upload-category`, `-upload-seed-cuts`, `-upload-seed-transition`, `-open-transitions`, `-seed-photo-albums` | Upload | The upload flow's scripted picks, seeded cuts and albums |
| `-wallet-how-it-works-seen` | `Wallet/WalletSheetViewController.swift:303` | Keeps the wallet's first-run page away in a QA run |

Not an argument, for the record: `AppDelegate` unbuffers stdout when any argument ends in `-log`.

### 2.6 Named in comments, read nowhere

Arguments a Swift comment names in backticks that no code declares or reads: the comment outlived the argument, or names it wrongly. Step 2 corrects or drops each comment.

| Named argument | In |
|---|---|
| `-avsbdl-render` | `MediaPlayback/VideoPlaybackController.swift`, `MediaPlayback/VideoRenderFlags.swift`, `MediaPlayback/VideoRenderView.swift` +1 |
| `-caption-age-white` | `Feed/Snap/SnapCaptionComposer.swift` |
| `-dark-elevated-ground` | `DesignSystem/Foundation/ScreenGround.swift` |
| `-foryou-chunks-take-verticals` | `PostGrid/Layout/MosaicChunkPlanner.swift` |
| `-foryou-demo-close` | `Feed/Snap/SnapFeedDebugHooks.swift` |
| `-foryou-expand` | `PostSurfaces/Grid/PostGridPageView+QA.swift` |
| `-foryou-gallery-open` | `PostSurfaces/Grid/PostGridPageView.swift` |
| `-foryou-mock-new-activity` | `Chat/ViewModels/ConversationListViewModel.swift`, `Chat/ViewModels/MessageRequestsViewModel.swift` |
| `-foryou-open` | `CoreNetworkingMocks/MockSocialDataset.swift`, `Place/PlaceProfileViewController.swift`, `PostSurfaces/Grid/DiscoverGalleryViewController.swift` +2 |
| `-foryou-paired-vertical` | `PostGrid/Layout/MosaicChunkPlanner.swift` |
| `-foryou-pushed-scroll` | `PostSurfaces/Grid/DiscoverGalleryViewController.swift`, `PostSurfaces/Grid/PushedPostListViewController.swift` |
| `-foryou-scroll-demo` | `PostSurfaces/Grid/PostGridPageView+QA.swift` |
| `-foryou-trace-chrome` | `DesignSystem/Components/PagedTabBar.swift` |
| `-gallery-tile-info` | `PostGrid/Cells/PostTileInfo.swift`, `PostSurfaces/Grid/PostGridPageView.swift` |
| `-header-dock-demo` | `DesignSystem/Components/PagedTabBar.swift`, `Profile/Views/ProfileDebugHooks+Audits.swift` |
| `-icon-bench` | `App/Composition/MockBackend/AppContainer+MockMaps.swift` |
| `-lens-lab-bg` | `DebugTools/LensLab.swift` |
| `-login-demo-forgot` | `Auth/LoginFlowCoordinator.swift` |
| `-map-face-circles` | `Maps/Canvas/Mapbox/Faces/MapFacesShapes.swift` |
| `-maps-banding-log` | `Maps/Model/MapHierarchyBanding.swift` |
| `-maps-open` | `App/AppCoordinator.swift`, `Maps/MapsViewController.swift` |
| `-maps-select-filter-2` | `Maps/MapsViewController+QA.swift` |
| `-profile-map-pin-audit` | `Profile/Views/ProfileViewController.swift` |
| `-snap-like-pill` | `ThreadKit/SnapActionColumn.swift` |
| `-snap-side-list` | `Feed/Snap/SnapSideList.swift` |
| `-snap-stream-under-band` | `Feed/Snap/SnapChromeView.swift` |
| `-status-bar-blur` | `DesignSystem/Components/StatusBarBlurView.swift` |
| `-tab-accessory-probe` | `DesignSystem/Components/SelectorAccessory.swift` |
| `-text-grab-demo` | `Transitions/RevealDismissInteractionController.swift` |
| `-text-reveal` | `Feed/Snap/TextRevealInstaller.swift` |
| `-top-fade-lab-header` | `DebugTools/TopFadeLab.swift` |
| `-top-fade-lab-scroll` | `DebugTools/TopFadeLab.swift` |
| `-top-fade-lab-square` | `DebugTools/TopFadeLab.swift` |
| `-zoom-repeat` | `Transitions/ZoomAnimator.swift` |

### 2.7 Every declared argument

*Read by* is the first reading site (and how many more). *Named in* says whether a UI test, a script, a package test or a doc passes or documents it; "—" means only the code knows it (209 of 418). The dev tools stay as they are; a few carry a note for step 2.

#### App (65)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-auto-pop` | Pops the active stack — pairs with the `-open-*` args above to verify pop-side behavior (nav chrome, tab bar restoration) since taps can't be… | — | `App/AppCoordinator.swift:734` +1 | doc | **dev tool** |
| `-button-catalog` | Every button the app wears, as its screen configures it, with its states — see `AppButtonCatalogViewController`. | #1664, #1665 | `App/AppCoordinator.swift:381` | — | **dev tool** |
| `-button-gallery` | Every AppButton aspect, size and state, and its motions on demand (#931), over the app. | #931, #1113 | `App/AppCoordinator.swift:405` | — | **dev tool** |
| `-countries-no-seed` | The mock account owns the world seed's countries from the first launch, as if it had bought them (`MockWorldSeed`; Mexico, South Korea and most… | #348 | `App/Composition/MockBackend/AppContainer+MockMaps.swift:39` +1 | — | **dev tool** |
| `-debug-dashboard` | Introduced with: Debug dashboard: shake-opened tools that do not distort what they measure (#2131) (#2135) | #2131, #2135 | `App/SceneDelegate.swift:54` +1 | — | **dev tool** |
| `-feed-repush-demo` | Pushes the feed twice (combine with `-snap-auto-dismiss`, which pops it ~2.5s after each landing): the second push must resume where the first left… | — | `App/Shell/MainTabCoordinator+QA.swift:322` | — | **dev tool** |
| `-feed-swipe-demo` | Pushes the feed, then drives the swipe-to-pop twice: below the completion threshold (springs back), then past it (pops home, bar returns) — the sim… | — | `App/Shell/MainTabCoordinator+QA.swift:347` +2 | doc | **dev tool** |
| `-gallery-page-size` | Introduced with: Profile gallery: authored and tagged posts load page by page (#634) (#636) | #634, #636 | `App/Composition/AppContainer+Profile.swift:104` +1 | — | **dev tool** |
| `-gate-demo` | Asks the member gate for a like ~2 s in, as a gated tap would, and logs the answer — so the sheet's prompt and its close / sign-in outcomes are… | #439, #440, #463 | `App/AppCoordinator.swift:371` | — | **dev tool** |
| `-guest` | Signs out first, so the run starts as a fresh install's first launch would — browsing with no account. | #438, #462 | `App/AppCoordinator.swift:180` +7 | UI test, doc | **dev tool** |
| `-guest-sign-in-after` | Introduced with: Shell: Messages is no longer grey after a guest signs in (#547) | #547 | `App/AppCoordinator.swift:184` | UI test, doc | **dev tool** |
| `-guest-sign-out-after` | And then out again, that many seconds after the sign-in — the member → guest leg of the bar (#626), with no Settings walk to the log-out row. | #626, #662 | `App/AppCoordinator.swift:188` | UI test, doc | **dev tool** |
| `-haptic-catalog` | Introduced with: Haptics: a role vocabulary, one warm and paced player, and a catalog to tune it (#1882) (#1890) | #1882, #1890 | `App/AppCoordinator.swift:394` | — | **dev tool** |
| `-haptic-playground` | Introduced with: Haptics playground (DEBUG only): every generator, Core Haptics and the system vibration, tried in context and on the… | #2193, #2194 | `App/AppCoordinator.swift:394` | — | **dev tool** |
| `-header-audit` | Visits every tab and checks the leading-group selector layout on each: in the leading group, sized, hit-testable at every segment, and — on a pushed… | #107 | `App/Shell/MainTabCoordinator+QA.swift:249` | test, doc | **dev tool** |
| `-header-audit-current` | Audits only what is on screen. | #107 | `App/Shell/MainTabCoordinator+QA.swift:263` | — | **dev tool** |
| `-header-bar-tree` | On the sweep too, not only on the current-surface mode: a bar that fails is read against one that does not, and the comparison is the diagnosis. | #107 | `App/Shell/MainTabCoordinator+QA.swift:293` +1 | test | **dev tool** |
| `-image-disk-off` | Introduced with: Images on CacheKit: byte budget, decode at display size, own disk cache, priority-aware prefetch (#894) (#991) | #894, #991 | `App/Composition/AppContainer+Media.swift:47` | — | **dev tool** |
| `-inbox-page-size` | Introduced with: Messages inbox: All and Requests load page by page (#593) (#598) | #593, #598 | `App/Composition/AppContainer+Chat.swift:105` +1 | — | **dev tool** |
| `-map-icons-unavailable` | Introduced with: Animated map markers by default, and the two transitions that carry them (#145) | #145 | `App/Composition/AppContainer+Maps.swift:167` | — | **dev tool** |
| `-map-previews-unavailable` | Introduced with: Animated map markers by default, and the two transitions that carry them (#145) | #145 | `App/Composition/AppContainer+Maps.swift:169` | — | **dev tool** |
| `-maps-baked-icons` | Introduced with: Map markers: emote faces instead of empty discs, no play glyph, the lock centred under the badge (#372) | #372 | `App/Composition/AppContainer+Maps.swift:178` | — | **dev tool** |
| `-maps-mock-no-places` | Introduced with: Map hierarchy bands, and the dismiss transition they exposed (#134) | #134 | `App/Composition/AppContainer.swift:210` | — | **dev tool** |
| `-message-user` | Introduced with: Add "Message this user" from profiles (#18) | — | `App/AppCoordinator.swift:722` +4 | doc | **dev tool** |
| `-mock-apple-sign-in` | Introduced with: Sign in with Apple, with the server's nonce (#507) (#546) | #507, #546 | `App/Composition/MockBackend/MockAppleSignIn.swift:16` | doc | **dev tool** |
| `-mock-auto-login` | Dev convenience: `-mock-auto-login` signs into the mock BFF fixture account, skipping the login form on every run/screenshot cycle. | — | `App/AppCoordinator.swift:171` | UI test, script, test, doc | **dev tool** |
| `-mock-compose-demo` | Introduced with: Build modular UIKit foundation and M0–M4 vertical slice | — | `App/AppCoordinator.swift:254` | — | **dev tool** |
| `-mock-compose-video-demo` | Introduced with: Video capture + upload P1 (compose): pick/publish video, play locally (#24) | — | `App/AppCoordinator.swift:255` | — | **dev tool** |
| `-mock-group-private-after` | Introduced with: Public groups, behind -group-chats: Public / Private, an outsider's Join and Follow, the 500 cap, turning private… | #2217, #2228 | `App/Composition/AppContainer+Chat.swift:90` | — | **dev tool** |
| `-mock-likes-still` | Introduced with: A profile refresh lands for what it brought, and a scroll never measures the header (#346) | #346 | `App/AppCoordinator.swift:551` | doc | **dev tool** |
| `-mock-open-edge` | A guest's write is refused here as at the fleet's edge, so a missing gate shows up in mock mode (`[edge] REFUSED` in the console). | #444, #474 | `App/Composition/AppContainer.swift:102` | — | **dev tool** |
| `-mock-view-history` | Introduced with: Profile History: one row per post — a square-cropped media over two lines, the title and the view time, then the… | #2170, #2176 | `App/Composition/AppContainer.swift:137` | — | **dev tool** |
| `-nav-stress` | Drives deep cyclical navigation and audits what each round trip leaves behind — see `NavigationStressTest`. | #106 | `App/Shell/MainTabCoordinator+QA.swift:232` +1 | — | **dev tool** |
| `-notifications-drag-demo` | Introduced with: Notifications open as a left drawer behind the app, and the list is redesigned (#299) | #299 | `App/Shell/MainTabCoordinator+QA.swift:383` | doc | **dev tool** |
| `-notifications-progress` | Introduced with: Notifications open as a left drawer behind the app, and the list is redesigned (#299) | #299 | `App/Shell/MainTabCoordinator+QA.swift:382` | doc | **dev tool** |
| `-open-comments` | Introduced with: Commit to the snap feed: delete classic Timeline; comments-only detail (#28) | — | `App/AppCoordinator.swift:666` | doc | **dev tool** |
| `-open-conversation` | Introduced with: Add Chat feature: conversation list + thread (#16) | — | `App/AppCoordinator.swift:677` | doc | **dev tool** |
| `-open-conversation-settled` | Fires the same route ~2s in — after the Messages list has loaded — reproducing the tap-a-row path (warm identity directory, header present during… | — | `App/AppCoordinator.swift:694` | doc | **dev tool** |
| `-open-create` | Opens one of the "+" menu's destinations on launch through the menu's own code path, minus the menu. | #156 | `App/Shell/MainTabCoordinator+QA.swift:216` +2 | doc | **dev tool** |
| `-open-feed` | Not a tab switch: the feed is pushed onto the current tab's stack (or popped back to, if already there) — openFeed owns the dismiss-then-push… | — | `App/RouteResolver.swift:185` +2 | UI test, doc | **dev tool** |
| `-open-hashtag` | A tag's posts (#524), as a tapped `#tag` opens them. | #524, #557 | `App/AppCoordinator.swift:663` +1 | doc | **dev tool** |
| `-open-messages` | Selects the Messages root tab on launch and pages the inbox to a category — swipes can't be injected in-sim, so this is how the Requests and… | — | `App/AppCoordinator.swift:673` +1 | test, doc | **dev tool** |
| `-open-my-profile` | Selects the Profile tab on launch. | — | `App/Shell/MainTabCoordinator+QA.swift:172` | doc | **dev tool** |
| `-open-notifications` | Introduced with: Map header entry points + profile self-management (edit, settings, multi-profile switcher) (#59) | — | `App/Shell/MainTabCoordinator+QA.swift:381` | doc | **dev tool** |
| `-open-place` | (#1599): a country's place page, as its share link opens it (#985) — the one way to reach a place page on a simulator, whose mock markers are single… | #985, #1599, #1612 | `App/AppCoordinator.swift:659` | doc | **dev tool** |
| `-open-post` | Introduced with: Add Post Detail screen and wire the .post route (#12) | — | `App/AppCoordinator.swift:617` | UI test, test, doc | **dev tool** |
| `-open-profile` | Introduced with: Implement cross-tab routing: RouteResolver + feed→profile (#8) | — | `App/AppCoordinator.swift:581` | UI test, doc | **dev tool** |
| `-open-profile-delayed` | Fires the same route after a delay (default ~3s), so a profile ABOVE a pushed feed's custom nav delegate is reachable without driving a cell tap… | #2453, #2617 | `App/AppCoordinator.swift:598` +1 | doc | **dev tool** |
| `-open-profile-stubbed` | Fires the same route WITH an identity stub — the feed-origin path — so the pre-seeded navigation chrome is verifiable without driving a cell tap. | — | `App/AppCoordinator.swift:609` +2 | doc | **dev tool** |
| `-open-search` | Pushes the global search screen onto the current tab — the `AppRoute.search` path both header magnifiers take. | #152 | `App/Shell/MainTabCoordinator+QA.swift:179` +1 | UI test, doc | **dev tool** |
| `-open-showcase` | (#2216): the mock's n-th channel showcase, in the corpus's order — the channels come in turn (Join, Request to join, Requested, Open, the viewer's… | #2216, #2234 | `App/AppCoordinator.swift:637` +1 | — | **dev tool** |
| `-open-unavailable-profile` | (#447): one of the mock's seeded profiles no one but their owner reads (`MockSocialServices.hiddenProfiles`), which reads "This account isn't… | #447, #1403 | `App/AppCoordinator.swift:652` +1 | doc | **dev tool** |
| `-open-voice-post` | (#2207): the mock's n-th seeded voice post (one text post in five speaks), for checking a voice post's page without hunting for one. | #2207, #2223 | `App/AppCoordinator.swift:624` +1 | — | **dev tool** |
| `-profile-switcher-hold` | Introduced with: One profile switcher on every surface, drawn by the app, with each profile's count in a gradient badge (#2034, part 2)… | #2034, #2038 | `App/Shell/MainTabCoordinator+QA.swift:29` | doc | **dev tool** |
| `-push-log` | Introduced with: Push notifications: register the device, open the subject on tap, localized alerts (#651) (#663) | #651, #663 | `App/PushNotifications.swift:143` | — | **dev tool** |
| `-rich-media` | Seed the mock dataset's AVATARS from `MockMediaFixtures` — real photographs at exact dimensions — instead of the synthesized `mock://` pictures. | — | `App/Composition/AppContainer.swift:221` +4 | UI test, test, doc | **dev tool** |
| `-screen-time-seed` | Introduced with: Settings: daily limit and break reminders (Time Management, #489) (#491) | #489, #491 | `App/Shell/ScreenTimeCoordinator.swift:237` | — | **dev tool** |
| `-select-tab` | The search's "View on map" (#2713): the map is the Home tab's root, and it follows the person once it is the top screen again — a flight started… | #2713 | `App/RouteResolver.swift:188` +8 | UI test, script, test, doc | **dev tool** |
| `-simulate-low-power-mode` | Introduced with: Settings: Follow Low Power Mode replaces Power Saving, on by default (#1808) (#1834) | #1808, #1834 | `App/AppDelegate.swift:46` | — | **dev tool** |
| `-slow-media` | Introduced with: What a page is playing, waiting for, and worth — said on the page (#131) | #131 | `App/Composition/AppContainer+Media.swift:47` +1 | — | **dev tool** |
| `-supervision-report-interval` | Introduced with: Family supervision: a supervised teen's time is reported, and a reached limit says so (part of #417) (#1110) | #417, #1110 | `App/Shell/ScreenTimeCoordinator.swift:43` | — | **own issue (teen mode)** |
| `-switch-profile-after` | Switches the active profile that long after launch, the way the switcher commits one (the session first, then the switch on `viewerEvents`): the… | #892, #976 | `App/Shell/MainTabCoordinator+QA.swift:188` +1 | — | **dev tool** |
| `-switch-tab` | Selects a tab a few seconds AFTER launch, which is a different thing from `-select-tab N` and the difference is load-bearing: `-select-tab` fires… | #123 | `App/Shell/MainTabCoordinator+QA.swift:49` +1 | UI test, test, doc | **dev tool** |
| `-switch-tab-after` | The same, at a time of the run's choosing — after a scripted sign-in, say (`-guest -guest-sign-in-after`), when the member's tabs exist. | #1362, #1363 | `App/Shell/MainTabCoordinator+QA.swift:57` +1 | — | **dev tool** |
| `-toast-demo` | (#954, #2143): one toast held up — the same words fired again every 3 s for 10 min, which restarts its time in place — from the selected tab's top… | #954, #1019, #2143 | `App/Shell/MainTabCoordinator+QA.swift:78` +1 | doc | **dev tool** |

#### Auth (5)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-login-demo-phone` | Introduced with: Login flow overhaul: method-selection architecture, Telegram-style credential screens (#43) | — | `LoginFlowCoordinator.swift:150` +1 | doc | **dev tool** |
| `-login-demo-signup` | Introduced with: Login flow overhaul: method-selection architecture, Telegram-style credential screens (#43) | — | `LoginFlowCoordinator.swift:703` | doc | **dev tool** |
| `-login-landscape` | Introduced with: Login flow overhaul: method-selection architecture, Telegram-style credential screens (#43) | — | `AuthStepTableViewController.swift:56` | — | **dev tool** |
| `-login-layout-audit` | Introduced with: Login flow overhaul: method-selection architecture, Telegram-style credential screens (#43) | — | `AuthStepTableViewController.swift:61` | — | **dev tool** |
| `-sheet-fit-trace` | Introduced with: Sign-in sheet: as tall as the step it shows (#563) (#617) | #563, #617 | `ContentFittingNavigationController.swift:112` | — | **dev tool** |

#### Chat (15)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-chat-bubble-autoplay-log` | (#2742, DEBUG): which shared videos' bubbles may play, printed each time the ranking changes. | #2742, #2746 | `Thread/ConversationBubbleAutoplay.swift:315` | — | **dev tool** |
| `-chat-pin-demo` | Pins the last VISIBLE row ~2s in and shows the tint plus the reorder-to-top. | — | `Views/ConversationListViewController.swift:199` | doc | **dev tool** |
| `-chat-preview-demo` | Presents the context-menu preview construction (`.preview` mode) as a sheet ~2s in, which isolates the preview screen itself — the stripped compose… | — | `Views/ConversationListViewController.swift:223` | doc | **dev tool** |
| `-inbox-badges` | (#2411): the counts the selector's segments wear, in order, whatever the pages publish — the width captures. | #2411, #2567 | `Inbox/MessagesInboxViewController.swift:883` | — | **dev tool** |
| `-inbox-mock-new-activity` | Introduced with: One tab bar for two screens, and an inbox that agrees with itself about unread (#88) | — | `ViewModels/ConversationListViewModel.swift:89` +1 | — | **dev tool** |
| `-inbox-page-to` | Animates to another tab ~2s in, through the SAME path a segment tap takes (`setActivePage(animated:)`, which reports fractional progress every… | — | `Inbox/MessagesInboxViewController.swift:360` | doc | **dev tool** |
| `-inbox-recents-trace` | Introduced with: The selector moves into the leading bar group, and search stops being UIKit's (#107) | #107 | `ViewModels/InboxSearchViewModel.swift:472` +1 | — | **dev tool** |
| `-inbox-search-cancel` | Introduced with: Messages: global search across the whole inbox (#74) | — | `Inbox/MessagesInboxViewController.swift:439` | doc | **dev tool** |
| `-inbox-search-open` | The same, on the inbox. | #107 | `Inbox/MessagesInboxViewController.swift:368` | doc | **dev tool** |
| `-inbox-search-query` | Introduced with: Messages: global search across the whole inbox (#74) | — | `Inbox/MessagesInboxViewController.swift:409` | doc | **dev tool** |
| `-inbox-selector-trace` | Introduced with: Messages (#2337): the Chats / Requests / Suggestions selector in the bar, right of the bell, as on For You; the search… | #2337, #2363 | `Inbox/MessagesInboxViewController.swift:738` | — | **dev tool** |
| `-new-message-open` | (#2411): the compose item's sheet, opened ~1.5 s in, by the same path a tap takes. | #2411, #2567 | `Inbox/MessagesInboxViewController.swift:375` | — | **dev tool** |
| `-new-message-page-size` | Introduced with: Messages: New Message compose picker (recents, suggestions, search) (#69) | — | `ChatFeatureBuilder.swift:710` | doc | **dev tool** |
| `-new-message-query` | (#2411): the sheet's field seeded with `text` once it is open — the keyboard is not scriptable. | #2411 | `ChatFeatureBuilder+NewMessage.swift:43` | — | **dev tool** |
| `-tabbar-shape-watch` | Samples the capsule's shape twice a second and prints it. | — | `Inbox/MessagesInboxViewController.swift:384` | — | **dev tool** |

#### CoreNavigation (2)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-drawer-trace` | Introduced with: Notifications open as a left drawer behind the app, and the list is redesigned (#299) | #299 | `SideDrawerContainerViewController.swift:724` | — | **dev tool** |
| `-swipe-trace` | `SwipeTrace` (#2842, design doc 0018): every resolution a gate asks for. | #2842, #2871 | `SwipeTrace.swift:17` +1 | doc | **dev tool** |

#### CoreNetworkingMocks (24)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-avatar-frame` | Introduced with: Avatar frames: drawn from avatar_frame_id over the face's rim (gold, neon, aurora), on the profile header (#943) (#1487) | #943, #1487 | `MockEngagementServices.swift:530` +2 | — | **dev tool** |
| `-countries-reset` | Every account back to a fresh install — its home country, plus whatever a seed grants again on this launch (`seedUnlocks`; the app's mock seed is… | #262 | `MockCountryUnlockService.swift:40` +2 | — | **dev tool** |
| `-maps-log-pins` | The window the tile actually answers for. | #145 | `MockGeoDiscoveryService.swift:602` +1 | — | **dev tool** |
| `-maps-log-place-posts` | Each page a place page asks for (#643). | #643, #1109 | `MockGeoDiscoveryService.swift:571` | — | **dev tool** |
| `-maps-mock-antipodes` | The map holds TWO posts only, one in Paris and one on its exact antipode (the Pacific south-east of New Zealand, past the date line) — the snapped… | #2803, #2807 | `MockGeoDiscoveryService.swift:473` +1 | — | **removed (#3037)** |
| `-maps-mock-density` | Introduced with: Markers wear what the post is, not who wrote it (#143) | #143 | `MockGeoDiscoveryService.swift:454` | doc | **dev tool**: cluster era (#2675): check it still means something |
| `-maps-mock-pitch` | Introduced with: Markers wear what the post is, not who wrote it (#143) | #143 | `MockGeoDiscoveryService.swift:441` | doc | **dev tool**: cluster era (#2675): check it still means something |
| `-mock-account-restricted` | Introduced with: Settings: account status from moderation enforcements (#390) (#434) | #390, #434 | `MockBackend.swift:71` | — | **dev tool** |
| `-mock-authorized-apps` | Introduced with: Settings → Security and Login → Apps and Websites: list and remove connected apps (closes #485) (#1102) | #485, #1102 | `MockAuthorizedAppsService.swift:18` | — | **dev tool** |
| `-mock-birthdate` | Introduced with: Settings: date of birth, once, never under 13 (#394) (#503) | #394, #503 | `MockAccountService.swift:27` | — | **dev tool** |
| `-mock-follow-requests` | Introduced with: Privacy: follow requests for private profiles (#396) (#508) | #396, #508 | `MockBackend.swift:104` | — | **dev tool** |
| `-mock-held-comments` | Holds two comments on each of the viewer's first three posts for their review (#416). | #416, #525 | `MockBackend.swift:210` | — | **dev tool** |
| `-mock-offline` | Introduced with: Mock network faults: offline, a timed outage that recovers, lost acks, upload and realtime faults, a shake switch… | #790, #806 | `MockNetworkFaults.swift:134` | test | **dev tool** |
| `-mock-post-count` | Introduced with: Map hierarchy bands, and the dismiss transition they exposed (#134) | #134 | `MockBackend.swift:356` | — | **dev tool** |
| `-mock-report-history` | Introduced with: Settings: why a restriction was applied, its appeal, and your reports (#390, #399) (#505) | #390, #399, #505 | `MockBackend.swift:72` | — | **dev tool** |
| `-mock-screen-time-used` | Introduced with: Family supervision: a supervised teen's time is reported, and a reached limit says so (part of #417) (#1110) | #417, #1110 | `MockSupervisionService.swift:179` | — | **own issue (teen mode)** |
| `-mock-supervision` | Introduced with: Family supervision: link a parent and a teen, see the links, end one (part of #417) (#1105) | #417, #1105 | `MockSupervisionService.swift:174` | — | **own issue (teen mode)** |
| `-mock-takedown` | Introduced with: Viewer-aware reads, the rest: gated comments, viewer-aware search, hidden profiles, takedowns (closes #447) (#1403) | #447, #1403 | `MockSocialServices.swift:78` | test, doc | **dev tool** |
| `-mock-takedown-after` | Two words follow it: the delay, then the post. | #1409, #1413 | `MockSocialServices.swift:159` | — | **dev tool** |
| `-mock-two-step` | One account lifecycle for both: step-up proofs minted by auth are what account's gated RPCs check, and a deactivation made through account is what… | #383, #569 | `MockBackend.swift:83` | doc | **dev tool** |
| `-mock-verification` | Introduced with: Account Type: request a verified badge (#415, part 2) (#526) | #415, #526 | `MockBackend.swift:92` | — | **dev tool** |
| `-reset-bookmarks` | (the app's QA hook) empties the server's saves too: the device's pile would otherwise come back with the list. | — | `MockEngagementServices.swift:145` +1 | test | **dev tool** |
| `-wallet-gems` | Exactly N gems to spend, whatever was earned. | #262 | `MockEngagementServices.swift:458` +1 | test, doc | **dev tool** |
| `-wallet-reset` | (the app's QA hook) opens every wallet afresh. | #116 | `MockEngagementServices.swift:449` +2 | — | **dev tool** |

#### CoreStorage (10)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-profile-items-reset` | Every account owns nothing again. | #944, #1386 | `ProfileItemStore.swift:72` | — | **dev tool** |
| `-reset-recent-searches` | Deterministic QA, so a scripted launch always starts from an empty history. | — | `RecentSearchStore.swift:173` | — | **dev tool** |
| `-reset-view-history` | Every profile's pile: the active profile is not known yet at launch. | #1344, #1346 | `PostViewHistoryStore.swift:60` | — | **dev tool** |
| `-seed-bookmarks` | The pile's QA hooks (`PostBookmarkStore`): a seeded pile is pushed like an upgrading install's, so the list keeps it. | — | `PostBookmarkStore.swift:199` +1 | test | **dev tool** |
| `-seed-recent-searches` | A history without having to submit three searches by hand first. | — | `RecentSearchStore.swift:180` | — | **dev tool** |
| `-wallet-balance` | A specific balance without earning it first — 0 shows the insufficient-funds path, 10000 shows wide layouts. | #116 | `WalletStore.swift:655` | doc | **dev tool** |
| `-wallet-claim-ready` | The claim is immediately available — the pulse, the enabled button, and the payout are all reachable without waiting out a real hour. | #116 | `WalletStore.swift:662` | UI test, doc | **dev tool** |
| `-wallet-stake-shots` | A ×100 cartridge pack with N shots left (0 empties it) — the menu's loaded face without a trip to the shop. | #360 | `WalletStore.swift:682` | — | **dev tool** |
| `-wallet-streak` | An established streak whose chain is alive (last claim landed yesterday), so the next claim both continues it and pays the multiplied amount. | #116 | `WalletStore.swift:670` | — | **dev tool** |
| `-welcome-gift-reset` | A fresh device, as far as the gift goes. | #443, #473 | `WelcomeGift.swift:38` | UI test | **dev tool** |

#### DebugTools (23)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-accessory-collapse-probe` | Introduced with: Every tab selector leaves the navigation bar for the foot of the screen (#154) | #154 | `AccessoryCollapseAudit.swift:37` | UI test | **dev tool** |
| `-animation-audit` | Introduced with: Idle cost: Power Saving stops grid autoplay, the wallet breath and the record spin (#580) (#586) | #580, #586 | `AnimationAudit.swift:23` | doc | **dev tool** |
| `-dock-trace` | Introduced with: The tab bar comes back at the landing of every close, never with the return (#287) | #287 | `DockTrace.swift:44` +2 | test, doc | **dev tool** |
| `-first-layout-trace` | Introduced with: A screen's first layout never runs inside somebody else's animation, and a trace names the block when it does (#189) | #189 | `FirstLayoutTrace.swift:58` | doc | **dev tool** |
| `-first-layout-trace-selftest` | Introduced with: A screen's first layout never runs inside somebody else's animation, and a trace names the block when it does (#189) | #189 | `FirstLayoutTrace.swift:86` | — | **dev tool** |
| `-hero-audit` | Introduced with: Every flight home leaves nothing behind (#133) | #133 | `DebugDashboardTools.swift:320` +1 | UI test, script, doc | **dev tool** |
| `-latency-bench` | Introduced with: Responsiveness audit: every action within 100 ms — the instrument, UIKit's floor, the inventory, and the first fixes… | #2116, #2130 | `App/Shell/DebugDashboardWiring.swift:186` +2 | doc | **dev tool** |
| `-latency-bench-auto` | Introduced with: Debug dashboard: shake-opened tools that do not distort what they measure (#2131) (#2135) | #2131, #2135 | `LatencyBench.swift:101` | — | **dev tool** |
| `-latency-bench-auto-off` | Introduced with: Debug dashboard: shake-opened tools that do not distort what they measure (#2131) (#2135) | #2131, #2135 | `LatencyBench.swift:113` | — | **dev tool** |
| `-latency-bench-tools` | Introduced with: Debug dashboard: shake-opened tools that do not distort what they measure (#2131) (#2135) | #2131, #2135 | `LatencyBench.swift:106` | — | **dev tool** |
| `-latency-bench-tools-off` | Introduced with: Debug dashboard: shake-opened tools that do not distort what they measure (#2131) (#2135) | #2131, #2135 | `LatencyBench.swift:117` +1 | — | **dev tool** |
| `-lens-lab` | Introduced with: Selector: PagedTabBar's pill lifts into the Liquid Glass lens, and pages switch directly (#1748) (#1749) | #1748, #1749 | `App/Shell/DebugDashboardWiring.swift:187` +2 | — | **dev tool** |
| `-lens-lab-dump` | Introduced with: Selector: PagedTabBar's pill lifts into the Liquid Glass lens, and pages switch directly (#1748) (#1749) | #1748, #1749 | `LensLab.swift:54` | — | **dev tool** |
| `-pill-drag-demo` | Introduced with: Give the selection pill back its finger, with a rule that fits on one line (#155) | #155 | `PillDragAudit.swift:88` | — | **dev tool** |
| `-pill-drag-probe` | Introduced with: Give the selection pill back its finger, with a rule that fits on one line (#155) | #155 | `PillDragAudit.swift:31` | UI test, test | **dev tool** |
| `-presentation-budget` | Introduced with: The turn that brings a screen on is timed and its hottest frames named, and a sweep holds every route to a ratchet… | #191 | `PresentationBudget.swift:119` | UI test, doc | **dev tool** |
| `-presentation-budget-grace` | Introduced with: The turn that brings a screen on is timed and its hottest frames named, and a sweep holds every route to a ratchet… | #191 | `PresentationBudget.swift:138` | doc | **dev tool** |
| `-presentation-budget-ms` | Introduced with: The turn that brings a screen on is timed and its hottest frames named, and a sweep holds every route to a ratchet… | #191 | `PresentationBudget.swift:135` | UI test, doc | **dev tool** |
| `-presentation-budget-trap` | Introduced with: The turn that brings a screen on is timed and its hottest frames named, and a sweep holds every route to a ratchet… | #191 | `PresentationBudget.swift:141` | doc | **dev tool** |
| `-status-bar-blur-audit` | Introduced with: The status-bar blur is everywhere: one band in the window, over every screen, presentation and transition (#358) | #358 | `DebugDashboardTools.swift:325` +1 | test | **dev tool** |
| `-status-bar-blur-audit-deep` | Introduced with: The status-bar blur is everywhere: one band in the window, over every screen, presentation and transition (#358) | #358 | `StatusBarBlurAudit.swift:149` | — | **dev tool** |
| `-top-fade-lab` | Introduced with: Top fade (#2286): the fade measured, the clearance on the first ink, not its frame (#2304) | #2286, #2304 | `TopFadeLab.swift:21` | — | **dev tool** |
| `-top-fade-lab-dark` | Introduced with: Top fade (#2286): the fade measured, the clearance on the first ink, not its frame (#2304) | #2286, #2304 | `TopFadeLab.swift:26` | — | **dev tool** |

#### DesignSystem (9)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-bar-touch-audit` | Introduced with: Bars: a tap in a bar's area no longer reaches the content behind (#562) (#595) | #562, #595 | `Components/BarTouchAudit.swift:45` | — | **dev tool** |
| `-foryou-backdrop-off` | TRUE, after measuring the alternative. | — | `Components/PagedTabBar.swift:184` | — | **rejected**: the measured alternative; For You leftover |
| `-haptics-log` | A `haptic <role>` line per play — the simulator's QA hook (it has no Taptic Engine: a sim run can only check that the right role fired). | #1882, #1890 | `Foundation/Haptics.swift:297` | — | **dev tool** |
| `-hero-blur-material` | The public-API alternative this view rejected — one `UIVisualEffectView` blur under a gradient mask over the same climb — in place of the baked… | #331 | `Components/HeroBannerFade.swift:1092` | — | **rejected**: the alternative the view rejected, never shipped |
| `-hero-blur-trace` | Introduced with: Profile and place banners: identity row beside the avatar, the picture runs out through a progressive blur to the… | #331 | `Components/HeroBannerFade.swift:1067` +3 | — | **dev tool** |
| `-lens-pull-demo` | Introduced with: Selector lens (#2905): pulled, the lens and its title ride the bar's give together — the title inside the lens stays… | #2905, #2908 | `Components/SelectorLensPullDemo.swift:27` | — | **dev tool** |
| `-lens-trace` | (#1905, #2905): a line per frame drawn while the lens is held, to read on a DEVICE where the row and the lens are drawn (the simulator's injected… | #1905, #1954, #2905 | `Components/SelectorLiquidLens+Row.swift:101` | — | **dev tool** |
| `-section-title-audit` | Every title on screen prints where it stands — its first letter's distance from its surface's leading edge and from the window's, and the gaps of… | #332 | `Components/SectionTitleView.swift:579` | — | **dev tool** |
| `-tabbar-shape-trace` | Introduced with: One tab bar for two screens, and an inbox that agrees with itself about unread (#88) | — | `Components/IconSelectorBar.swift:571` +6 | — | **dev tool** |

#### Feed (66)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-comment-streams-delay` | Introduced with: A debug switch lands the comment streams late, so a page already on screen can be filmed filling its band (#210) | #210 | `ViewModels/FeedViewModel.swift:511` | — | **dev tool** |
| `-comments-log` | Introduced with: Feed prewarm (#2855, 1): a text page's first comments are warmed with its post — the feed's settle warms the Popular… | #2844, #2855, #2857 | `Comments/CommentsRepository.swift:551` | — | **dev tool** |
| `-danmaku-outline-ink` | Introduced with: Danmaku (#2339): the blurred capsules go; each reaction wears a thin outline and a light shadow (#2355) | #2339, #2355 | `Snap/SnapCommentTickerView.swift:1182` | — | **rejected**: #2339's comparison; the default was picked |
| `-danmaku-outline-width` | Introduced with: Danmaku (#2339): the blurred capsules go; each reaction wears a thin outline and a light shadow (#2355) | #2339, #2355 | `Snap/SnapCommentTickerView.swift:1179` | — | **rejected**: #2339's comparison; the default was picked |
| `-dismiss-lock-log` | Whether the freeze actually REACHED a stream. | #105 | `Snap/SnapZoomDestination.swift:985` | — | **dev tool** |
| `-dump-bars` | Prints the navigation view hierarchy (class, frame, alpha, hidden) plus each toolbar item's superview chain ~5s after appear — the tool that pins… | — | `Snap/SnapFeedDebugHooks.swift:349` | test | **dev tool** |
| `-engage-profile` | Introduced with: Comment zone, engagement performance, and the feed's transitions (#99) | — | `Snap/SnapOpeningRequests.swift:163` | doc | **dev tool** |
| `-feed-cold-open` | — see `FeedPlaybackWarms.isColdOpenForced`. | #137 | `Data/FeedRepository.swift:314` +2 | doc | **dev tool** |
| `-feed-open-wallet` | Presents the wallet sheet over the feed ~2s after settle — the header badge opens it on tap, which the sim can't deliver. | #116 | `Snap/SnapFeedDebugHooks.swift:208` | doc | **dev tool** |
| `-glass-log` | Introduced with: The comments layout owns the whole screen, and agrees with itself about light and dark (#97) | — | `Snap/SnapGlassCardView.swift:86` | — | **dev tool** |
| `-hero-demo-grab` | Dismiss the pushed post by grab once it lands, so a scripted run can see the surface UNDERNEATH in its returned state. | #106 | `Snap/SnapFeedAssembly+HeroOpening.swift:195` | doc | **dev tool** |
| `-landing-probe` | The replica's caption against the page's, in window space, at the instant one fades into the other. | #206 | `Snap/SnapZoomDestination.swift:563` | doc | **dev tool** |
| `-landing-surface-probe` | Introduced with: Map hero: the marker's picture is revealed at its native aspect (#539, defect 2) (#624) | #539, #624 | `Snap/SnapMediaCardView.swift:432` | — | **dev tool** |
| `-media-audit` | Every page that configures WITHOUT a media payload, and under `-rich-media` whether that is by design. | — | `DebugDashboardTools.swift:321` +3 | test | **dev tool** |
| `-media-log` | Introduced with: Rich-media fixtures + For You autoplay + the hero transition (rescued stack tail of #81/#82) (#84) | — | `SchemeRoutingImageFetcher.swift:113` +16 | test | **dev tool** |
| `-media-wait-grace` | Introduced with: What a page is playing, waiting for, and worth — said on the page (#131) | #131 | `Snap/SnapMediaWait.swift:40` | — | **dev tool** |
| `-no-comment-seed` | The FIRST push of a post, as a device sees it before the grid has prefetched anything — the streams land by the load alone, after the flight. | #208 | `ViewModels/FeedViewModel.swift:453` | — | **dev tool** |
| `-no-text-reveal` | Introduced with: A card wears a "..." instead of a follow button, and the text reveal ships everywhere (#125) | #125 | `Snap/TextRevealInstaller.swift:45` | doc | **rejected**: the plain push the reveal replaced |
| `-no-toolbar` | The upper bound on what trimming the footer can buy. | — | `Snap/SnapToolbarComposer.swift:184` | — | **dev tool** |
| `-occlusion-log` | When the driver runs, stops, and what each mask covers. | #484, #592 | `Snap/PersonOcclusion.swift:182` | — | **dev tool** |
| `-paging-hold-log` | (#2855): the hold past the last loaded post — each ask, each page landed or failed, each move on — timed. | #2855, #2860 | `Snap/SnapPageLoaders+Hold.swift:140` | — | **dev tool** |
| `-panel-stage-hold` | (#2855): no staged build for that long after the feed first stages — a page swiped onto shows its stand-in, for the captures. | #2704, #2715, #2844 | `Snap/SnapRestingPanelStaging.swift:100` | — | **dev tool** |
| `-panel-stage-log` | (#2855): each staged build of a text page's panel and each mount, timed. | #2704, #2715, #2844 | `Snap/SnapRestingPanelStaging.swift:298` | — | **dev tool** |
| `-pill-no-landing-install` | Introduced with: The author pill's initials are a disc from the first frame, and a new author gets the bar's own transition (#277) | #277 | `Snap/SnapAuthorBar.swift:226` | — | **dev tool** |
| `-quick-composer-open` | (#2913): the active page's quick composer up, as its 💬 opens it — the media page's, or the text page's. | #2913, #2919 | `Snap/SnapFeedDebugHooks.swift:331` +1 | — | **dev tool** |
| `-save-elsewhere` | (#1067): toggles the active post's save `seconds` (default 3) after appearing THROUGH THE APP'S PILE, as a card or a grid saves — never this… | #1067, #1073 | `Snap/SnapFeedDebugHooks.swift:255` +2 | — | **dev tool** |
| `-scrim-white-page` | A flat white page under the scrim, to measure it as the reference was measured (#2175). | #2175, #2179 | `Snap/SnapChromeView.swift:292` | — | **dev tool** |
| `-scrub-log` | Introduced with: Scrubbing a clip's bar is fluid and frame-accurate (#270) | #270 | `Snap/SnapCellPlayback.swift:387` +1 | — | **dev tool** |
| `-scrub-tolerance` | Introduced with: Scrubbing a clip's bar is fluid and frame-accurate (#270) | #270 | `Snap/SnapCellPlayback.swift:338` | — | **rejected**: the A/B of #270's frame-accurate scrub |
| `-search-open-card` | Introduced with: Hashtag page: text posts open as windows, Recent cards land without a drop (#924) (#949) | #924, #949 | `PostSetSurfaceViewController.swift:604` | doc | **dev tool** |
| `-search-open-post` | Introduced with: The bar's trailing bubble is a camera, and search moved into the headers (#152) | #152 | `PostSetSurfaceViewController.swift:570` | doc | **dev tool** |
| `-snap-auto-dismiss` | The delay (2.5s by default) lets a run page first (`-snap-fling`, +3s) and film the close from another post on any surface (#951), not only For… | #951 | `Snap/SnapFeedDebugHooks.swift:89` +1 | doc | **dev tool** |
| `-snap-comments-close` | Dismisses the engagement N seconds after it opens, landing the page back at rest. | — | `Snap/SnapFeedDebugHooks.swift:311` | doc | **dev tool** |
| `-snap-comments-demo` | Opens the comments engagement on the active page ~2.5s after appear (after any `-snap-start-index` jump at 1.5s settles) — the mutated layout can be… | — | `Snap/SnapFeedDebugHooks.swift:291` +1 | doc | **dev tool** |
| `-snap-comments-reopen` | Taps the entry point again N seconds after the close. | — | `Snap/SnapFeedDebugHooks.swift:319` | doc | **dev tool** |
| `-snap-emote-strip-offset` | (#2651): the footer's emote strip slid that far on every page, the icons folded with it (#2779) — the mid-fold and folded captures. | #2651, #2657, #2779 | `Snap/SnapPageFooter.swift:292` | doc | **dev tool** |
| `-snap-fling` | Scrolls the pager one page at a time the way a FLICK does — a stream of small offset changes, each with its own delegate callback, then a settle. | #131 | `Snap/SnapFeedDebugHooks.swift:125` +1 | doc | **dev tool** |
| `-snap-fling-back` | Introduced with: Toolbar author pill: UIKit's own item replacement, swapped on the playback hand-off (#1791) (#1837) | #1791, #1837 | `Snap/SnapFeedDebugHooks.swift:128` | — | **dev tool** |
| `-snap-fling-drive` | (#2855): an engaged text page turns through its drive, as a finger does — the spring the scroll used to run inside. | #2855, #2861 | `Snap/SnapFeedViewController+QA.swift:150` | — | **dev tool** |
| `-snap-fling-dwell` | Introduced with: Video byte cache on disk and a real preload of the next videos (#895) (#1000) | #895, #1000 | `Snap/SnapFeedViewController+QA.swift:175` | — | **dev tool** |
| `-snap-fling-steps` | Introduced with: Feed pills: a swap is always seen blurred, at any scroll speed (#627) (#655) | #627, #655 | `Snap/SnapFeedViewController+QA.swift:168` | — | **dev tool** |
| `-snap-page-back-demo` | The same drive downward — the previous post (#2058). | #2058, #2063 | `Snap/SnapFeedDebugHooks.swift:107` +1 | — | **dev tool** |
| `-snap-page-demo` | Drive the page swipe once the feed has settled, so the animated page change can be filmed. | #130 | `Snap/SnapFeedDebugHooks.swift:100` +1 | doc | **dev tool** |
| `-snap-scroll-demo` | Animated-scrolls one page forward shortly after settle, so a page *transition* can be recorded in the sim (scroll gestures can't be injected) — the… | — | `Snap/SnapFeedDebugHooks.swift:271` | doc | **dev tool** |
| `-snap-share-demo` | Introduced with: Messages (#2719): a post's share sheet selects people and groups, adds a note and sends in place behind… | #2719, #2734 | `Snap/SnapFeedDebugHooks.swift:370` +2 | — | **dev tool** |
| `-snap-side-list-open` | (QA, #1509): the side list opens a beat after the feed lands, to film or measure its open pose. | #1509, #1520 | `Snap/SnapFeedViewController.swift:860` | doc | **dev tool** |
| `-snap-sound-sheet` | Opens the active page's sound sheet — the attribution's tap — once the page (or `-snap-start-index`'s target) is settled; `large` then raises it to… | #296 | `Snap/SnapFeedDebugHooks.swift:167` +3 | doc | **dev tool** |
| `-snap-start-index` | Introduced with: Text-post landing: the flight card crossfades to the page it lands on (#38) | — | `Snap/SnapFeedDebugHooks.swift:140` +2 | UI test, doc | **dev tool** |
| `-snap-start-paused` | Introduced with: Snap feed: tap toggles play/pause; comments move to a rail button (#27) | — | `Snap/SnapFeedDebugHooks.swift:355` | doc | **dev tool** |
| `-sound-sheet-open` | Introduced with: A story flies its video live, a Following video card takes off without black frames, a chunk tile closes from a text… | #321 | `Snap/Sound/SoundSheetViewController+QA.swift:30` +1 | doc | **dev tool** |
| `-sound-sheet-trace` | A finger that SCROLLED the posts. | #296 | `Snap/Sound/SoundSheetViewController.swift:1475` +2 | — | **dev tool** |
| `-strip-browse` | Introduced with: Carousel strip: slide along it to browse the pages Kuaishou-style — a filmstrip replaces the segments, a haptic per… | #1734, #1735 | `Snap/SnapChromeMediaStrip.swift:91` | doc | **dev tool** |
| `-strip-browse-release` | And lets go 4 s later. | #1734, #1735 | `Snap/SnapChromeMediaStrip.swift:100` | doc | **dev tool** |
| `-tabbar-flag` | The A/B this decision rests on. | #107 | `Snap/SnapFeedAssembly+HeroOpening.swift:225` | — | **rejected**: the A/B behind the hand-managed hide, decided |
| `-text-post-comment` | Introduced with: The "+" menu's Text Post is a text post's own page, born empty, in a sheet (#159) | #159 | `TextPost/TextPostComposerViewController.swift:754` | doc | **dev tool** |
| `-text-post-send` | Introduced with: The "+" menu's Text Post is a text post's own page, born empty, in a sheet (#159) | #159 | `TextPost/TextPostComposerViewController.swift:941` | doc | **dev tool** |
| `-text-post-type` | Introduced with: The "+" menu's Text Post is a text post's own page, born empty, in a sheet (#159) | #159 | `TextPost/TextPostComposerViewController.swift:938` | doc | **dev tool** |
| `-text-swipe-demo` | Optional second argument: how long to wait. | — | `Snap/SnapFeedAssembly+PlainOpening.swift:343` +2 | — | **dev tool** |
| `-text-swipe-demo-horizontal` | Introduced with: Map hierarchy bands, and the dismiss transition they exposed (#134) | #134 | `Snap/SnapFeedAssembly+PlainOpening.swift:354` | — | **dev tool** |
| `-ticker-demo` | A band with nothing to play plays samples — the mock corpus rarely has enough reaction-shaped comments to fill one, and the letters' outline (#2339)… | #2172, #2178, #2339 | `Snap/SnapCommentTickerView.swift:341` | — | **dev tool** |
| `-ticker-trace` | Introduced with: The flight replica keeps the page's insets, a seed decides the comment band, and the ticker pre-fills only once it has… | #206 | `Snap/SnapCommentTickerView.swift:1024` +4 | doc | **dev tool** |
| `-tile-card-close-demo` | Optional second argument: how long to wait. | #134 | `Snap/SnapFeedAssembly+HeroOpening.swift:343` +1 | — | **dev tool** |
| `-viewport-probe` | Introduced with: Playback: a clip pauses under whatever covers it — every presentation by default, seen by the window, through one… | #1970, #1974 | `Snap/SnapFeedViewController.swift:1011` +1 | — | **dev tool** |
| `-wallet-demo-boost` | Boosts the ACTIVE post through the real spend path (wallet debit → haptic → "+N" float) shortly after settle — the rail anchor opens it on tap,… | #116 | `Snap/SnapFeedDebugHooks.swift:219` +1 | doc | **dev tool** |
| `-wallet-demo-shot` | Boosts the ACTIVE post through the real spend path (wallet debit → haptic → "+N" float) shortly after settle — the rail anchor opens it on tap,… | #360 | `Snap/SnapFeedDebugHooks.swift:219` +1 | doc | **dev tool** |
| `-wallet-demo-undo` | Takes back the active post's session boosts ~2s after `-wallet-demo-boost` landed them — the menu's Undo entry, minus the long-press the sim can't… | #116 | `Snap/SnapFeedDebugHooks.swift:240` | doc | **dev tool** |

#### Instrumentation (2)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-interaction-latency` | Introduced with: Responsiveness audit: every action within 100 ms — the instrument, UIKit's floor, the inventory, and the first fixes… | #2116, #2130 | `InteractionLatency.swift:340` | UI test, test, doc | **dev tool** |
| `-interaction-latency-hud` | Introduced with: Responsiveness audit: every action within 100 ms — the instrument, UIKit's floor, the inventory, and the first fixes… | #2116, #2130 | `InteractionLatency.swift:341` | doc | **dev tool** |

#### Maps (54)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-blend-frame-log` | Whether the two operands are actually TRACKING the card. | #134 | `Views/PinCardView.swift:1786` | — | **dev tool**: cluster era (#2675): check it still means something |
| `-current-country` | Introduced with: Location opens the country the device is in (#445) (#475) | #445, #475 | `Countries/CountryAccessService.swift:118` +12 | — | **dev tool** |
| `-focus-pull-slow` | Introduced with: Map hero: the live video takes over on the sheet's frame, with a focus pull (#625) (#632) | #625, #632 | `Views/PinCardView.swift:1000` | — | **dev tool** |
| `-map-edge-zoom-demo` | With `-map-edge-zoom`, a scripted grab on the right strip a few seconds after launch — up (or down) about four levels, held 6 s, let go — logged as… | #2668, #2671 | `Canvas/Mapbox/MapboxCanvas+EdgeZoom.swift:29` +1 | doc | **dev tool** |
| `-map-edge-zoom-reveal-log` | With the edge zoom, the rail's tick wave as drawn, logged after each show and hide (`[edge-zoom] reveal`). | #2668, #2672 | `Canvas/Mapbox/MapboxCanvas+EdgeZoom.swift:27` | doc | **dev tool** |
| `-map-faces-no-backdrop` | The faces draw an icon's disc opaque, no blur of the map behind — `-map-faces-run` with and without it gives the blur's cost (#2756). | #2756, #2762 | `Canvas/Mapbox/Faces/MapboxCanvas+FacesQA.swift:31` | — | **dev tool** |
| `-map-faces-run` | The unattended budget run — rest, pan, zoom reflow, globe turn, the globe ↔ Mercator switch — one `MAPFACES phase` line each (#2628). | #2607, #2627, #2628 | `Canvas/Mapbox/Faces/MapboxCanvas+FacesQA.swift:35` | doc | **dev tool** |
| `-map-faces-sweep` | Holds at a ladder of zooms over Paris, then turns the globe, each hold logged with its overlaps and its faces past the horizon — the captures'… | #2607, #2627, #2628 | `Canvas/Mapbox/Faces/MapboxCanvas+FacesQA.swift:37` | doc | **dev tool** |
| `-map-faces-synthetic` | N extra faces around Paris and the world, with drawn pictures, for the budget at a known count (#2628). | #2607, #2627, #2628 | `Canvas/Mapbox/Faces/MapboxCanvas+FacesQA.swift:32` | doc | **dev tool** |
| `-map-free-demo` | On at a third across, two thirds down, 6 s in; off 5 s later — the ripple and the edge light, filmed with no hand. | #2809, #2812, #2815 | `Canvas/Mapbox/Snapped/MapboxCanvas+FreeMode.swift:25` | — | **own issue (#2945)** |
| `-map-free-indicator` | Introduced with: Map, snapped mode (#2809): a double tap on the ground toggles a lasting free mode — a ripple, an edge light, the three… | #2809, #2812, #2815 | `Canvas/Mapbox/Snapped/MapFreeMode.swift:147` | — | **own issue (#2945)** |
| `-map-icon-hud` | Introduced with: Markers wear what the post is, not who wrote it (#143) | #143 | `MapsViewController+QA.swift:741` | script, doc | **dev tool** |
| `-map-icon-hud-log` | Whether the top three's lines are printed. | #143 | `Canvas/Mapbox/Faces/MapboxCanvas+FacesTopThree.swift:155` +3 | doc | **dev tool** |
| `-map-icon-policy` | Pins the motion state from launch. | #143 | `MapsViewController+QA.swift:737` | — | **dev tool** |
| `-map-swipe-hold` | With `-map-snapped-nav` and `-map-swipe-target`, a one-finger swipe of (dx, dy) points held on the focused face 10 s after launch — the target's… | #2906, #2911 | `Canvas/Mapbox/Snapped/MapboxCanvas+Snapped.swift:44` | — | **removed (#3037)** |
| `-map-top-three-at` | With `-map-top-three-run`: `<lat>,<lng>`, where the run starts instead of the mock's Paris posts. | #2629, #2645, #2647 | `Canvas/Mapbox/Faces/MapboxCanvas+FacesTopThree.swift:208` | doc | **dev tool** |
| `-map-top-three-open` | With `-map-top-three-run`: `[rank]`, after the first rest the post of that rank (1, the biggest disc, by default) is opened (its hero); `heard`, the… | #2637, #2644, #2769 | `Canvas/Mapbox/Faces/MapboxCanvas+FacesTopThree.swift:235` +2 | doc | **dev tool** |
| `-map-top-three-run` | The top three's scripted run (#2637) — rest, small pan, the sheets' budget, a re-pick, back — `MAPFACES top3` at each rest. | #2637, #2644 | `Canvas/Mapbox/Faces/MapboxCanvas+FacesQA.swift:39` +1 | doc | **dev tool** |
| `-map-top-three-sheets-qa` | QA: every face among the three animates a sheet — a photo or a text post a clip's — for the budget with three sheets (#2637). | #2637, #2644 | `Canvas/Mapbox/Faces/MapFacesScene+TopThree.swift:154` | doc | **dev tool** |
| `-map-top-three-zoom` | With `-map-top-three-run`: `<zoom>`, the run's zoom (13 by default). | #2637, #2644 | `Canvas/Mapbox/Faces/MapboxCanvas+FacesTopThree.swift:221` | doc | **dev tool** |
| `-map-zoom-tilt-run` | The zoom tilt's unattended run (#2668, part 2) — City, a zoom to Street (an ease, or the edge zoom's scripted thumb with `edge`), a pan at Street, a… | #2668, #2672 | `Canvas/Mapbox/MapboxCanvas+ZoomTiltQA.swift:21` +1 | script, test, doc | **own issue (#2944)** |
| `-mapbox-road-labels-off` | The Mapbox base without its road names, for the owner to judge (#2612). | #2612, #2624 | `Canvas/Mapbox/MapboxBaseStyle.swift:50` | test | **pending**: #2612: labels on, the switch kept available |
| `-mapbox-theme` | The Mapbox base in Standard's monochrome theme instead of faded, for the owner's comparison (#2612). | #2612, #2624 | `Canvas/Mapbox/MapboxBaseStyle.swift:49` | test | **pending**: #2612: faded chosen, monochrome kept available |
| `-maps-a11y-activate` | With the dump, activates the n-th element once, as a VoiceOver double tap does (#2614). | #2607, #2614, #2632 | `Canvas/Mapbox/MapboxAccessibility.swift:28` | — | **dev tool** |
| `-maps-a11y-dump` | The Mapbox map builds its VoiceOver elements without VoiceOver and prints them at every build, in reading order (#2614). | #2607, #2614, #2632 | `Canvas/Mapbox/MapboxAccessibility.swift:27` | doc | **dev tool** |
| `-maps-camera-log` | Introduced with: The map is one continuous flat standard map at every zoom, with no globe (#308) | #308 | `MapsViewController+QA.swift:196` | — | **dev tool** |
| `-maps-country-region` | Open at the COUNTRY band. | #117 | `MapsViewController+QA.swift:67` | — | **dev tool**: cluster era (#2675): check it still means something |
| `-maps-demo-grab` | Introduced with: Interactive dismissal: free 2D grab with detach feedback; fix cancel hang (#32) | — | `MapsViewController+Canvas.swift:363` +1 | doc | **dev tool** |
| `-maps-follow-place` | Introduced with: The cluster gallery grows into a Place Profile: banner, metrics, three tabs (#121) | #121 | — | — | **dead**: declared, never read |
| `-maps-force-video` | Introduced with: Maps core surface: pin hero transition, snap-feed native header, transition polish (#30) | — | `Data/GeoDiscoveryRepository.swift:201` | UI test, doc | **dev tool** |
| `-maps-log-gate` | Introduced with: The map's video half, made honest: one picture per post, and a flight that carries it (#147) | #147 | `MapsViewController.swift:175` | — | **dev tool** |
| `-maps-log-sheets` | The ONE question four rounds of fixture archaeology never actually asked — does a sheet id reach this pin? | #147 | `MapsFeatureBuilder.swift:269` | — | **dev tool** |
| `-maps-long-titles` | Introduced with: Map sub-filters: two-section sheet, multi-selection, magnetic pill snapping (#61) | — | — | — | **dead**: declared, never read |
| `-maps-nav-drag` | Introduced with: Markers wear what the post is, not who wrote it (#143) | #143 | `MapsViewController+QA.swift:608` | doc | **dev tool** |
| `-maps-nav-sweep` | Introduced with: Markers wear what the post is, not who wrote it (#143) | #143 | `MapsViewController+QA.swift:697` | doc | **dev tool** |
| `-maps-offer-country` | Introduced with: Country purchase sheet: a close item top-left with the content behind the bar, and the place page's place info (#1600)… | #1600, #1614 | `MapsViewController+Countries.swift:65` | doc | **dev tool** |
| `-maps-offer-log` | Introduced with: Closing a locked country's offer flies the map back as the sheet starts down, not once it has gone (~510 ms → ~1 ms)… | #361 | `Countries/OfferCloseFlight.swift:84` | — | **dev tool** |
| `-maps-open-first-pin` | Introduced with: Maps core surface: pin hero transition, snap-feed native header, transition polish (#30) | — | `MapsViewController+QA.swift:482` +1 | UI test, doc | **dev tool** |
| `-maps-open-first-text-pin` | Introduced with: Text posts arrive on the map, as circles that push instead of flying (#111) | #111 | `MapsViewController+QA.swift:480` +1 | UI test, doc | **dev tool** |
| `-maps-open-post` | Open THAT post, not whichever one happens to be first. | #145 | `MapsViewController+QA.swift:469` | doc | **dev tool** |
| `-maps-pin-favorite` | Adds or removes that person from the favourites ~2s in, while the map is on screen — the edit a profile's menu makes from another screen. | — | `MapsViewController+QA.swift:142` | doc | **dev tool**: read raw; its declaration is unused |
| `-maps-query-log` | What one tile query costs — the round trip (the mock's whole-corpus walk included) and the place decoration, on the main actor — against how many… | #368 | `ViewModels/MapsViewModel.swift:206` | — | **dev tool** |
| `-maps-reset-favorites` | Introduced with: Map filter bars: liquid-glass pills, sticky All header, persisted favorites, dynamic sub-filters (#60) | — | `Data/MapFavoritesStore.swift:69` | — | **dev tool** |
| `-maps-set-region` | Introduced with: Clusters climb a ladder: cities into their region, regions into France (#117) | #117 | `MapsViewController+QA.swift:409` | doc | **dev tool**: cluster era (#2675): check it still means something |
| `-maps-soak` | Introduced with: The map's navigation, made observable: one gate, two leaks, and a soak that can finally run (#148) | #148 | `MapsViewController+QA.swift:386` +1 | — | **dev tool** |
| `-maps-soak-camera` | With `-maps-soak`: every cycle moves the camera first — turns both ways and past 180°, north, the tilt, the date line both ways, a pinch — and opens… | #2725, #2741 | `MapsViewController+FaceSoak.swift:38` | — | **dev tool** |
| `-maps-tight-region` | Open at level 13 (span 0.045°, ~6.4 km diagonal), framing almost the same pins as the default view. | #114 | `MapsViewController+QA.swift:56` | doc | **dev tool**: cluster era (#2675): check it still means something |
| `-maps-trace-chrome` | Introduced with: Maps: keep the filter bars grounded through a pin flight (#79) | — | `MapsViewController+QA.swift:215` | — | **dev tool** |
| `-maps-wide-region` | Open zoomed out far enough that the mock pins collapse into clusters — for screenshotting/driving cluster UI in the sim, where pinch gestures can't… | — | `MapsViewController+QA.swift:43` | doc | **dev tool**: cluster era (#2675): check it still means something |
| `-maps-zoom-sweep` | Introduced with: The map is one continuous flat standard map at every zoom, with no globe (#308) | #308 | `MapsViewController+QA.swift:655` | — | **dev tool** |
| `-maps-zoom-timeline` | The zoom's timeline (#2758) — the gesture's start and end, each query sent, the tile and the counts answered, the diff applied, the markers drawn —… | #2758, #2765 | `Model/MapZoomTimeline.swift:20` | — | **dev tool** |
| `-no-focus-pull` | Introduced with: Map hero: the live video takes over on the sheet's frame, with a focus pull (#625) (#632) | #625, #632 | `Views/PinCardView.swift:995` | — | **rejected**: the arm without the shipped focus pull |
| `-open-country-shop` | Introduced with: A Countries shop sells the locked countries, from the map and from the wallet (#259) | #259 | `MapsViewController+QA.swift:174` | doc | **dev tool** |
| `-text-swipe-demo-again` | A SECOND attempt, 2s after the first — the cancel-then-close-again route. | #286 | `MapsViewController+QA.swift:584` | — | **dev tool** |

#### MediaCore (4)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-avatar-play-log` | Each play's screen, rule, frames and loops, when it ended, and each refusal's reason. | #1742, #1743 | `AnimatedAvatar/AnimatedAvatarPlayer.swift:508` | — | **dev tool** |
| `-avatar-rounds` | Introduced with: Animated avatars: the still is the picture, a play is one seamless pass, and random staggered rounds replace scroll… | #1424, #1436 | `AnimatedAvatar/AnimatedAvatarRounds.swift:73` | test | **dev tool** |
| `-cache-audit` | Introduced with: Images on CacheKit: byte budget, decode at display size, own disk cache, priority-aware prefetch (#894) (#991) | #894, #991 | `CacheAudit.swift:27` +4 | test, doc | **dev tool** |
| `-launch-log` | Introduced with: Launch: open on Shots, its first page from disk, the first post's picture and player warmed while the shell builds;… | #1765, #1766 | `LaunchTimeline.swift:49` | — | **dev tool** |

#### MediaPlayback (6)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-avplayer-render` | Introduced with: Rich-media fixtures + For You autoplay + the hero transition (rescued stack tail of #81/#82) (#84) | — | `VideoRenderFlags.swift:36` | script, test, doc | **pending**: the legacy AVPlayerLayer path, CI runs it twice |
| `-avsbdl-log` | Whether the tile had a cover AT THE MOMENT playback started. | — | `VideoRenderFlags.swift:48` +1 | — | **dev tool** |
| `-carousel-audit` | Introduced with: A card's chrome says what can be pressed, and a carousel plays the page you are on (#127) | #127 | `DebugDashboardTools.swift:322` +4 | UI test, test | **dev tool** |
| `-composed-probe` | ⚠️ **A PROBE, RESOLVED ONCE.** Under `-composed-probe` every restart and every failure is printed with the time it was asked for — "the canvas… | #170 | `ComposedFrameReader.swift:318` +1 | — | **dev tool** |
| `-poster-log` | Every visibility decision, unconditionally. | — | `VideoRenderView.swift:429` | — | **dev tool** |
| `-sound-log` | Who is heard, as the audible surface moves — and a census of every player's mute each time it changes (`debugSoundCensus`). | #297 | `FeedSoundSession.swift:351` +1 | — | **dev tool** |

#### MediaUI (1)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-avatar-motion` | Introduced with: Animated avatars (#2454): one motion rule per screen, in one table (#2573) | #2454, #2573 | `AnimatedAvatar/AvatarMotionPolicy.swift:186` | test | **dev tool** |

#### Notifications (3)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-notifications-read-demo` | Every row read in place two seconds after the list is on screen (#2891): the dots go, nothing else moves. | #2891, #2900 | `Views/NotificationsViewController.swift:461` | — | **dev tool** |
| `-notifications-select-demo` | The select mode on two seconds after the list is on screen, off two seconds later (#2891): the circle and the dot column, filmed. | #2891, #2900 | `Views/NotificationsViewController.swift:462` | — | **dev tool** |
| `-notifications-show-more` | Introduced with: Notifications open as a left drawer behind the app, and the list is redesigned (#299) | #299 | `Views/NotificationsViewController.swift:445` | doc | **dev tool** |

#### Place (9)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-maps-place-open-tile` | Opens a post from whichever tab is up, which is the gesture that decides where a dismissal has to come BACK to. | #134 | `PlaceProfileViewController.swift:391` +1 | doc | **dev tool** |
| `-maps-place-pop-demo` | Introduced with: Map hierarchy bands, and the dismiss transition they exposed (#134) | #134 | `PlaceProfileViewController+QA.swift:25` | doc | **dev tool** |
| `-maps-place-scroll` | ⚠️ WAITS FOR THE PAGE'S POSTS, not for 2s. | #134 | `PlaceProfileViewController.swift:295` | — | **dev tool** |
| `-maps-place-tile-dismiss` | Grabs the feed that tile just opened, back to this page. | #134 | `PlaceProfileViewController.swift:434` +1 | doc | **dev tool** |
| `-maps-place-tile-dismiss-vertical` | Introduced with: Map hierarchy bands, and the dismiss transition they exposed (#134) | #134 | `PlaceProfileViewController.swift:442` | — | **dev tool** |
| `-place-ink-audit` | The WCAG contrast of the name and the counters against the pixels rendered behind them, once the banner's picture is in (it lands after the posts,… | #327 | `PlaceProfileViewController.swift:274` | — | **dev tool** |
| `-place-pull-refresh` | A finger's pull past the threshold, through the screen's own pull path and the app's rule (#2235), and says how long the spinner ran — or `[qa] GAVE… | #349, #2235 | `PlaceProfileViewController.swift:357` | doc | **dev tool** |
| `-place-scroll-sweep` | Once the page holds posts and its picture, scrolls it from the top to 240pt and back, frame by frame, 3s each way — the profile's… | #341 | `PlaceProfileViewController.swift:314` +1 | — | **dev tool** |
| `-place-stretch-sweep` | The profile's `-profile-stretch-sweep` — the page pulled past its top, the banner stretching, held, let go and settled (`HERO-SCROLL… | #345, #2235 | `PlaceProfileViewController.swift:335` +1 | — | **dev tool** |

#### PostGrid (6)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-embed-catalog` | Introduced with: Channel showcases (#2216, part 1): the embed on a text post, one shared card, Join / Request from the post's page… | #2216, #2234 | `App/Shell/DebugDashboardWiring.swift:190` +1 | test | **dev tool** |
| `-glass-play-mark` | Introduced with: Paused clip: a Liquid Glass play triangle prototype behind -glass-play-mark (closes #1369) (#1418) | #1369, #1418 | `Cells/GlassPlayMark.swift:38` +1 | doc | **pending**: #1369: kept for a device look, never taken |
| `-grid-bitrate-cap` | Introduced with: Rich-media fixtures + For You autoplay + the hero transition (rescued stack tail of #81/#82) (#84) | — | `Playback/GridVideoPlaybackCoordinator.swift:84` | — | **dev tool** |
| `-grid-playback-log` | Timestamped start/stop trace under `-grid-playback-log`. | — | `Playback/GridVideoPlaybackCoordinator.swift:1532` +2 | test | **dev tool** |
| `-live-backdrop-log` | Introduced with: A fitted clip's blurred band plays with the video (#271) | #271 | `Cells/LiveMediaBackdrop.swift:418` | — | **dev tool** |
| `-wallet-log` | One line per stake, refusal and undo (`StakeSession`), on every surface. | #116 | `Staking/StakeSession.swift:358` | doc | **dev tool** |

#### PostSurfaces (13)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-author-badge-trace` | Introduced with: Shots: one relation binding for every author pill, so the author in the page wears its badge on the first pass (#1972)… | #1972, #1975 | `AuthorMarkBinding.swift:141` | — | **dev tool** |
| `-foryou-segments-log` | Introduced with: For You (experimental, -foryou-paired-vertical): vertical media as Following cards side by side, in blocks of 2 to 6… | #367 | `Grid/PostGridPageView.swift:684` | — | **dev tool**: For You era name, its engine lives on |
| `-foryou-visibility-log` | Introduced with: For You: the Chaotic Slice grid — a BSP tiling with immutable slices (#85) | — | `Grid/PostGridPageView.swift:3009` | — | **dev tool**: For You era name, its engine lives on |
| `-gallery-tile-info-log` | Which tile wears what — the flat index `-foryou-open` / `-foryou-gallery-open` take, to film a worded tile's flight. | #376 | `Grid/PostGridPageView.swift:4166` | — | **dev tool** |
| `-list-jump-trace` | Introduced with: For You's pushed lists wear large titles, hold still when a post closes, and Friends shows New/Recent like Following;… | #323 | `Grid/PostGridPageView.swift:2943` +1 | — | **dev tool**: For You era name, its engine lives on |
| `-list-jump-unpinned` | Introduced with: For You's pushed lists wear large titles, hold still when a post closes, and Friends shows New/Recent like Following;… | #323 | `Grid/PostGridPageView.swift:2897` | — | **rejected**: the old behaviour of the pushed-list pin |
| `-pill-no-face` | Introduced with: The author pill's initials are a disc from the first frame, and a new author gets the bar's own transition (#277) | #277 | `SnapAuthorIdentityView.swift:238` | — | **dev tool** |
| `-pill-probe` | Introduced with: The author pill's initials are a disc from the first frame, and a new author gets the bar's own transition (#277) | #277 | `BarItemContentTransition.swift:206` +5 | — | **dev tool** |
| `-preview-launch-log` | Introduced with: Long-press preview: the card's path opens without waiting on UIKit, and a shrunk platter is found (#1888) (#1891) | #1888, #1891 | `Grid/Shelf/PostPreviewViewController.swift:643` | — | **dev tool** |
| `-preview-launch-miss` | The card's path, to film it. | #1888, #1891 | `Grid/Shelf/PostPreviewViewController.swift:523` | — | **dev tool** |
| `-scroll-stop-trace` | Introduced with: For You: a fast fling glides through page landings — a refresh control's end with no refresh leaves the list alone… | #2097, #2109 | `Grid/ScrollStopTrace.swift:19` | test | **dev tool**: For You era name, its engine lives on |
| `-warm-log` | Introduced with: Clips are kept across a carousel, and the comment count opens the thread (#128) | #128 | `PostOpenWarm.swift:169` | doc | **dev tool** |
| `-zoom-blend-log` | WHY there is no picture, which is the only part of this a caller cannot see. | #134 | `Grid/ExternalHeroZoomSource.swift:172` +3 | — | **dev tool**: cluster era (#2675): check it still means something |

#### Profile (36)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-open-settings` | Dev convenience: `-open-settings [section]` pushes Settings once this screen is at rest on top, then the named section (a `SettingsSection` raw… | #381, #426 | `Views/ProfileDebugHooks.swift:148` +1 | test, doc | **dev tool** |
| `-post-menu-audit` | Introduced with: A card wears a "..." instead of a follow button, and the text reveal ships everywhere (#125) | #125 | `DebugDashboardTools.swift:324` +1 | doc | **dev tool** |
| `-profile-bar-demo` | (#2475): past the threshold and back, the pages tapped between — the selector's hand-off, filmable. | #2475, #2589 | `Views/ProfileDebugHooks.swift:121` | — | **dev tool** |
| `-profile-bar-probe` | (#2601): with `-profile-scroll 700`, the selector in the bar with nothing after it — its ceiling raised a point at a time until the bar sweeps the… | #2601, #2602 | `Views/ProfileDebugHooks.swift:128` +1 | — | **dev tool** |
| `-profile-bar-tree` | The navigation bar's real subview tree. | #107 | `Views/ProfileDebugHooks+Audits.swift:135` | — | **dev tool** |
| `-profile-block-demo` | Dev convenience: `-profile-block-demo [account]` runs the block command for real (mock `social_graph.v1/Block`, then the confirmation toast and the… | — | `Views/ProfileDebugHooks.swift:405` +1 | doc | **dev tool** |
| `-profile-dock` | Drives the header all the way to DOCKED, and says so. | #107 | `Views/ProfileDebugHooks.swift:306` | — | **dev tool** |
| `-profile-edit-privacy` | Dev convenience: `-profile-follow-tap` fires the nav-bar Follow / Following item through its own primary action ~2s in, and prints the state either… | — | `Views/ProfileDebugHooks.swift:88` | doc | **dev tool** |
| `-profile-first-frame-log` | What the slide's first frame carries — the state a push held for it (charter P12a) should have settled. | #343 | `Views/ProfileViewController.swift:462` +1 | — | **dev tool** |
| `-profile-follow-tap` | Introduced with: Profile: Followers & Following lists (#72) | — | `Views/ProfileDebugHooks.swift:139` | doc | **dev tool** |
| `-profile-history-select` | (#2475): History, past the threshold, in its select mode — the bar's Done and Remove. | #2475, #2589 | `Views/ProfileDebugHooks.swift:136` | — | **dev tool** |
| `-profile-ink-audit` | Dev convenience: `-profile-ink-audit` prints the WCAG contrast of the name and the handle against the pixels actually rendered behind them (see… | #327 | `Views/ProfileDebugHooks+Audits.swift:42` | test | **dev tool** |
| `-profile-layout-audit` | Dev convenience: `-profile-layout-audit` prints the resolved header view tree (frames included) once content has settled — numeric spacing audits… | — | `Views/ProfileDebugHooks+Audits.swift:17` | test | **dev tool** |
| `-profile-map-pin-demo` | Dev convenience: `-profile-relationships [following]` opens the followers / following screen once the profile has loaded — it lives behind a tap on… | #112, #2703 | `Views/ProfileDebugHooks.swift:186` +1 | doc | **dev tool** |
| `-profile-menu-audit` | Dev convenience: `-profile-menu-audit` prints the "..." menu the current state resolves to, and fires the copy action so the toast is… | — | `Views/ProfileDebugHooks+Audits.swift:76` | doc | **dev tool** |
| `-profile-navbar-audit` | Introduced with: Profile: Followers & Following lists (#72) | — | `Views/ProfileNavigationBarComposer.swift:242` +3 | — | **dev tool** |
| `-profile-open-post` | Taps a gallery tile once the gallery has content. | #106 | `Views/ProfileDebugHooks.swift:344` | doc | **dev tool** |
| `-profile-overscroll` | Dev convenience: `-profile-overscroll` parks the scroll view in the pulled-down region (no touch injection in the sim), so the banner's… | — | `Views/ProfileDebugHooks.swift:74` | — | **dev tool** |
| `-profile-probe-item` | Docks and undocks the selector on a timer, ANIMATED, so the hand-over can be recorded. | #107 | `Views/ProfileDebugHooks+Audits.swift:111` | — | **dev tool** |
| `-profile-relationship-delay` | Dev convenience: `-profile-relationship-delay` holds the relationship answer for a few seconds, making the nav-bar skeleton capsule and its… | — | `ViewModels/ProfileViewerRelation.swift:333` | — | **dev tool** |
| `-profile-relationships` | Introduced with: Profile: Followers & Following lists (#72) | — | `Views/ProfileDebugHooks.swift:190` +1 | UI test, doc | **dev tool** |
| `-profile-relationships-action` | Both row hooks keep their 2s beat (the push settles on camera first) and then WAIT FOR THE ROWS: the list is a network read, and under… | — | `Views/ProfileRelationshipsViewController.swift:382` | doc | **dev tool** |
| `-profile-relationships-open-self` | Dev convenience: `-profile-relationships-open-self` taps the viewer's own "(Me)" row — the route that must land on the personal profile directly,… | — | `Views/ProfileRelationshipsViewController.swift:399` | doc | **dev tool** |
| `-profile-relationships-pop` | Dev convenience: `-profile-relationships-pop` pops back to the profile ~2s in. | — | `Views/ProfileRelationshipsViewController.swift:436` | doc | **dev tool** |
| `-profile-relationships-search` | Introduced with: Profile: Followers & Following lists (#72) | — | `Views/ProfileRelationshipsViewController.swift:422` | doc | **dev tool** |
| `-profile-relationships-search-cancel` | Introduced with: Profile: Followers & Following lists (#72) | — | `Views/ProfileRelationshipsViewController.swift:323` | — | **dev tool** |
| `-profile-relationships-search-clear` | Introduced with: Profile: Followers & Following lists (#72) | — | `Views/ProfileRelationshipsViewController.swift:322` | — | **dev tool** |
| `-profile-relationships-search-open` | Dev convenience: `-profile-relationships-search <text>` types into the pinned header's field ~1.5s in, through its own `query` setter so the real… | #107 | `Views/ProfileRelationshipsViewController.swift:417` | doc | **dev tool** |
| `-profile-relationships-tab` | Dev convenience: `-profile-relationships-tab following\|friends` opens on that tab, and `-profile-relationships-action` fires the first row's… | — | `Views/ProfileRelationshipsViewController.swift:370` +1 | doc | **dev tool** |
| `-profile-scroll` | Scrolls the active page before anything else, so a tile can be driven while it is tucked UNDER the header — at rest nothing is, since the content… | #106 | `Views/ProfileDebugHooks.swift:239` | — | **dev tool** |
| `-profile-scroll-sweep` | Scrolls the page from the top to 240pt and back, frame by frame, 3s each way (after 2.5s) — the header's fade and parallax filmed without touch… | #331 | `Views/ProfileDebugHooks.swift:264` | — | **dev tool** |
| `-profile-stretch-sweep` | Once the profile and its picture are in, pulls the page down past its top — the banner stretching — to `HeroStretchSweep.depth`, holds, lets go… | #345, #2235 | `Views/ProfileDebugHooks.swift:276` +1 | doc | **dev tool** |
| `-profile-tab` | Selects a tab on the viewer's own profile, `<posts\|reposts\|tagged>` on someone else's (#696). | #106, #696 | `Views/ProfileDebugHooks.swift:218` | doc | **dev tool** |
| `-profile-verify-reveal` | Introduced with: Tapping an item the chrome is covering brings it into sight first (#106) | #106 | `Views/ProfileViewController+QA.swift:288` | — | **dev tool** |
| `-profile-view-all` | Pushes the media gallery a chunk's "View all" opens (#631), once the posts have had time to land. | #631, #659 | `Views/ProfileDebugHooks.swift:228` +1 | doc | **dev tool** |
| `-relationships-trace-progress` | Dev convenience: `-relationships-trace-progress` prints the fractional page position every frame. | — | `Views/ProfileRelationshipsViewController.swift:194` | — | **dev tool** |

#### Search (15)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-search-fill-completion` | Introduced with: Search rows (#2853) + completions (#2854): a compact density for the resting and typing lists, a ↖ that fills the… | #2853, #2854, #2865 | `Views/SearchRowTrailing.swift:75` | — | **dev tool** |
| `-search-filters-open` | Introduced with: The bar's trailing bubble is a camera, and search moved into the headers (#152) | #152 | `Views/SearchResultsViewController.swift:217` | doc | **dev tool** |
| `-search-gesture-audit` | Introduced with: Every tab selector leaves the navigation bar for the foot of the screen (#154) | #154 | `Views/SearchResultsViewController.swift:643` | — | **dev tool** |
| `-search-layout-audit` | The numbers behind the reservation, since "the field was accounted for" and "the guard bailed out and nothing happened" look identical in a… | — | `Views/SearchViewController.swift:300` +1 | — | **dev tool** |
| `-search-layout-trace` | Introduced with: The selector moves into the leading bar group, and search stops being UIKit's (#107) | #107 | `Views/SearchViewController.swift:143` | — | **dev tool** |
| `-search-nav-trace` | Introduced with: Every tab selector leaves the navigation bar for the foot of the screen (#154) | #154 | `Views/SearchResultsViewController.swift:999` | — | **dev tool** |
| `-search-no-gesture-gate` | Introduced with: Every tab selector leaves the navigation bar for the foot of the screen (#154) | #154 | `Views/SearchResultsViewController.swift:678` | doc | **rejected**: the A/B arm of the shipped gesture gate |
| `-search-query` | Seeds the field on launch, so the typing path is testable without driving the keyboard. | — | `Views/SearchViewController.swift:1112` | UI test, doc | **dev tool** |
| `-search-refine-cycle` | Ask for the refine screen on a timer, so the bar transition in BOTH directions can be filmed. | #154 | `Views/SearchResultsViewController.swift:802` +1 | doc | **dev tool** |
| `-search-results-tab` | Introduced with: The bar's trailing bubble is a camera, and search moved into the headers (#152) | #152 | `Views/SearchResultsViewController.swift:198` | doc | **dev tool** |
| `-search-scope` | Picks the perimeter the sheet would pick. | #152 | `Views/SearchViewController.swift:1140` | doc | **dev tool** |
| `-search-sort` | Picks the order the filter tray would pick. | #152 | `Views/SearchViewController.swift:1118` | doc | **dev tool** |
| `-search-submit` | Also press Search. | — | `Views/SearchViewController.swift:1134` | UI test, doc | **dev tool** |
| `-search-tap-query` | Raises the filter sheet. | #152 | `Views/SearchResultsViewController.swift:212` | doc | **dev tool** |
| `-search-tap-user` | Introduced with: The search grids borrow players, and the Users tab answers a tap (#153) | #153 | `Views/SearchPeoplePage.swift:218` | doc | **dev tool** |

#### Settings (2)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-storage-clear-all` | Clear All, as the confirmed sheet runs it, once the screen has measured (#899). | #899, #1039 | `Views/Settings/StorageSettingsViewController.swift:61` | doc | **dev tool** |
| `-supervision-open` | Introduced with: Family supervision: link a parent and a teen, see the links, end one (part of #417) (#1105) | #417, #1105 | `Views/Settings/FamilyAndTeensViewController.swift:544` | doc | **own issue (teen mode)** |

#### ShareSheet (1)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-profile-share-demo` | Dev convenience: `-profile-share-demo [activity]` opens the QR share sheet once the profile has loaded — the sheet is behind a tap on the header's… | — | `ShareSheetViewController.swift:331` +3 | UI test, doc | **dev tool** |

#### ThreadKit (8)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-composer-draft` | Introduced with: Composer input rests 12pt above the toolbar, author pill drops the post's age, Messages loses the like bubble and… | #344 | `CommentsInputBar.swift:2262` +1 | doc | **dev tool** |
| `-composer-draft-keep` | The draft stays, to be looked at. | #699, #713 | `CommentsInputBar.swift:2284` | — | **dev tool** |
| `-composer-keyboard-qa` | Read once: `applyRise` runs on every layout pass. | #362 | `CommentsInputBar.swift:2304` +1 | test, doc | **dev tool** |
| `-emote-keyboard-qa` | Introduced with: Emotes play on the danmaku and subtitle pill with no touch; the emote panel matches the keyboard's height (#278) | #278 | `CommentsInputBar.swift:2383` | doc | **dev tool** |
| `-gesture-log` | Introduced with: Snap-feed comments: in-cell layout mutation, empty state, tap entry points (#56) | — | `CommentsInputBar.swift:1912` +2 | — | **dev tool** |
| `-quick-composer-demo` | (#2913): the quick composer, once up, wears a one-line draft, a folded long one, or the bubble tapped over it — the states a finger reaches, for… | #2913, #2919 | `QuickComposer+QA.swift:25` | — | **dev tool** |
| `-quick-composer-tint-alpha` | (#2913): the over-media glass tint's strength, for the legibility measure's candidates. | #2913, #2919 | `CommentsInputBar+Glass.swift:35` | — | **dev tool** |
| `-quick-composer-white-frame` | (#2913): a white picture under the dim, #2760's legibility measure. | #2760, #2913, #2919 | `QuickComposer+QA.swift:17` | — | **dev tool** |

#### Transitions (11)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-bar-dump` | ⚠️ THE NAVIGATION BAR'S ITEMS ARE NOT LEFT HALF-FADED (2.16). | — | `ArrivalInvariants.swift:153` | — | **dev tool** |
| `-grab-frames` | Introduced with: Shots grab: -grab-frames logs the held stretch's and the release's frame pacing (#1915) (#1947) | #1915, #1947 | `GrabFramePacing.swift:51` | test | **dev tool** |
| `-grab-geometry` | Same probe as `poseFloating`, on the two legs a grab's RELEASE and the PRESENT both drive. | #147 | `ZoomFlight.swift:51` +2 | script, doc | **dev tool** |
| `-grab-log` | Which animator a pop got, and why. | #127 | `InteractiveSlideDismissal.swift:809` +16 | test | **dev tool** |
| `-hero-reduce-motion` | The same route without toggling the setting. | — | `HeroMotionPolicy.swift:28` | doc | **dev tool** |
| `-text-reveal-log` | Introduced with: A text post opens by growing its row into the page, and closes in the hand (#124) | #124 | `RevealTrajectoryProbe.swift:38` +3 | script, doc | **dev tool** |
| `-zoom-demo-grab-vertical` | Introduced with: A place gallery behind cluster feeds, a forward-only feed, and masked map pins (#114) | #114 | `ZoomTransitionController.swift:222` +2 | — | **dev tool** |
| `-zoom-interrupt` | Introduced with: Rich-media fixtures + For You autoplay + the hero transition (rescued stack tail of #81/#82) (#84) | — | `ZoomFlightInterruptor.swift:415` | script, doc | **dev tool** |
| `-zoom-live-log` | Introduced with: Rich-media fixtures + For You autoplay + the hero transition (rescued stack tail of #81/#82) (#84) | — | `ZoomAnimator.swift:1013` +60 | script, test | **dev tool** |
| `-zoom-probe` | Introduced with: Rich-media fixtures + For You autoplay + the hero transition (rescued stack tail of #81/#82) (#84) | — | `ZoomDismissInteractionController.swift:745` | — | **dev tool** |
| `-zoom-profile` | Introduced with: Comment zone, engagement performance, and the feed's transitions (#99) | — | `ZoomAnimator.swift:1445` +6 | doc | **dev tool** |

#### Upload (17)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-camera-log-frames` | Introduced with: A social camera, and a copy of the post in Photos when asked (#175) | #175 | `Capture/CaptureViewController+Script.swift:27` +1 | — | **dev tool** |
| `-camera-script` | Introduced with: A social camera, and a copy of the post in Photos when asked (#175) | #175 | `Capture/CaptureViewController+Script.swift:28` | doc | **dev tool** |
| `-camera-simulated` | Introduced with: A social camera, and a copy of the post in Photos when asked (#175) | #175 | `Capture/CaptureSource.swift:254` | doc | **dev tool** |
| `-timeline-probe` | ⚠️ **RESOLVED ONCE, NOT SIXTY TIMES A SECOND.** `arguments.contains` walks the launch arguments and compares strings; asking it per frame would put… | #168 | `Views/MediaEditorViewController+BarItems.swift:376` +1 | test, doc | **dev tool** |
| `-upload-access` | Introduced with: The upload flow carries a post from the library to publish, and keeps the draft while you move inside it (#161) | #161 | `Library/DebugMediaLibrary.swift:126` | — | **dev tool** |
| `-upload-bench-drag` | Introduced with: The upload flow carries a post from the library to publish, and keeps the draft while you move inside it (#161) | #161 | `Views/MediaPickerViewController.swift:1051` | — | **dev tool** |
| `-upload-bench-slides` | Introduced with: The upload flow carries a post from the library to publish, and keeps the draft while you move inside it (#161) | #161 | `Views/MediaPickerViewController.swift:1050` | — | **dev tool** |
| `-upload-edit` | Last, so it carries the picks made above with it. | #161 | `Views/MediaPickerViewController.swift:1020` | doc | **dev tool** |
| `-upload-edit-return` | ⚠️ **A ROUND TRIP, NOT A COORDINATE TAP.** The bar-state probe fires on the picker's `viewDidAppear`, so the defect only shows after going to the… | #161 | `Views/MediaPickerViewController.swift:1034` +2 | doc | **dev tool** |
| `-upload-fake-latency` | Introduced with: The picker's library is read off the main actor and its album arrives into a grid of bones, not over a wheel (#192) | #192 | `Library/DebugMediaLibrary.swift:150` | — | **dev tool** |
| `-upload-fake-library` | Introduced with: Upload's first screen is the viewer's own library, in a sheet resting on one row (#160) | #160 | `UploadFeatureBuilder+Send.swift:113` +1 | script, doc | **dev tool** |
| `-upload-log-sheet` | Introduced with: Upload's first screen is the viewer's own library, in a sheet resting on one row (#160) | #160 | `Views/MediaAlbumPageView.swift:395` +6 | — | **dev tool** |
| `-upload-no-reveal` | ⚠️ **THE BASELINE HALF OF THE BENCH.** `-upload-no-reveal` runs the identical album walk — same loading, same layout, same thumbnails — with no… | #161 | `Views/MediaAlbumPageView.swift:149` | — | **dev tool** |
| `-upload-post` | ⚠️ **THE FINALISATION SCREEN HAD NO SCRIPTED WAY IN.** `-upload-edit` stops at this screen and `debugTapNext()` is internal-to-tests, so the… | #161 | `Views/MediaEditorViewController+QA.swift:64` | doc | **dev tool** |
| `-upload-publish` | Introduced with: A social camera, and a copy of the post in Photos when asked (#175) | #175 | `Views/NewPostViewController.swift:469` | doc | **dev tool** |
| `-upload-save-to-photos` | Introduced with: A social camera, and a copy of the post in Photos when asked (#175) | #175 | `Views/NewPostViewController.swift:465` | doc | **dev tool** |
| `-upload-seed-reverse` | Introduced with: Trim, and a timeline you cut, re-order and join with transitions (#168) | #168 | `Views/MediaEditorViewController+QA.swift:111` | — | **dev tool** |

#### VoiceKit (1)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-voice-lab` | Introduced with: Voice messages (A): VoiceKit — record, pause/resume, waveform, one voice player, audio session, mic permission (#2101)… | #2101, #2111 | `App/Shell/DebugDashboardWiring.swift:188` +2 | — | **dev tool** |

#### VoiceKitUI (1)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-voice-catalog` | Introduced with: VoiceKitUI: the voice component, shared, in three sizes — full, compact, mark (#2205) (#2220) | #2205, #2220 | `App/Shell/DebugDashboardWiring.swift:189` +1 | test | **dev tool** |

#### Wallet (8)

| Argument | What it does | Issue | Read by | Named in | Status |
|---|---|---|---|---|---|
| `-open-wallet` | Introduced with: A star wallet in the header, boosts with a cap and an undo, and a claim sheet (#116) | #116 | `WalletBadgeInstaller.swift:208` | UI test, doc | **dev tool** |
| `-wallet-demo-claim` | Fires the Claim once the sheet is up — the real claim path minus the finger. | #116 | `WalletSheetViewController.swift:304` +2 | doc | **dev tool** |
| `-wallet-open-activity` | The Activity door's path. | #1494, #1499 | `WalletSheetViewController.swift:304` +2 | doc | **dev tool** |
| `-wallet-open-shop` | The Shop door's path, once the sheet is up. | #350 | `WalletSheetViewController.swift:304` +2 | doc | **dev tool** |
| `-wallet-open-stake` | Opens the n-th stake row's post (0-based, list order) once its post has loaded — the row's own tap path. | #232 | `WalletSheetViewController.swift:303` +1 | doc | **dev tool** |
| `-wallet-open-stakes` | The Stakes screen (#1477), the heading's and the Settled door's own way. | #1477, #1484 | `WalletSheetViewController.swift:303` +2 | doc | **dev tool** |
| `-wallet-sheet-large` | Opens expanded, for screenshots and tests. | #229 | `WalletSheetViewController.swift:203` | doc | **dev tool** |
| `-wallet-sheet-scroll` | Grows the sheet and scrolls the list, so the rows under the bar can be screenshotted. | #225 | `WalletSheetViewController.swift:303` +2 | doc | **dev tool** |

## 3. Swift code never used

`python3 dev/audits/dead_code_scan.py decls`: 1,599 declarations whose name no other non-test code names. By hand:
- **1,120** are test seams that tests read (`debug…`, `…ForTesting`): kept, they serve the tests of live code.
- **26** are set aside by hand (the *False positives* column): 20 requirements of Apple, Connect and Mapbox protocols, the app delegate and a result builder's two methods; 3 launch-argument declarations, counted in § 2; a guard binding, an enum case read through `CaseIterable` and a case reserved for #2843.
- **93** are referenced nowhere, not even by a test: the **dead candidates**.
- **73** are test seams no test reads any more: dead with their tests gone.
- **287** are read by tests only: 144 read-only seams (`drawn…`, `…Count`, `is…`), and **143** production declarations that only their tests keep alive.

Each candidate was looked at for the false positives the scanner cannot see (a protocol requirement, `@objc`, a selector, a string, Interface Builder). The ones marked *(teen)* belong to the teen mode's pass, not to step 2.

### 3.1 Referenced nowhere

Hand-checked notes on the larger pieces:
- `SearchTabCoordinator` (App): search left the tab bar; nothing builds it.
- `HTTPClient` (CoreNetworking): a protocol nothing conforms to or uses.
- `GlassSegmentRow`, `GlassMenuButton` (PostGrid), `SnapGlassCardView` (Feed), `LikesHeartOverlay`, `BrandNeutrals` (DesignSystem), `PersonBarItems` (PostSurfaces), `TouchFilter` (Feed): types named only in other files' comments, never built.
- `ChaoticSliceEngine.indexOfLargestBlock`, `PostGridPageView.insertPost`, `SnapFeedViewController.refreshVisibleSoundFaces`, `MediaEditorViewController.resetTimeline`, `UploadFeatureBuilder.pendingMessage` and the other `private` members: unused private code the compiler does not warn about.
- `SnapFeedViewController`'s `let previousOrder` is an unused local.
- *(teen)* `SupervisionLimits.dailyMinutesRange`, `MockSupervisionService.linkedAccountIDs`.

| Package | Dead candidates (kind name, where) | Unused test seams | False positives |
|---|---|---|---|
| App | class `SearchTabCoordinator` (App/Shell/SearchTabCoordinator.swift:12) | — | `AppDelegate` (the app delegate, UIKit's entry point) |
| CacheKit | var `areAdmissionsPaused` (CacheKit/MemoryCache.swift:270)<br>var `diskIfOpen` (CacheKit/UIAssetCaches.swift:105) | — | — |
| Chat | let `newChannelTitle` (Chat/Channels/ChannelCopy.swift:61)<br>func `requestsChanged` (Chat/Channels/ChannelInfoViewModel.swift:469) | `debugChipCount`, `debugCanContinue`, `debugSave`, `debugActions`, `debugSectionKinds`, `debugStatusShown`, `debugHoldsTail`, `debugToggleVoice`, `debugVoiceState`, `debugVoiceEnded` | — |
| CoreModels | typealias `AssetID` (CoreModels/TypedID.swift:52) | — | — |
| CoreNavigation | func `installBottomChromeWhenAppearing` (CoreNavigation/TabBarRevealPolicy.swift:418)<br>func `prepareDestination` (Transitions/HeroPushSession.swift:99)<br>func `zoomProfilerNote` (Transitions/ZoomAnimator.swift:1384) | — | `closePanel` (reserved for #2843 step 3) |
| CoreNetworking | protocol `HTTPClient` (CoreNetworking/HTTPClient.swift:6)<br>var `isDeactivated` (CoreNetworkingMocks/MockAccountLifecycle.swift:115)<br>var `lastGuestSessionRequest` (CoreNetworkingMocks/MockAuthService.swift:465)<br>var `submittedReports` (CoreNetworkingMocks/MockModerationService.swift:38)<br>func `cancelOutage` (CoreNetworkingMocks/MockNetworkFaults.swift:72)<br>func `postFollow` (CoreNetworkingMocks/MockNotificationService.swift:123)<br>var `linkedAccountIDs` (CoreNetworkingMocks/MockSupervisionService.swift:484) | — | `handleUnaryRequest` (Connect `Interceptor` requirement) |
| DebugTools | var `hasSelectorOnScreen` (DebugTools/HeaderSelectorAudit.swift:227) | — | — |
| DesignSystem | let `spacingBelow` (DesignSystem/Components/InlineFilterTrayView.swift:97)<br>class `LikesHeartOverlay` (DesignSystem/Components/LikesHeartView.swift:140)<br>var `selectionTint` (DesignSystem/Components/PagedTabBar.swift:810)<br>var `isPulling` (DesignSystem/Components/PagerEndPull.swift:50)<br>func `setCounters` (DesignSystem/Components/PlaceIdentityView.swift:357)<br>func `setCounterInks` (DesignSystem/Components/PlaceIdentityView.swift:377)<br>func `contentWidthDidChange` (DesignSystem/Components/SelectorAccessory.swift:937)<br>let `portalReach` (DesignSystem/Components/SelectorLiquidLens.swift:114)<br>let `aberrationBand` (DesignSystem/Components/SelectorLiquidLens.swift:175)<br>var `needsCoreHaptics` (DesignSystem/Foundation/HapticAudition.swift:28)<br>enum `BrandNeutrals` (DesignSystem/Tokens/BrandTheme.swift:195)<br>let `pageLight` (DesignSystem/Tokens/BrandTheme.swift:198)<br>let `posterStage` (DesignSystem/Tokens/HeroBannerMetrics.swift:15)<br>func `groundDisc` (DesignSystem/Tokens/Surface.swift:137) | `debugDimFrame`, `debugPhase`, `debugProgress`, `debugMove`, `debugTouchCancelled`, `debugGone` | `affectsColorAppearance` (`UITraitDefinition`), `buildBlock` (result builder), `buildArray` (result builder) |
| EmoteKit | func `containsEmotes` (EmoteKit/EmoteText.swift:89) | — | `enableInputClicksWhenVisible` (`UIInputViewAudioFeedback`) |
| Feed | class `TouchFilter` (Feed/PostDetail/CommentStream.swift:2263)<br>func `isCommentLiked` (Feed/PostDetail/PostDetailViewModel.swift:1339)<br>func `setSafeAreaTop` (Feed/Snap/RestingCommentsPlaceholderView.swift:206)<br>let `previousOrder` (Feed/Snap/SnapFeedViewController.swift:1463)<br>func `refreshVisibleSoundFaces` (Feed/Snap/SnapFeedViewController.swift:1770)<br>class `SnapGlassCardView` (Feed/Snap/SnapGlassCardView.swift:43)<br>func `setGlassActive` (Feed/Snap/SnapGlassCardView.swift:69)<br>func `setFixedWidth` (Feed/Snap/SnapMediaAttributionView.swift:180)<br>var `browsablePageCount` (Feed/Snap/SnapMediaPageBarView.swift:1087)<br>var `showsOriginalBadge` (Feed/Snap/Sound/SoundSheetTileCell.swift:395) | `debugReplyName`, `debugScrubGesture`, `debugColumnFrames`, `debugIsWatchedByLifecycle`, `debugHasParkedCommentsWarm`, `drawnPictureRect` | `completerDidUpdateResults` (`MKLocalSearchCompleterDelegate`) |
| HeroPage | func `scrollActivePageToSection` (HeroPage/HeroPagePager.swift:630)<br>func `showToolbar` (HeroPage/HeroPageSelector.swift:219)<br>var `barTitleInk` (HeroPage/HeroPageViewController.swift:609) | `debugRestingTitleInk` | — |
| LocalStore | let `postRevalidation` (LocalStore/LocalStoreTypes.swift:221) | — | — |
| Maps | var `trackedTimestamp` (Maps/Canvas/Mapbox/EdgeZoom/MapEdgeZoomGesture.swift:170)<br>func `cornerInRadii` (Maps/Canvas/Mapbox/Faces/MapFacesHandoff.swift:445)<br>let `flatFromZoom` (Maps/Model/MapGlobeProjection.swift:21)<br>var `satelliteDiameter` (Maps/Model/Placement/PlacementSpread.swift:81, removed by #3037)<br>var `isUserScrolling` (Maps/Views/MapFilterBarView.swift:196)<br>var `heroImage` (Maps/Views/MapMarkerView.swift:68) | `debugSnapTarget` | `renderingWillStart` (Mapbox `CustomLayerHost`), `renderingWillEnd` (Mapbox `CustomLayerHost`), `mapsFollowPlace` (a launch argument, counted in § 2), `mapsLongTitles` (a launch argument, counted in § 2), `mapsPinFavorite` (a launch argument, counted in § 2), `behindWas` (a guard binding read on its own line) |
| MediaCore | func `whenReached` (MediaCore/LaunchTimeline.swift:62)<br>func `observePolicyChanges` (MediaUI/AnimatedIcon/AnimatedIconView.swift:93)<br>var `imageContentMode` (MediaUI/Loading/ImageContentView.swift:61)<br>var `renderedPreview` (MediaUI/Loading/LoadingLadder.swift:413) | `debugStill`, `debugPlayingCount` | `verticalPages` (`CaseIterable` / raw value) |
| MediaPlayback | var `isWatching` (MediaPlayback/FeedSoundSession.swift:170) | — | `enablePostProcessing` (`AVVideoCompositing`), `passthroughTrackID` (`AVVideoCompositing`), `requiredPixelBufferAttributesForRenderContext` (`AVVideoCompositing`), `renderContextChanged` (`AVVideoCompositing`), `cancelAllPendingVideoCompositionRequests` (`AVVideoCompositing`), `startRequest` (`AVVideoCompositing`), `pictureInPictureControllerDidStartPictureInPicture` (PiP delegate), `pictureInPictureControllerDidStopPictureInPicture` (PiP delegate), `pictureInPictureControllerTimeRangeForPlayback` (PiP delegate), `pictureInPictureControllerIsPlaybackPaused` (PiP delegate) |
| Place | var `popularPosts` (Place/PlaceProfileViewController.swift:682) | `debugHasBannerPicture` | — |
| PostGrid | let `metaSpacing` (PostGrid/Cells/PostGridListRowCell+Hero.swift:354)<br>let `glyphForeground` (PostGrid/Cells/PostMetaPillView.swift:99)<br>var `controlAccessibilityHint` (PostGrid/Chrome/DiscoverViewAllFooterView.swift:78)<br>class `GlassSegmentRow` (PostGrid/Chrome/GlassSegmentRow.swift:22)<br>class `GlassMenuButton` (PostGrid/Chrome/GlassSegmentRow.swift:235)<br>func `indexOfLargestBlock` (PostGrid/Layout/ChaoticSliceEngine.swift:593)<br>func `centreImmediately` (PostGrid/Layout/ScrollIntoView.swift:150)<br>var `hasStoredFormat` (PostGrid/Model/GalleryPreferences.swift:48)<br>func `stopAll` (PostGrid/Playback/GridVideoPlaybackCoordinator.swift:1313)<br>func `awaitPendingStarts` (PostGrid/Playback/GridVideoPlaybackCoordinator.swift:1606) | `debugCaptionLines`, `debugCaptionHeight`, `debugCaptionLineHeight`, `debugAuthor`, `debugTitleFrame`, `debugParkedURL` | — |
| PostSurfaces | var `minimizeScrollView` (PostSurfaces/Grid/PostGridPageView.swift:911)<br>func `donateLivePlayback` (PostSurfaces/Grid/PostGridPageView.swift:2139)<br>func `discardPlaybackHandoff` (PostSurfaces/Grid/PostGridPageView.swift:2316)<br>var `bandImagePipeline` (PostSurfaces/Grid/PostGridPageView.swift:2746)<br>func `insertPost` (PostSurfaces/Grid/PostGridPageView.swift:2957)<br>var `titleAccessibilityHint` (PostSurfaces/Grid/Shelf/PostShelf/PostShelfSection.swift:248)<br>enum `PersonBarItems` (PostSurfaces/SnapAuthorIdentityView.swift:551) | `debugTileIsReady`, `debugTapComments`, `debugScrollableHeight`, `debugViewportHeight`, `debugVisibleVideoRanking`, `debugRowIsReady`, `debugTrailingIdentifiers`, `debugCardPlaceName`, `debugCardIsReady`, `debugSecondLineFrame` | — |
| ProfileData | var `restorableUntil` (ProfileData/Data/RecentlyDeleted.swift:21)<br>let `dailyMinutesRange` (ProfileData/Data/SupervisionLimits.swift:39)<br>var `bareSegmentTitles` (ProfileData/ViewModels/ProfileRelationshipsViewModel.swift:267) | — | — |
| Search | var `deleteAccessibilityLabel` (Search/DisplayModels/ExploreDisplayModel.swift:112)<br>var `tabBarChrome` (Search/Views/SearchViewController.swift:318) | `groupsForTesting`, `isPagingForTesting` | — |
| Settings | func `appearanceTitle` (Settings/Views/Settings/AppPreferencesViewController.swift:207) | — | — |
| ShareSheet | — | `debugIsArmed` | `activityViewControllerPlaceholderItem` (`UIActivityItemSource`) |
| StickerKit | let `previewSide` (StickerKit/StickerFrameBaker.swift:34) | — | — |
| ThreadKit | var `ownBubbleAnchor` (ThreadKit/CommentsInputBar+OwnBubbleAnchor.swift:10)<br>func `setRampStrength` (ThreadKit/SnapCommentsPresentation.swift:258) | `debugFieldBounds`, `debugIsKeyboardUp`, `debugTileSheets`, `debugSheetPlays`, `debugShowsDisc`, `debugClearDrafts` | — |
| Upload | var `opensBand` (Upload/Capture/CaptureOptions.swift:183)<br>func `pendingMessage` (Upload/UploadFeatureBuilder.swift:237)<br>var `currentSong` (Upload/Views/Editor/MediaEditorSoundtrackMode.swift:152)<br>func `resetTimeline` (Upload/Views/MediaEditorViewController.swift:413)<br>var `showingMode` (Upload/Views/MediaEditorViewController.swift:694) | `debugTimeText`, `debugPhotoNotice`, `debugChosenRatio`, `debugIsShowingVideo`, `debugVideoGravityIsFit`, `debugRowWindow`, `debugDrawnScale`, `debugTrashIsInUse`, `debugGlyphName`, `debugActivePlayerCount`, `debugCapShadowBlur`, `debugBar`, `debugEdgeZone`, `debugHasBars` | — |
| VoiceKit | var `wordsView` (VoiceKitUI/VoiceView.swift:2245) | `debugSlotContent`, `debugScrubberFrame`, `debugTapSpeed` | — |
| Wallet | let `balanceSize` (Wallet/WalletClaimViews.swift:28)<br>func `shortTitle` (Wallet/WalletClaimer.swift:108)<br>var `isRolling` (Wallet/WalletRollingNumber.swift:83) | `drawnChipGround`, `drawnSettleProgress`, `drawnDays`, `drawnChip` | — |

### 3.2 Read only by tests

Production declarations a test reads and nothing else does. Some are deliberate test doubles living in `Sources` (`InMemorySessionStore`, `ManualCacheClock`, `ManualLoadingClock`, `RepoRoot`, `silentForTests`) or protocol requirements a test calls (`activityViewControllerLinkMetadata`, `viewForZooming`): keep those. The rest is behaviour only a test exercises: remove it with its test, or say why it waits. Notable:
- `MediaOnlyFeedProvider` (Feed), `PendingScreenViewController` (Upload), `StickerLoopView` (StickerKit), `HeroBarTitle` (HeroPage), `ShopGoalItems` (Maps): whole types only tests build.
- `PostGridMosaic`, `arrangedForMotion`, `ChaoticSliceEngine.interiorBoundaries`, `PostListOpening.shelfCard` (PostGrid): the For You grid's leftovers (§ 5).
- `MapPreHalo.edgeDistance`, `MapFreeMode.outlineCount`, the row's friend-dome getters (`showsFriendDome`, `isCutForFriendDome`, `isFadingFriendDome`): the MVP stack (#2922) and #2945 remove their features.
- *(teen)* `SupervisedScreenTime.pendingSeconds`, `MockSupervisionService.viewerMinutesToday`.

| Package | Production declarations read only by tests | Read-only test seams (count) |
|---|---|---|
| Auth | func `loginFailure` | 0 |
| AuthInterface | var `base64URLString` | 0 |
| CacheKit | func `drainJanitor`, class `ManualCacheClock` | 5 |
| Chat | var `countsInBadge`, func `viewForZooming` | 2 |
| CoreNavigation | func `removeChild`, func `nativePopsWait`, func `customPoppers`, var `leasedDelegate`, var `mainScreenOffset`, var `mainScreenIsAccessibilityHidden`, var `drawerIsRevealed`, var `mainScreenBlurStrength`, func `runPendingNow`, var `responseWindow`, func `finishInput`, func `noteResponse`, func `poseInterpolated`, func `setDismissSource` | 2 |
| CoreNetworking | func `forgetRecentProofs`, func `makeRPCClient`, func `backdateDeletion`, var `viewerMinutesToday`, var `lockedCountryCodes` | 8 |
| CoreRealtime | — | 5 |
| CoreStorage | func `relock`, class `InMemorySessionStore` | 3 |
| DesignSystem | var `carriesBarTapShield`, func `tipRounding`, var `endPullEnds`, func `makeTarget`, class `ManualLoadingClock`, func `allowsDismissal`, var `faceRowHeight`, class `PinnedSectionTracker`, func `setStatInks`, func `setCounterValues`, func `setTitleInk`, func `setCountersInk`, func `floodBeyond`, var `overlayTextView`, func `reconcileMinimize`, func `removeOrphan`, let `popOvershoot`, func `resetAnnounced`, var `topFadeClearance`, let `primaryFillPressed`, var `saveGoldOnMedia`, let `brandGradient` | 18 |
| EmoteKit | func `purgeMemory`, var `drawsEllipsis`, var `skeletons`, var `placeSkeletons`, func `displayString`, var `suggestionIDs`, var `suggestionStrip`, func `selectSuggestion`, var `completionTokens`, var `textCompletionStrip`, func `selectCompletion`, func `measuredHeight` | 26 |
| Feed | actor `MediaOnlyFeedProvider`, var `coastStartTime`, var `commentsSheetRestingPictureFrame`, var `foldDistance`, func `cropShare`, var `browseSlotWidth`, var `outlinedPostID`, var `mirrorsCard`, func `mirrorPlayheadMatchesCard`, var `pillBlurStrength`, var `fadingOpacity`, func `didTapComments` | 8 |
| HeroPage | let `trayFill`, func `setSoftTopEdge`, var `hostsStrip`, var `hostsRow`, enum `HeroBarTitle`, func `subtitlePassage` | 2 |
| LocalStore | func `removeList`, var `databasePool`, var `fileBytes` | 0 |
| Maps | enum `MapFacesShaderMath`, func `edgeDistance`, func `panBegan`, enum `ShopGoalItems`, var `stretchesWithContent` | 16 |
| MediaCore | var `diskOpenedOnMainThread`, var `decodedUsage`, func `downloadPriority`, func `prefetchLanded`, class `ImageContentView`, class `RowImageLoads`, func `contentDropped`, func `lendContent`, func `reclaimContent`, var `drawsSingleDisc`, var `drawsRings`, var `drawsAnythingOnTheFace` | 9 |
| MediaPlayback | var `storesOpenedOnMainThread`, var `publicStore`, var `signedStore`, var `soundStore`, var `signedSoundStore`, func `headPreloadLanded`, var `pageOwner`, var `needsBothPictures` | 18 |
| Notifications | var `unseenDotResolvedColor` | 2 |
| Place | — | 1 |
| PostGrid | var `actionControlWidth`, var `authorBandShowsPicture`, var `closingLineControls`, var `mediaFurnitureInset`, func `mediaHasTravel`, var `authorAvatarDiameter`, func `syncVisibilityToContents`, func `sendTap`, func `interiorBoundaries`, enum `PostGridMosaic`, func `arrangedForMotion`, case `shelfCard` | 5 |
| PostSurfaces | var `additionalBottomInset`, let `loaned`, func `makeWindowStandIn`, func `concealedPosts` | 1 |
| Profile | typealias `ProfileQRCode`, var `relationToolbarWideLabel`, typealias `ProfileQRCardView`, typealias `ProfileShareCard` | 1 |
| ProfileData | let `maximumDays` | 1 |
| RepoGuards | enum `RepoRoot` | 0 |
| Search | let `glyphItemPlatterWidth` | 4 |
| ShareSheet | func `activityViewControllerLinkMetadata` | 6 |
| StickerKit | class `StickerLoopView` | 0 |
| ThreadKit | var `headerTextLabel`, var `inputRowView`, func `nudgeOffset`, func `laysOutLike`, let `pillSpacing` | 0 |
| Upload | func `forgetLatest`, func `leadingCapped`, func `forgetEverything`, class `PendingScreenViewController` | 1 |
| VoiceKit | func `silentForTests` | 0 |

## 4. Assets

- **Asset catalogs: nothing orphaned.**
  - `Symbols.xcassets` (DesignSystem): 139 symbol sets, every one named by a string literal in non-test code. None is named only by a test or a debug catalogue.
  - `Flags.xcassets` (Maps): 237 round flags and 237 large ones (`<CODE>-large`), loaded by `FlagPalette` from a country code. They match `countries.json` one for one: no flag without a country, no country without both flags.
  - `App/Resources/Assets.xcassets`: `AccentColor` (the build setting) and `LaunchIcon` (the launch screen).
  - `dev/symbols/play-pause/source/Widened.xcassets` is a design source under `dev/`, not shipped.
- **The SF Symbols the owner's glyphs replaced** are not assets: `OwnedSymbolGuardTests` already bans the system names the family replaced everywhere, and the icon migration (#2954–#2959) is swapping the rest. Not repeated here.
- **Bundled media: nothing orphaned.**
  - The mock clips (`CoreNetworkingMocks/Resources/MockClips`): 230 ids in `clips.json`, 230 posters, 175 videos and 79 sounds, every file an id of the manifest and every id on disk. 79 clips are *retired* (no post draws them, 76 MB): their sounds and posters are lent to photo posts, and 24 keep their video for the animated avatars and the video banners (`--keep-video`, `MockClipCatalog`'s header). Kept on purpose.
  - Mock songs (21), mock voices (8), stickers (12), the two UI sounds: each named by code.
- **Resource files:** 11 under `Resources/` or `Fixtures/`; one no code names: `Tools/IconBaker/Fixtures/spin-pulse.json`, a hand-made input beside `generate.py` for the IconBaker tool. Keep or delete with the tool's owner; it does not ship.

## 5. Leftovers of removed features

### For You (#2453, tag `archive/for-you-2026-11-15`)

Its 43 source files (`Feed/Sources/Feed/ForYou/` at the tag) and their tests (29 `ForYou…Tests` files) are gone. The grid engine they ran on stayed, renamed (`PostGridPageView`, `DiscoverGalleryViewController`, `PushedPostListViewController`), because the place page, the post sets and the galleries use it. What remains of For You itself:
- **Launch arguments still named for it:** `-foryou-backdrop-off` (rejected, § 2.2), `-foryou-segments-log` and `-foryou-visibility-log` (logs of the shared grid engine: keep, rename), `-list-jump-trace`, `-list-jump-unpinned` (rejected), `-scroll-stop-trace` (For You's pushed lists and fling, now the engine's).
- **Code only For You used, kept alive by tests:** `PostGridMosaic` and `arrangedForMotion`, `ChaoticSliceEngine.interiorBoundaries` and the unused `indexOfLargestBlock`, the `PostListOpening.shelfCard` case, `MediaOnlyFeedProvider` (§ 3).
- **Names:** the search bar item's identifier is still the string `"foryou.search"` (`BarItems.search`, DesignSystem); harmless, but a rename is cheap.
- **Comments naming arguments that went with it:** `-foryou-open`, `-foryou-gallery-open`, `-foryou-paired-vertical`, `-foryou-scroll-demo` and others (§ 2.6), in `MockSocialDataset`, `MosaicChunkPlanner`, `PostGridPageView`, `PagedTabBar`, `DiscoverGalleryViewController` and the dev docs.
- **Kept on purpose:** For You's tab glyph (`squarePlay`) stays in `AppSymbol` "for its return" (`TabGlyph.swift`); the timeline's `.forYou` ranking is the discovery feed's request, still sent (`DiscoveryFeedRepository`).

### The MapKit engine and the clusters (#2675, #2676)

`import MapKit` remains only in `ShowcasePlacePickerViewController` (Feed), which uses MapKit's place search, not its map: legitimate. No MapKit map type remains. What the cluster era left:
- **Dead:** `-maps-follow-place` and `-maps-long-titles` (§ 2.1), from the cluster gallery (#121) and the old sub-filter sheet (#61).
- **QA arguments whose comments still speak of clusters:** `-maps-wide-region` ("the mock pins collapse into clusters — for screenshotting/driving cluster UI"), `-maps-tight-region`, `-maps-country-region`, `-maps-set-region`, `-maps-mock-density`, `-maps-mock-pitch` (the mock's spacing, tuned against the removed cluster engine), `-zoom-blend-log` and `-blend-frame-log` (the hierarchy bands, #134). They still frame the map, so they work; their comments are stale. Step 2 rewrites the comments, or removes the ones the faces no longer need.
- **Names:** `ClusterGalleryFollowing` (MapsFeatureBuilder) and comments across Maps still say "cluster" where the faces and the place page are meant.

## 6. Localised strings and mocks

- **`Localizable.strings` (26 keys): none unused.** No Swift code names 24 of them, but every key is a push alert's `loc-key` (`NTF_PUSH_<KIND>`, `_OTHERS`, `_ANON`): the server sends the key and iOS resolves it from the bundle (#651, backend#839). The app's other text is not localised yet, so there is no other table to audit.
- **Mock services:** every `Mock*` type is built by the composition root or by another mock. Members referenced nowhere are listed under CoreNetworking in § 3.1 (`MockAccountLifecycle.isDeactivated`, `MockAuthService.lastGuestSessionRequest`, `MockModerationService.submittedReports`, `MockNetworkFaults.cancelOutage`, `MockNotificationService.postFollow`, …).
- **Mock fixtures:** `clips.json` and the media match one for one (§ 4).

## Step 2: the removal batches

As the issue plans, by area, one commit per finding group, each PR with no behaviour change beyond the removal. The pending flags wait for the owner and get their own small PRs once decided.
1. **Feed and reader:** `-no-text-reveal`, `-tabbar-flag`, `-scrub-tolerance`, `-danmaku-outline-ink`/`-width`, the dead Feed declarations (§ 3.1), `MediaOnlyFeedProvider` and the For You leftovers in Feed.
2. **Core and Kit (DesignSystem, PostGrid, PostSurfaces, HeroPage, MediaCore, MediaPlayback, CacheKit, CoreNavigation, CoreNetworking):** `-still-video-backdrop`, `-top-fade-clearance-off`, `-hero-blur-material`, `-foryou-backdrop-off`, `-list-jump-unpinned`, the `-theme-*` rules, the For You grid's leftovers (`PostGridMosaic`, …), `GlassSegmentRow` and the other dead types, the mock members.
3. **App and the dashboard:** `-idle-calm-off`, `SearchTabCoordinator`, and the dashboard's text for `-text-reveal-plain` if it stays.
4. **Map and place:** `-maps-follow-place`, `-maps-long-titles`, `-no-focus-pull`, the cluster-era comments and QA arguments, the dead Maps declarations. **After #2944 and #2945**, which rewrite the same files.
5. **Profile, Settings, Search, Messages, Upload, Wallet:** `-search-no-gesture-gate`, the dead declarations and unused test seams of those packages.

Before each batch: re-run `dead_code_scan.py` on a fresh `develop`, since a removal can leave new dead code (a piece read only by what was removed), and the counts here are at `7eeb2a489`.

2026-12-28, the hero's dead code (#3016): `GridZoomSource` (production flies `ExternalHeroZoomSource`), the "story face" picture path of `SnapFeedHeroOrigin` and `PostGridFlightCard`, and four protocol hooks no production type answered (`zoomFinalizeLanding`, `zoomLandingAcceptsHero`, `zoomLiveMediaTracksCardBounds`, `applyZoomRestingShadow` with its always-invisible shadow view).
