# Gestures: the inventory

What every screen does today with each swipe, slot by slot: who decides, and the way to do the same thing without the gesture. Then the inconsistencies, a proposed app-wide grammar and the owner's questions.

This is step 1 of the gesture contract epic [#2840](https://github.com/arnaudmaillet/core-platform-ios/issues/2840), issue [#2841](https://github.com/arnaudmaillet/core-platform-ios/issues/2841). Step 2 ([#2842](https://github.com/arnaudmaillet/core-platform-ios/issues/2842)) starts from the grammar the owner fixes at the end of this page.

**How it was made:** the code on `origin/develop` was read on 2026-12-11 (`540bf2f08`). Nothing was run: the simulator does not accept injected touches (see `NativePopPolicy`'s header), and the Mac is shared. A cell the code does not settle is marked **?**, with what was read and why it stays open.

## Slots

Swipes only. Taps, long presses, pinches and double taps belong to their element and are out of scope; they are named only where they change a swipe. The top and bottom edges are the system's. Left-to-right layout throughout. `SwipeStageArbiter` mirrors its directions in right-to-left layouts; the rest of the app was not checked for right-to-left.

| Slot | Meaning |
|---|---|
| **→ L-edge** | Rightward, starting in the leading (left) edge strip |
| **← T-edge** | Leftward, starting in the trailing (right) edge strip |
| **← in** | Leftward, starting in the interior |
| **→ in** | Rightward, starting in the interior |
| **↑ in** | The finger moves up |
| **↓ in** | The finger moves down |

The epic's other two horizontal slots, leftward from the leading edge and rightward from the trailing edge, cannot be drawn: the finger leaves the glass at once, and no recogniser in the app looks at them. They are left out of every table.

**Edge strips have four widths today:** 20 pt (upload, `CarouselBackSwipe.edgeWidth`), 28 pt (pagers and carousels, `PagedScreenDismissalPolicy.edgeZone`, and since #2842 the map's strip too, `MapEdgeZoomStrips.width`; they were 22 pt; its zoom starts only in the 16 pt bezel half, `MapEdgeZoomStrips.startWidth`, #2941), 36 pt (selector strips, `PagedTabBar` / `IconSelectorBar` `edgeZone`), 44 pt (the full-screen post's trailing edge, `PagedScreenDismissalPolicy.trailingEdgeZone`). UIKit's own edge pop is about 20 pt, which is not in our code.

## Legend

**Today:**
- **action**: named (back, close, previous tab, next page, push profile, …).
- **nothing → band**: nothing happens; the content or the screen rubber-bands.
- **nothing → container**: the screen does nothing, and the container's gesture takes it (named).
- **block**: consumed, does nothing, nothing below gets it.

**Decided by:** **N** = native (UIKit's pop, sheet dismissal, scroll view, Mapbox's own gestures), **O** = ours. Path prefixes:

| Prefix | Folder |
|---|---|
| `CN/` | `Packages/Core/CoreNavigation/Sources/CoreNavigation/` |
| `Tr/` | `Packages/Core/CoreNavigation/Sources/Transitions/` |
| `DS/` | `Packages/Core/DesignSystem/Sources/DesignSystem/Components/` |
| `HP/` | `Packages/Core/HeroPage/Sources/HeroPage/` |
| `TK/` | `Packages/Core/ThreadKit/Sources/ThreadKit/` |
| `Snap/` | `Packages/Features/Feed/Sources/Feed/Snap/` |
| `PD/` | `Packages/Features/Feed/Sources/Feed/PostDetail/` |
| `Maps/` | `Packages/Features/Maps/Sources/Maps/` |
| `Chat/` | `Packages/Features/Chat/Sources/Chat/` |
| `Up/` | `Packages/Features/Upload/Sources/Upload/Views/` |
| `Shell/` | `App/Shell/` |

**Equivalent:** the button, menu item or VoiceOver action that does the same, or **none**. "VO" = VoiceOver.

**Flags:** launch flags that change the cell (`DebugFlags`, `Packages/Kit/LaunchArguments/Sources/LaunchArguments/DebugFlags.swift`, or a feature's `LaunchArgument`). QA-only openers and log flags are not listed. `-snap-layout-v2` and `-snap-layout-1` no longer exist: #2651's layout is the default, `-snap-layout-classic` brings the old one back.

## The pieces that decide

Every table below points at one of these.

| Piece | What it owns | Where |
|---|---|---|
| UIKit's edge pop | → L-edge on a pushed screen. Its delegate is taken by `NativePopGestureEnabler`, which asks `NativePopPolicy`: never at a root, never mid-transition, only when `StackScreen.leaving == .nativeBack`, never under a hero destination that owns its dismissal | N + O policy. `Shell/NativePopGestureEnabler.swift`, `CN/NativePopPolicy.swift`, `Packages/Core/DesignSystem/Sources/DesignSystem/Foundation/StackScreen.swift` |
| UIKit's full-surface pop (iOS 26, the app's minimum) | → in on a pushed screen. `ContentPopDelegateProxy` stands in front of UIKit's delegate (it lifts one private veto), adds the same policy, then the screen's `ContentPopGating` | N + O. `CN/ContentPopDelegateProxy.swift` |
| Both pops: on tab stacks only | The enabler is installed on the three tab stacks (`Shell/MainTabCoordinator.swift:298`). Sheet stacks (wallet, new message, sound sheet) keep UIKit's default delegate. The upload stack has its own edge-only gate. The drawer's stack has none | — |
| Custom back poppers | `InteractiveSlideDismissal` (full-surface slide, pulls) and `ZoomDismissInteractionController` (the hero grab). UIKit's pops `require(toFail:)` them (`NativePopSubordination`); `DismissalArbiter.heroCarries` says which of the two closes | O. `Tr/InteractiveSlideDismissal.swift`, `Tr/ZoomDismissInteractionController.swift`, `CN/NativePopSubordination.swift`, `Tr/DismissalArbiter.swift` |
| Tab switch (#2821; the default with no flag since #2943, Debug and Release) | Since #2842 a tab root declares its swipe table (`SwipeDeclaring`; `TabSwitchParticipant` and `tabSwitchExits` are gone) and the shell asks `SwipeResolver`; it finds the neighbour from the bar's order (member: Map · Messages · Profile; guest: Map · Settings, where Settings now takes part from its whole surface). Fed by a pager's end-pull, the map's edge recogniser or Settings' surface recognisers. With no neighbour nothing answers: the content shows its own rubber band (Q4) | O. `CN/TabSwitch.swift`, `CN/TabSwitchTransition.swift`, `CN/TabSwitchEdgeRecognizer.swift`, `DS/PagerEndPull.swift`, `Shell/ShellTabBarController+TabSwitch.swift` |
| Pagers | `HorizontalPagerView` and `HeroPagePager` refuse drags born in the 28 pt leading strip (`reservesLeadingEdge`, true by default; tab roots set false) and feed `endPullTarget` past their ends. `HorizontalDragClaiming` (an ancestor claims) and `HorizontalDragOwning` (a descendant owns) settle them against the screen | O on N scroll. `DS/HorizontalPagerView.swift`, `HP/HeroPagePager.swift` |
| `SwipeStageArbiter` (#1525) | One pan per screen for horizontal stages: a panel, or an interactive push. Used by the full-screen post (side list, author push) and the conversation thread (peer profile push). A push locks the screen it leaves (`LeavingScreenLock`, #3042): its gestures in flight are cancelled, its scrolls stop, a new touch (a second finger) stops on a shield, until the push commits or springs back; a `viewDidAppear` safety net releases any lock left | O. `CN/SwipeStageArbiter.swift`, `CN/LeavingScreenLock.swift` |
| `SnapVerticalDragRouter` (#2056) | Who owns a downward drag on the full-screen post: the pager (previous post) or the close | O. `Snap/SnapVerticalDragRouter.swift` |
| Side drawer | The notifications drawer. `openRegion = .none` since #2821: the bell only. Its `closePan` and dim tap close it | O. `CN/SideDrawerContainerViewController.swift`, `Shell/NotificationsDrawer.swift` |
| Pull to refresh | One rule (`PullRefreshRule`: 160 pt, fires during the drag, from the top only, never a fling): `AppRefreshControl` on lists, `HeroPullToRefreshView` on hero pages | O. `DS/Loader/PullRefreshRule.swift` |
| Mapbox | Its own pan, pinch, rotate and two-finger tap. Changed: no double-tap zoom, no quick zoom (it zoomed in as the finger went down; ours replaces it, #2941), no pitch (`Maps/Canvas/Mapbox/MapboxCanvas+Events.swift`, `configureMapView`) | N (Mapbox 11.36) |

## Inventory

### 1. The shell

The tab bar and the system edges take no part in the slots. A horizontal drag along the iOS 26 tab bar moves its selection lens between tabs; that is UIKit's own, and is not in our code. The tab bar never minimises on scroll (only DebugTools' LensLab arms `tabBarMinimizeBehavior`). The drawer opens from the bell only, on a tab root at rest with nothing presented (`NotificationsDrawer.edgeBelongsToDrawer`); a guest has no bell. While a tab switch, a push or a presentation runs, nothing else may start.

### 2. Map (tab root)

`MapsViewController`, the Mapbox canvas. The answer depends on where the finger lands: **on the map**, or **on the row** (`MapFilterBarView`, a horizontal collection view above the tab bar, a sibling of the map). The map steps between posts (#2803, the map's own since #2944) and has two modes: **snapped** (one finger scrubs and steps between posts, #2931), **free for a moment** (after a pinch, a quick zoom or a long press that is not a face's menu; about 1 s after rest the halo hops to the post nearest the focus spot in the comfort zone, the camera staying put, #2923). A double tap on the ground zooms in one level (#2924); held or slid on its second touch it is the quick zoom (#2941). One edge strip, the right one, 28 pt wide (22 pt before #2842), from the top safe area to the row: the left edge never zooms (#2941).

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | Same as → in. No back (root), no drawer (`openRegion = .none`), no tab exit (exits `[.trailing]`), no edge zoom (#2941): nothing waits, the step follows at once | N Mapbox; O `MapSnappedNavigator` | As → in | — |
| ← T-edge | **Member: switch to Messages**, interactive. The first 8 pt decide (leftward ≥ vertical); the edge zoom fails as soon as the thumb goes sideways past its 20° cone (#2941). **Guest:** Settings takes no part, so no neighbour: the screen rubber-bands alone on black. With something presented over the shell: the shell refuses, same as ← in. **?** Whether the country offer sheet counts as presented for the shell (`presentedViewController == nil`) depends on UIKit's presentation context, which the code does not settle | O `TabSwitchEdgeRecognizer` (`CN/TabSwitchEdgeRecognizer.swift`, `Maps/Canvas/Mapbox/MapboxCanvas+TabExit.swift`) | Tab bar | — |
| ← in | **Snapped:** one finger never drags. **The swipe points the way** (#2982, the owner 2026-12-16): a swipe left steps to the post on the left of the heard one, right to the right, ↑ above, ↓ below (`MapSwipeClassifier.stepDirection`, the one place the finger becomes the step's way). At release (a target aimed: the 120 pt reach, the slide projected 0.2 s with its speed, `MapStepScrub.commits`; none aimed: ≥ 40 pt or ≥ 250 pt/s) the focus steps **to the left**: onto the heard face's satellite that answers that way; with no satellites, onto the first face whose drawn frame a corridor one face wide (24 pt each side of the way, from the focused face's drawn centre) meets, the faces read as they are drawn when the swipe starts, else the nearest face within ±45°; none on the screen, the nearest off it that way, as before. **Satellites** (#2982, the owner 2026-12-16): the heard face's reachable faces — its **8 nearest** laid faces by true distance (centre to centre at their true places, as the pass laid them before the crown's keep-out: a face it dropped to a dot counts), each given one of the 8 crown axes (E, NE, N, NW, W, SW, S, SE), one per axis, by the assignment that gives the most of them an axis, then the least total angle between its true bearing and its axis, **never more than 67.5° off it** (`MapSatellites.maxOffAxis`: Δ99° and Δ68° read as wrong ways); one of the 8 that fits no free axis is no satellite, and an axis none of them takes takes the next nearest face whose bearing fits it within 67.5° (among the 24 nearest), else stays empty; frozen when the face becomes heard (`MapSatellites`), then worked out again **exactly once**, when its faces have stopped arriving: 0.4 s without a pass at rest after its landing, never later than 1.5 s after it (`MapCrownSettle`, logged `MAPFACES satellites heard=… settled`), unless a finger has landed on the map since; then held till the next focus, never while a finger aims (the owner: « un seul recalcul »). A satellite the pass lays no more (hidden in a neighbour's group, gone from the data) gives its axis to the nearest face drawn on the free map, no satellite drawn, whose bearing fits it within 67.5°, else the axis stays empty (`MapSatellites.replacing`); a satellite drawn is never swapped for a better one: a way's reserve the lens drew becomes its satellite (`MapSatellites.holdingDrawn`). They grow round it with its own spring, **all at one crown size** (60 pt at the heard face's scale, `PlacementConfig.satelliteDiameter`, the named tunable `PlacementConfig.crownSize` — 52 to try on device, #2995, each in its own shape: a circle, a media's rounded square; back to its own size out of the crown), in a **crown that is a fixed 3×3 grid** (#2994, the owner 2026-12-17: the same eight places for every heard post, so the viewer knows which gesture reaches which face; `PlacementSatellites.Grid`): the heard face's drawn frame is the middle key (#2995: no pill over it); **N** is centred above the face, **S** centred below it, **E** and **W** centred on its sides, **NE, NW, SE, SW** in the corner cells, each clearing both of the middle key's sides; every cell 6 pt off it and off its neighbours (`PlacementConfig.satelliteCrownGap`, the tunable `crownGap`; #2995, the owner 2026-12-17: the crown hugs the heard face with a very light gap, the halo still visible; 8 before), whatever the heard face's shape (round, media, wide text tile) and the satellite's true distance. **A seat never moves**: one the free map's edge, the chrome or the globe refuses is no satellite and its way takes its next reserve (the next nearest faces that fit it within 67.5°, two at most, `MapSatellites.reserves`), which meets the same refusal, so the way stays empty, a visible gap in the grid; a satellite covers a flower's dot; and a satellite whose path from the heard face's centre another satellite's drawn outline lies on (within the crown's 6 pt gap) loses its target, the nearer one keeping it (the owner: a target is never reachable if another target lies on its path; the grid's gaps keep it from happening; `PlacementSatellites.Outcome`; DEBUG: `MAPFACES satellites heard=… drawn … unseated=m62(SW:edge) blocked=m13(S)<m62`, the overlay's dashed grid cells, an empty one named `□ SW`). Its true point shows past 12 pt as a dot with a discreet tether; every other face is kept out of the grid, pushed 4 pt past its room (the middle key and a cell on each side, `PlacementConfig.crownClearance`, the tunable `crownKeepOut`; 12 before #2995, the owner: the crown pushed the other faces too far) or dropping to a dot. A swipe lands on the satellite seated on the axis that lies nearest its way within ±45° (eight satellites: every way answers; an empty axis: its neighbour within ±45°), else off the screen as before; the top three are no longer a size. **No heard pill** (#2995, the owner 2026-12-17): no author · age · reason capsule over the heard face, at rest, on a swipe's target, at a step or at the opening; a known author's mark stays on the heard face, the reader says the rest; its menu is the face's long press (below). A flick back (against the last step's way, so toward the previous post) retraces the trail (#2924) only when the previous post is that first face, never over another. **Nothing moves while the finger aims** (#2982, the owner 2026-12-16): no placement pass, no push; only the target grows in place on its seat over its neighbours, discreetly — ×1.2, never past its heard size, none under Reduce Motion (`MapStepScrub.aimGrowthCap`) — outward from its seat: a satellite keeps its crown seat's 6 pt from the heard face (×1.2 round its seat's centre would touch it: the target slides out along its way, `aimNudge`), any other target the lens's 6 pt; resting satellites never shift. **The aim's cue** (the owner's design 2026-12-16/17, `MapAimCue`): **the heard face's halo flows out to the target** (`MapHaloBridge`) — **a liquid neck**, in the halo's glow, pulse and turning gradient, between the two outlines' **nearest points** (so it leaves each face square to it, on a diagonal or round a corner), wide at each face (35 % of that face's side across it, at most 24 pt, narrowed where a corner can't hold it), narrowing to a waist nearer the narrower root (60 % of the smaller root, thinner the longer the gap, never under 3 pt), its flanks **concave circular arcs**, flat at the waist and reaching each face at 45° at most, each end's back round (a round shoulder where it overhangs a corner), melted into both outlines (`MapHaloBridge.Neck`, `MapFacesShaders.bridgeNeck`); **it forms on its own as the target locks**, wherever the finger is (the owner 2026-12-17: « ne pas le lier au scroll, juste d'animer/faire le lien au swipe dès la première vibration »): over 0.3 s eased out the heard face's drop reaches out to the target (its round tip touching it at 60 % of the way), then the neck forms — its waist sliding back, its far flank flaring into the target, the waist swelling ×1.35 at the join's middle and settling, a liquid's overshoot (`MapAimCueTuning.formDuration`, `joinAt`, `joinSwell`; or the drop alone reaches an off-screen target's edge thumbnail); another target mid-gesture: it retracts into the heard face in 0.12 s, then forms toward the new one; a cancel: it retracts in 0.15 s; Reduce Motion: it fades in formed (0.12 s), never growing, and fades out on a cancel or a change of target (0.15 s, 0.12 s); a commit: the halo's drop runs along it to the target, the neck keeping only what lies ahead of it and thinning away as it lands. The target wears a quiet pre-halo (its pulse at 0.5), the halo's own pass round its shape, **coming up to full (pulse 1) in 0.12 s exactly when a release now steps** (`MapStepScrub.commits`; back down in 0.12 s if the finger falls short again; `MapPreHalo.armed`, `armRamp`), held at the commit till the travelling halo lands on it (fading in, not rising, under Reduce Motion); the heard face's other satellites dim to 70 % in place and come back at the release (none under Reduce Transparency); a selection tick at each new target (#2931) and a light impact exactly when a release now steps (with the pre-halo's full light), once per crossing, again only after falling under 85 % of it. At the commit the target glides to its post's true point (not its crown seat: steps never drift), the camera following — only when the new heard face's grid (its frame and a cell round it) would not fit in the free map; else the camera stays (the comfort zone, `MapSnappedCamera.crownRoom`) — takes its heard size there, pinned (`PlacementPin`), and its own crown forms round it in the same re-layout, the other faces, the previous heard face among them, re-arranging round it; the target holds while the finger wavers under 18° (`MapAimLatch`); none that way → steps on to the nearest post that way at the zoom it is at, or nudges back with a boundary haptic on an empty map; released short → the target shrinks back onto its seat. On the widest globe (no faces) one finger pans. **Free:** pans. **Row:** the row scrolls, snapping (`MapBarSnap`); the fold's chips rubber-band | N Mapbox; O `MapSnappedNavigator.swipeMoved` (`Maps/Canvas/Mapbox/Snapped/MapSnappedNavigator.swift:188`); N row | Pan: none. Step: VO "Posts" rotor (`Maps/Canvas/Mapbox/MapboxAccessibility.swift:101`) | — |
| → in | Mirror of ← in (snapped: the post on the right) | Same | Same | Same |
| ↑ in | **Map:** after a tap (tap, then the second touch held ~0.2 s or slid ~10 pt) **quick zoom in**, one level per 40 pt, about the tap, the map free, with the edge zoom's ruler (#2941); that second touch never steps or scrubs. **Snapped:** steps to the post above (#2982: the swipe points the way). **From the right bezel** (landing within 16 pt of the edge, the first 12 pt within 20° of vertical): the edge zoom **zooms in**, one level per 40 pt, about the focused post (#2808, #2941); a start a little inside or diagonal steps or scrubs instead. **Row:** nothing (horizontal-only) | O `MapEdgeZoomController` / `MapEdgeZoomRecognizer` / `MapQuickZoomRecognizer`, `MapSnappedNavigator` | Zoom: VO adjustable "Zoom" (`MapEdgeZoomAccessibilityView`, `MapEdgeZoomController.swift`). Pan: none | — |
| ↓ in | Mirror of ↑: after a tap **quick zoom out**; snapped: the post below; right bezel: zoom out | Same | Same | Same |

Two fingers always pan, pinch and rotate through Mapbox, and make a snapped map free. **DEBUG `-map-free-nav`** (the owner 2026-12-17, a comparison; dashboard "Map: free navigation"): one finger is Mapbox's pan too (it waits for the quick zoom to fail), no swipe, scrub or step, no satellites or crown, no ghost thumb; every move frees the map and the halo hops back as above (#2923), the camera staying put (`MapFlags.freeNav`, `MapboxCanvas+FreeNav`). As it grows, the heard face drifts toward the free map's centre, the camera never moving (the owner 2026-12-17: no heard face spilling off an edge or under the chrome): from its true point, half the way to the centre (`PlacementHeardDrift.heardCentrePull`) and at most half its heard size (`heardCentreDrift`), never past the centre, kept 16 pt inside the free map as far as that cap allows; the lens holds it there as a pinned focus, the other faces laid round it; it goes with the heard face's grow spring and springs back to its true point when the halo hops; past 12 pt its true point shows as a dot with the satellites' discreet tether (`PlacementLayout.tethers`). Flag off, nothing drifts (`PlacementConfig.heardDrift` nil). **No face is heard while the free map moves** (the owner 2026-12-17): the moment the camera moves under the viewer (a pan, pinch or rotation, the double tap's, the quick or the edge zoom — never a touch, a tap or a long press that moves nothing), the map is free and the heard face springs back to its true point at its plain size, its halo, tether and sound out (`MapFacesScene.placedTops` lays no top while free). **At once both ways** (the owner's device check 2026-12-17, "the latency is horrible": it shrank ~0.4 s after the map moved and grew ~1.8 s after it visibly stopped): the heard face goes neutral in the very frame the gesture frees the map — from the last pass's resting layout, not a pass later — on quick springs (`MapFreeNav.unhearResponse` 0.15 s for `unhearWindow` 0.25 s, not the faces' 0.4 s), its halo out at once (`MapFacesScene+FreeNav`); and the map is at rest once it **looks** still — the pan let go and its centre slower than `MapFreeNav.stillSpeed` (20 pt/s) on the screen for two camera changes running (`MapFreeNavGlide`), which stops Mapbox's inertia there, or the inertia's own end (Mapbox's velocity under 35 pt/s an axis), whichever comes first; never the tiles or the map's idle. **Heard at the finger's lift** (the owner's device check 2026-12-17: "still a delay between the lift and the face growing", ~0.5–0.95 s on his recording, mostly the glide's tail): when a pan lets go with a glide, the post that will rest nearest the focus spot is heard at once (`MapSnappedNavigator.hopBackAtLift`) and grows and drifts while the map glides on. Where the glide stops is worked out from the release velocity as Mapbox runs it (`MapFreeNavGlide.travel`, from Maps SDK 11.36's `GestureDecelerationCameraAnimator`: each frame of `dt` moves `v·dt`, then the velocity decays to `v·q` with `q = factor^(1000·dt)`, till both axes are under 35 pt/s, so the whole travel is the geometric series `v·dt·(1 − qⁿ)/(1 − q)`); the faces' pass lays the heard face's drift for the free map as it will stand at rest (`faces.freeArea` shifted by what the glide still has to run). The glide itself is shorter than Mapbox's: `panDecelerationFactor` `MapFreeNav.glideDeceleration` (0.996 a millisecond, about half the travel of Mapbox's 0.998, UIKit's normal scroll). At rest, another post takes over only when it stands more than `MapFreeNav.correctionMargin` (12 pt) nearer the focus spot. A pan let go with no glide, and any other move (a pinch, a zoom), is heard `MapFreeNav.restDelay` (0.05 s) after the rest, a zoom or not (`zoomHopsToLargest` false); a move before then cancels it. A finger landing on the glide (a catch) frees the map again, the face neutral; while a finger stays down on a free map at rest nothing is heard, and its lift is the rest. In free navigation **the focus spot is the free map's centre** (the free map between the chrome, `topThreeViewport`, the heard face's drift's centre too; the focus spot's trial, `-map-focus-spot`, does not move it), marked by a **reticle**: a 4 pt dot and a 1.5 pt ring 18 pt across, white over a soft dark shadow, at 0.85, static, drawn in the faces' flowers pass so above the map and under every face (`MapFreeNavReticle`), taken by no tap, unseen by VoiceOver, following the chrome (`refreshCalmChrome`). `MAPFACES freeNav` lines (move, neutral applied, lift projected, still, heard, corrected) time each edge in the console. Flag off, the snapped map keeps its own delay and its edge zoom's lit halo. A pushed map (not its stack's root) has no tab exit; it was not inventoried further.

**Taught by playing (#2940), no new gesture.** Once ever, after 4 s without a touch on the map's screen and only if the viewer has not stepped yet, a ghost thumb lands on the focused face and slides the way a finger would to step onto the nearest face (toward it: the swipe points the way, #2982); the faces scrub under it through the swipe's own path (`MapSnappedNavigator.ghostScrub`), silent, to 12 pt short of the 120 pt reach, then rewind in its 250 ms; it never steps, and any touch on the screen stops it at once (`MapTouchWatchRecognizer`, which takes nothing). Reduce Motion: the glass line "Slide to the next post" for 3 s instead; VoiceOver: nothing (the "Posts" rotor). The edge zoom's glow comes after the viewer's third pinch, not at the first run (`MapEdgeZoomHint.pinched`). `Maps/Canvas/Mapbox/Teach/`.

**Who takes a one-finger touch on the map (#2941), in order:** a double tap's second touch (within 0.35 s and 40 pt of a tap on the ground) is the quick zoom's — the snapped swipe and long press refuse it (`MapSnappedGestureDelegate.gestureRecognizerShouldBegin`) and the edge zoom fails at its touch-down (`MapQuickZoomRecognizer.claims`); lifted at once it is the double tap's one level in. A first touch in the right strip: leftward within 8 pt is the tab exit; landing within 16 pt of the edge and staying within 20° of vertical for 12 pt is the edge zoom; anything else is the step, the scrub or the pan. Mapbox's pan, pinch and rotation wait for the edge zoom to fail; nothing waits for the quick zoom. **A long press** (#2928, #2995): still for 0.5 s on a face, within 8 pt (`MapFaceMenuPress`), it opens that face's menu — Hide this post, Show less like this, Fewer from <author>, Report, Block <author> — the system's menu beside the face, out of a clear strip along its bottom edge, or its top edge when the room is above it, so it never opens over the face (`MapFaceMenuAnchor`); on the heard face as on any other, at once, no step to it first (the step was the heard pill's, #2948, gone with it, as is the map's rise for the pill's menu). The navigator's press-and-move (0.3 s, 12 pt: free, the map panned by hand) waits for it to fail: a press that moves first, or one on the ground, stays the navigator's; a still press while a step's glide carries the faces opens nothing. VoiceOver: the same verbs as the face's custom actions.

### 3. Messages inbox (tab root)

`Chat/Inbox/MessagesInboxViewController.swift`; a `HorizontalPagerView` of Chats · Requests · Suggestions with `reservesLeadingEdge = false` and `endPullTarget = makeTabSwitchPull()` (`:220-221`); exits `[.leading, .trailing]` (`:943`). No row swipe actions (refused on purpose, `ConversationListViewController.swift:23-26`; row actions are the long-press menu). Search mode covers the pager: horizontal drags do nothing there.

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | Same as → in (the pager owns the edge at the root; the pop refuses at a root) | O pager | As → in | — |
| ← T-edge | Same as ← in | O pager | As ← in | — |
| ← in | Chats, Requests: next page. **Suggestions: switch to Profile** | O `HorizontalPagerScrollView`, `PagerEndPullTracker` | Selector segments in the bar (`PagedTabBar`, `:239-260`); Profile tab | — |
| → in | Requests, Suggestions: previous page. **Chats: switch to Map** | O | Segments; Map tab | — |
| ↑ in | The page's list scrolls; the stacked search field folds into the bar | N table view, `hidesSearchBarWhenScrolling` (`:548-556`) | VO scroll (N) | — |
| ↓ in | Scrolls back; at the top, **refresh** that page | N scroll; O `AppRefreshControl` per page | No button; pages refresh when paged to and on return (`:298-306`) | — |

### 4. Profile (tab root, own profile)

`Packages/Features/Profile/Sources/Profile/Views/ProfileViewController.swift` (a `HeroPageViewController`), pager `HP/HeroPagePager.swift`. At the root `applyTabRootEdges()` sets `reservesLeadingEdge = false` and the end-pull (`ProfileViewController+TabSwitch.swift`); exits `[.leading, .trailing]`. Posts alone until the other sources answer: with one page, a horizontal drag only pulls the tab beside. Select mode (History, Saved) turns paging off: both horizontal slots do nothing, the tab switch included (`ProfilePileSelection.swift:160`).

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | Same as → in | O `HeroPagePager.PagerScrollView` (`:872-907`) | As → in | — |
| ← T-edge | Same as ← in | O | As ← in | — |
| ← in | Next tab. **Last tab:** the pager's own band (no tab after Profile, 0018 Q4). A carousel with a photo to its right keeps the drag | O pager + `MediaCarouselTouchRouting`; `TabSwitchTransition` | Selector (`PagedTabBar`, in the header, then the bar) | `-profile-many-tabs`, `-channels` (add tabs) |
| → in | Previous tab. **First tab: switch to Messages**. A carousel with a photo to its left keeps it | O | Selector; Messages tab | Same |
| ↑ in | The page scrolls; the header docks under the bar, the selector moves into it | O `HeroPageViewController.applyHeaderOffsetNow` (`:518-531`) on N scroll | VO scroll (N) | — |
| ↓ in | Scrolls back; at the top the banner stretches, then **refresh** at 160 pt | O `HeroPullToRefreshView` → `heroPageRefresh()` (`ProfileViewController.swift:801`) | **None** (only "Try Again" in the failed state) | — |

### 5. Someone else's profile (pushed), and the person lists

Same controller, pushed. `.nativeBack` (`:1063`) and `ContentPopGating` (`:1048-1059`, `ProfileDismissalPolicy`): the full-surface pop only on the first tab, and not through a carousel with a photo to its left. Exits `[]`, no end-pull. The pager's pan `require(toFail:)` both pops (`:567-578`) and refuses its first 28 pt.

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | **Back**, on every tab. **?** Past the first tab, the pager refuses 0–28 pt and the gate refuses the full-surface pop, so 20–28 pt belongs only to UIKit's edge pop, whose width is not in our code: a dead band may exist there | N edge pop + O enabler | Back chevron | — |
| ← T-edge | Same as ← in | O | Selector | `-profile-many-tabs`, `-channels` |
| ← in | Next tab; last tab → band | O pager | Selector | Same |
| → in | **First tab: back** (full-surface). A carousel with a photo to its left pages instead. **Later tabs:** previous tab | N content pop + O `allowsContentPop` | Chevron; selector | — |
| ↑ in | As the tab root | O | VO scroll | — |
| ↓ in | As the tab root (stretch, refresh) | O | None | — |

**Relationships** (`ProfileRelationshipsViewController`) and **person lists** (`HP/Lists/PersonListsViewController.swift`) follow the same pattern with a `HorizontalPagerView` that keeps its 28 pt edge and has no end-pull: → L-edge back; → in back on the first tab only (Relationships: not while searching), previous tab after; ← last tab band; ↓ at the top `AppRefreshControl`, no button. The same **?** dead band past the first tab applies.

### 6. Settings (member pushed, guest tab root)

`Packages/Features/Settings/Sources/Settings/Views/Settings/SettingsViewController.swift`: a vertical list, `.nativeBack` (`:412`), no `ContentPopGating`; since #2842 it declares an empty swipe table, so a guest's Settings joins the tab swipe. Member: pushed on the Profile stack by the gear (`ProfileViewController.pushSettings`, `:721-724`). Guest: the root of the second tab (`Shell/ProfileTabCoordinator.swift:90-111`).

| Slot | Member (pushed) | Guest (tab root) | Decided by | Equivalent | Flags |
|---|---|---|---|---|---|
| → L-edge | **Back** | Nothing (no recogniser takes it) | N edge pop + O enabler (refuses at a root) | Chevron; guest: tab bar | — |
| ← T-edge | Nothing | Nothing | — | — | — |
| ← in | Nothing | Nothing (**no tab switch**: guest Settings declares no exits) | — | Guest: tab bar | — |
| → in | **Back** (full-surface, ungated) | Nothing | N content pop via O proxy | Chevron | — |
| ↑ in | Scroll; large title folds | Same | N | VO scroll | — |
| ↓ in | Scroll; large title stretches. No refresh | Same | N | — | — |

Sub-screens are ordinary `.nativeBack` pushes. Some lists carry native row swipe actions: trailing Remove, Unmute, Unblock, Unrestrict, Restore, Log Out (Security), Delete (follow requests); **leading Confirm** on `FollowRequestsViewController.swift:53`, a rightward interior swipe on a pushed screen.

### 7. Side drawer (bell) and the notifications list

`CN/SideDrawerContainerViewController.swift`, `Shell/NotificationsDrawer.swift`, list `Packages/Features/Notifications/Sources/Notifications/Views/NotificationsViewController(+Select).swift`. **Closed: no slot opens it** (`edgePan.shouldReceive` is false with `openRegion == .none`, `:728-736`). Open: `closePan` takes any horizontal drag, on the sliver or in the drawer, and every drag recogniser inside the drawer waits for it (`shouldBeRequiredToFailBy`, `:771-797`). Row swipe "Clear" and select mode exist only with the mock backend (`App/Composition/AppContainer+Notifications.swift:38-66`). Nothing is pushed on the drawer's own stack today: routes close the drawer and push on a tab stack.

| Slot | Today (open) | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | **block**: `closePan` takes it, the main screen rubber-bands past open and settles back | O `closePan`, `SideDrawerMotion` | — | — |
| ← T-edge | From the sliver: **close**, following the finger | O `closePan` | Tap the sliver (`dimTap`); VO button "Close notifications"; VO escape (`:829-866`) | — |
| ← in | **Close**. Mock: on a row offering Clear, the row's swipe instead (full swipe clears, with Undo) | O `closePan`, `SideDrawerDragClaiming` (`+Select.swift:226-233`); N row swipe | Close: as above. Clear: Select → Clear (n) / Clear All (mock). **?** whether UIKit exposes the row's swipe actions to VO is UIKit's, not in our code | (mock backend) |
| → in | **block** (rubber-band, as → L-edge) | O | — | — |
| ↑ in | In the drawer: the list scrolls (`closePan` refuses vertical, `:762-767`). On the sliver: **block** (the dim takes every touch) | N / O | VO scroll | — |
| ↓ in | In the drawer: scroll; at the top **refresh** + large title. Sliver: block | N / O `AppRefreshControl` | Each reveal reloads | — |

### 8. Full-screen media post

`Snap/SnapFeedViewController.swift` and friends. `leaving = .ownGesture` (`:2858`), so `NativePopPolicy` refuses UIKit's pops; the edge pop is also disabled outright (`setNativePopSuppressed`, `:232`). The **opening** decides the close:

| Opening | From | Close on →, ↓ (first post), ↑ (last post) |
|---|---|---|
| **H** hero | A media post from a grid, profile, Discover tile (`Snap/SnapFeedAssembly+HeroOpening.swift`); map media face (`Maps/MapsViewController+Canvas.swift`) | Media: `ZoomDismissInteractionController` flies the picture home. Text page reached by paging: the plain push's slide and pull (`armAsCardCloseAlongsideFlight`, #3019) when the feed can page; a feed of one post cannot |
| **P** plain push | Every text post, from every surface (`pushSnapFeed`, `presentSnapFeedHero` for words, the map's text faces, #3019), Reduce Motion | Slide: → scrubs the pop 1:1; ↓/↑ is a **pull** with an indicator, past a threshold (`SnapPagerDrive.pullToClose`) |
| **R** route push | Notification, deep link (`App/RouteResolver.swift:290-325`, `ownsInteractiveDismissal: false`) | → is UIKit's **full-surface pop** gated by `ContentPopGating` (`:2818`). ↓ on the first post and ↑ on the last: **block** (the pager yields, no driver) |

Default layout (`authorOnTop`, #2651), side list closed unless said. While the reaction rail is up (the ♥'s long press, #3077; no stake menu since #3076), no slot below reaches the page: the rail's overlay covers the window and the pager is held; its own ↑ is the pull into the full emote panel and its ↓ the way back to the post (#3078, #3088, §16).

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge (28 pt) | **Close** per opening, even on a carousel with photos to the left (the carousel yields the strip). Side list open: **closes the list**. **?** A caption slide starting inside 28 pt: the screen's pans `require(toFail:)` it and the caption's leading x was not measured | O `SnapZoomDestination.zoomHorizontalDismissalPermitted` (`Snap/SnapZoomDestination.swift:909`); carousel `EdgeYieldingScrollView` (`Packages/Core/PostGrid/Sources/PostGrid/Cells/MediaCarouselView.swift`); R: N content pop; list: `SwipeStageArbiter` `.panel` (`Snap/SnapSideListSession.swift:164`) | Back ‹ (`Snap/SnapNavigationBarComposer.swift`); list: tap the card | — |
| ← T-edge (44 pt, or on the trailing column) | Single picture or clip: **push the author's profile**, following the finger. Carousel: **open the side list** (#1720). List open: push the card's author. **?** On the footer emote strip, the trailing 44 pt meets the arbiter's edge rule before any owner check, and the arbiter recognises simultaneously: both may run | O `SnapSideListSession.swipeStage` (`:112-190`), `InteractivePushDriver`; carousel `yieldsLeftwardDrag` (`MediaCarouselView.swift:268`) | Author: tap the author line (VO button) or the pill (classic). Side list: **none** | `-snap-layout-classic` (the trailing column is the rail) |
| ← in | Carousel with pages to the right: next photo. Otherwise **open the side list**. Emote strip: scrolls. Caption / media strip: scrub or browse. List open: author push from the card. Keyboard up or pager decelerating: block | O arbiter + `MediaCarouselTouchRouting`; `Snap/SnapChromeView.swift:560-610`, `Snap/SnapMediaPageBarView.swift` | Photos: strip segment tap, VO adjustable "Photo n of N". Side list: **none** | Classic: no emote strip; the danmaku ticker scrubs (`Snap/SnapCommentTickerView.swift:1099`) |
| → in | Carousel with photos to the left: previous photo. Otherwise **close** per opening. Emote strip: scrolls / band. List open: closes it. **?** R opening: UIKit's content pop does not wait for the caption slide or the strip scrub, and its gate ignores the carousel; whether it yields to a carousel with travel is UIKit's | O `zoomHorizontalDismissalPermitted` + `yieldsRightwardDrag` (`MediaCarouselView.swift:252`); R: N content pop | Back ‹ | Classic: ticker |
| ↑ in | **Next post** (the pager's own 0.15–0.2 s settle, #3052, `Snap/SnapSharpSettle.swift`; native paging with `-snap-sharp-settle-off`). Last post at rest: **close upward** (H, P; P as a pull). R: **block**. The map's reader for 13–17 (#2926): **rebound** (`FeedViewModel.endRebounds`). List open on the last post: closes the list | N paging gated by O `SnapFeedCollectionView.gestureRecognizerShouldBegin` (`:28-52`), `zoomUpwardDismissalPermitted` (`SnapZoomDestination.swift:833`); `Snap/SnapSideListEdgePull.swift` | Next post: **none** (no custom action, no `accessibilityScroll` in Feed). Close: back ‹ | — |
| ↓ in | Later post: **previous post** (#2056). First post: **close** (H, P; P as a pull); R: **block**. Keyboard up or classic rail: refused | O `SnapVerticalDragRouter.downwardOwner`, asked by the pager and `zoomVerticalDismissalPermitted` (`SnapZoomDestination.swift:772`) | Previous post: **none**. Close: back ‹ | — |

### 9. Text post page

The same feed, on a text post: the pager is off (`isScrollEnabled = false`) and pages move by the drive (`Snap/SnapPagerDrive.swift`); comments are a resting `PD/PostDetailViewController.swift` with Popular · Recent tabs. Openings as in §8. No layout flag: #2704's page is unconditional; `-snap-layout-classic` does not touch text pages. The card's ♥ long press raises the reaction rail (#3077) as on a media page: no slot reaches the page while it is up, and its ↓ pulls the full panel open (#3078, §16).

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | **Close** per opening | O as §8; the tabs pager reserves the strip | Back ‹ | — |
| ← T-edge | **Push the author's profile** (no side list on text), even over a comment (the reply swipe leaves the 28 pt strip, #3043). Not from the composer or with the keyboard up | O `swipeStage` → `authorPushStage` | Author face or name on the card (`Snap/SnapFeedViewController+TextPage.swift`) | — |
| ← in | On a comment that can be answered: **reply** (#3043), ahead of the tabs and the profile. Elsewhere, on Popular: **Recent tab**, and no profile starts (the stage declines while the content can go leftward, #3042). On Recent, or no Popular: **author push**, the page locked behind it | O `HorizontalPagerScrollView` (`yieldsPastEnds`, `PD/PostDetailViewController.swift:58-70`); `SnapSideListSession.swipeStage` asks `SwipeContent.probe` | Sort item in the bar; author on the card | — |
| → in | On Recent with Popular: **Popular tab**. Otherwise **close** per opening. **?** R opening: UIKit's content pop against the tabs pager is not settled in our code | O pager vs `zoomHorizontalDismissalPermitted` | Sort item; back ‹ | — |
| ↑ in | Stream fits: **next post** (drive). Stream scrolls: scrolls; a pull past the bottom arms a pill, then the next post. Band or composer: next post. Last post: **close upward** (H, P). Keyboard up: nothing. **?** R opening, last post: no driver behind the gate; expected no close, not traced end to end | O `PD/CommentStream.swift`, `PD/PostPull.swift`, `PD/PostDetailFeedPaging.swift`, `Snap/SnapCommentsEngagement.swift:270-310`, `TK/CommentsInputBar.swift:1641-1670` | **VO "Next post"** (`PD/PostDetailFeedPaging.swift:75-78`) | — |
| ↓ in | Later post: **previous post** (drive, or a pull past the stream's top). First post: **close** (H, P). First post on the composer: the drive's band only. Mid-stream: scrolls. Keyboard up: interactive keyboard dismiss. **?** R opening, first post: as ↑ | O `SnapVerticalDragRouter`, `SnapZoomDestination.verticalCloseTerritoryPermits`, `SnapPagerDrive.postPullTarget` | **VO "Previous post"**; back ‹ | — |

### 10. Comments sheet (media posts)

A native `.pageSheet` (`Snap/SnapCommentsSheet.swift:178-300`): a collapsed detent sized by the media's shape, an expanded one for tall shapes and long threads (then the only one), grabber, undimmed up to expanded. Closing is refused while the keyboard is up, which goes away instead (`presentationControllerShouldDismiss`, `:1532`). The feed's pager is held and its back button hidden.

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | Nothing (the tabs pager yields the strip; no back in a sheet) | O / N | — | — |
| ← T-edge | Nothing | — | — | — |
| ← in | On a comment that can be answered: **reply** (#3043; the pager yields). Elsewhere Popular → **Recent**; past the end nothing | O `CommentRowView+ReplySwipe`; `HorizontalPagerScrollView` (`yieldsPastEnds`) | Reply: comment menu, VO "Reply". Tabs: selector | — |
| → in | Recent → **Popular**; past the end nothing | O | Tabs selector | — |
| ↑ in | On the bar, grabber or a stream at its top: **expand** when offered, else band; a long stream scrolls | N detents (`prefersScrollingExpandsWhenScrolledToEdge`) | Focusing the field expands | `-comments-sheet-shapes` |
| ↓ in | **Close** (from expanded, straight to closed); a long stream scrolls first. Keyboard up: refused, keyboard goes | N sheet + O delegate; `PD/PostDetailSheetEdges.swift:43` | ✕ "Close comments"; tap the media above | `-comments-sheet-shapes` |

Also: the empty field's voice hold (← cancels, ↑ locks; VO "Record voice message" records locked, `TK/CommentsInputBar.swift:2764`); the floating preview's drag to a corner or stash (`SnapCommentsPreview`, `:905`; tap un-stashes). **?** Swipes on the media above the undimmed sheet: no code vetoes them (the catcher has a tap only, the feed's pans never check for a presented sheet); whether UIKit delivers those touches to the presenter decides whether a close or the side list can start.

### 11. Conversation thread

`Chat/Thread/ConversationThreadViewController.swift`, pushed on a tab stack, `.nativeBack` (`:2499`), no `ContentPopGating`, system Back button. `SwipeStageArbiter` only in `.full` mode (`:413`), with one stage: `.push(peer profile)` leftward (`:2472`). **Swipe to reply** (#3043): a leftward swipe on a message (`CommentRowView+ReplySwipe`, claimed through `SwipeContentClaiming`, ahead of the stage); a tap on the body no longer replies. Equivalents: Reply in the message menu, VoiceOver "Reply".

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | **Back**. On a voice bubble the bubble's holds must fail first (`Packages/Core/VoiceKit/Sources/VoiceKitUI/VoiceView.swift:1513-1557`) | N edge pop + O enabler | Back button | — |
| ← T-edge | Same as ← in (the arbiter knows no edge) | O | As ← in | As ← in |
| ← in | On a message that can be answered: **reply** (#3043; not on one on its way or failed, nor in a peek or a channel's reader). Elsewhere, 1:1 with the peer known: **push the peer's profile**, following the finger; the messages behind do not scroll, even on a diagonal drag, and a second finger does nothing (#3042). Declined (nothing, no band) on the composer, a text view, a voice panel, a sideways scroller (`ownsHorizontalDrag`, `:2486`), in a group or channel, peer loading, preview. Voice waveform: seeks; rest of the panel: **block** | O `SwipeStageArbiter` + `InteractivePushDriver` | Tap the peer pill (`didTapIdentity`, `:936`); group: pill → group info. Seek: VO adjustable ±5 s | `-group-chats`, `-channels` (no push stage) |
| → in | **Back** (full-surface). Voice bubble: seek / block. **?** On the composer: no code keeps the content pop off the field's text selection | N content pop via O proxy | Back button | — |
| ↑ in | Scrolls to newer; band at the bottom. **Composer bar: block** (`CommentsInputBar.swipeRecognizer` begins on a vertical drag and does nothing: `onPageSwipe` is nil here, `TK/CommentsInputBar.swift:1641, 1945`). **?** That pan against a multi-line field's own scroll: no simultaneity rule. Holding the empty field: slide up **locks** the recording | N scroll; O bar pan; O `TK/VoiceComposer.swift`, `TK/VoiceHoldGesture.swift` | Lock: VO "Record voice message" | — |
| ↓ in | Scrolls to older; near the top **loads older** (`:2296`); no pull to refresh (removed, `:568`). Keyboard up: interactive dismiss (`:559`). Composer bar: block | N scroll + keyboard; O loader | Keyboard: tap the stream | — |

Holding the field and sliding ← cancels the recording (100 pt, or released past 55 %); once locked, the strip's buttons and the bin. **Group info** (`-group-chats`, `ConversationInfoPageViewController`, a one-tab hero page): → L-edge and → in back, ← nothing, ↑ scrolls, ↓ at the top fires `heroPageRefresh()`. **?** Nothing in Chat ends that refresh (`pullIndicator.endRefreshing()` is never called): the spinner may never stop; not run.

### 12. Place page

`Packages/Features/Place/Sources/Place/PlaceProfileViewController.swift`: a hero page with one tab, pushed by `App/RouteResolver.swift:276-283` (from the map: the row's menu, the fold's "Open place"). `.nativeBack` (`:1856`), no `ContentPopGating`. Left by the native back only: the downward landing on a place page went with the clusters (#2689, `Maps/MapsViewController+Canvas.swift:521`).

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | **Back** to the map (the pager refuses the strip, `HP/HeroPagePager.swift:882`) | N edge pop + O enabler | Back button | — |
| ← T-edge | Same as ← in | — | — | — |
| ← in | On a shelf row: scrolls. On a Recent card's carousel: next photo. Elsewhere nothing (one page, no end-pull, no bounce) | N scroll views; `MediaCarouselView` | Rows: VO scroll | — |
| → in | **Back** (full-surface). **?** On a shelf or carousel with room to the right, UIKit's arbitration decides; no code of ours does | N content pop via O proxy | Back button | — |
| ↑ in | Scrolls; the header climbs; loads more near the end | N | VO scroll | — |
| ↓ in | Scrolls back; at the top the banner stretches, then **refresh** | O `HeroPullToRefreshView` (`:1031`) | **None** ("Try Again" when failed) | — |

### 13. Shop

`Packages/Features/Maps/Sources/Maps/Countries/ShopStorefrontViewController.swift`, list `CountryShopViewController.swift`. Always a push (`StakeShop.push`, `DS/StakeShopOpening.swift:56-71`) on the topmost full-screen stack; the wallet sheet comes down first. `.nativeBack` (`:1564`), no `ContentPopGating`. Pushed on a stack other than a tab stack (over a full-screen presentation), it gets UIKit's default back rules, not the enabler.

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | **Back** (shelf rows give up the first 28 pt) | N edge pop + O `ShopShelfRowScrollView.keepsDrag` (`:1451-1478`) | Chevron | — |
| ← T-edge | Same as ← in | — | — | — |
| ← in | On a shelf with room: scrolls. **?** At the shelf's end or off a shelf, no recogniser of ours takes it; whether the outer vertical scroll view takes a horizontal pan is UIKit's | O row / ? | Countries: "See all"; other shelves: none | — |
| → in | Shelf scrolled: scrolls back. At its start or off a shelf: **back** | O row + N content pop | Chevron | — |
| ↑ / ↓ in | Scroll, no refresh; the country list's search dismisses the keyboard on drag | N | — | — |

### 14. Wallet sheet

`Packages/Features/Wallet/Sources/Wallet/WalletSheetViewController.swift` (`wrappedInSheet`, `:171-216`): `.pageSheet` in a plain navigation controller, small and large detents, starts small, grabber, scrolling expands. No `isModalInPresentation`. Pushes inside (Stakes, Activity, How it works) use UIKit's own back; Stakes and Activity switch by a segmented control, taps only.

| Slot | Today (sheet root) | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge, ← T-edge, ← in | Nothing | — | — | — |
| → in | Nothing; on a pushed screen inside: back | N | Chevron | — |
| ↑ in | Small: **grows to large**; large: scrolls | N sheet | **?** No button in our code; whether VO can operate the grabber is UIKit's | `-wallet-sheet-large` (large only) |
| ↓ in | Large at top: to small. Small at top: **close**. Scrolled: scrolls | N sheet | ✕ (`:540-545`) | `-wallet-sheet-large` (a drag closes outright) |

### 15. Upload flow

"Upload Media" and the camera are `UploadNavigationController`s presented `.fullScreen` (`Packages/Features/Upload/Sources/Upload/UploadFeatureBuilder.swift:90-97, 173-178`): **no swipe-down**. Attaching media in a thread opens the same picker as a `.pageSheet` with `[.large]` (`UploadFeatureBuilder+Send.swift:63-75`). Back is **ours**: `Up/UploadNavigationController.swift` takes UIKit's full-width pan and lets it begin only within 20 pt of the edge, never inside `MediaEditorBandView` (`:150-243`); it does not read `leaving` or `NativePopPolicy`.

**Picker** (stack root, `Up/MediaPickerViewController.swift`): albums are pages of a `HorizontalPagerView`, album strip `PagedTabBar`.

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | **Nothing, even on album 2 and later**: the stack gate refuses at depth 1 (`:161`) and the pager yields its 28 pt edge (`reservesLeadingEdge` default) | O both | Strip tap | — |
| ← T-edge | Same as ← in | O | — | — |
| ← in | Next album; last → band. Selection tray: long press then drag reorders (`SelectedMediaTrayView.swift:150`) | N paging in O pager; O tray | Album: strip tap or pill drag. Reorder: **none** | — |
| → in | Previous album; first → band | Same | Strip tap | — |
| ↑ in | Grid scrolls | N | VO scroll | — |
| ↓ in | Grid scrolls; at the top: band when full screen; **close** in the thread sheet, without the "Discard N items?" that Cancel asks | N | Cancel (asks first; VO escape = Cancel, `:367`) | — |

**Editor** (pushed, `Up/MediaEditorViewController.swift`; canvas `Up/CarouselCollectionView.swift`, horizontal paging).

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge (20 pt) | First item: **back** to the picker (`CarouselBackSwipe.yields`, `:54-89`). Later item: previous item. In the band: the band's control. Crop or overlay lock, or a touch on the strip: stack pans off (`:1903-1985`) | O gate on N pan | Back chevron (`:1301`) | — |
| ← T-edge, ← in | Next item; last → band | N paging | **None** found (page dots not interactive) | — |
| → in | Previous item; first → band. **Never back** (the gate is edge-only) | N paging | Back chevron | — |
| ↑ / ↓ in | Nothing (horizontal-only canvas) | — | — | — |

Content that **blocks** every slot it covers: crop surface (`Up/MediaCropSurfaceView.swift:121`), overlay item (`Up/MediaOverlayItemView.swift:63`, VO Move/Bigger/Rotate), timeline track (`Up/MediaTimelineTrackView.swift:453-496`, adjustable), value ruler (`Up/MediaValueRulerView.swift:121`, adjustable), straighten dial (`Up/StraightenDialView.swift:172`, adjustable), `IconSelectorBar`, `MediaEditorBandView`. **Post finalisation** (`Up/NewPostViewController.swift`): → L-edge back; ←/→ in: the media strip scrolls, nothing elsewhere (never back); ↓ interactive keyboard dismissal.

### 16. Presented sheets and overlays with their own drag

| Sheet | File | Presentation | ↓ closes? | Close control |
|---|---|---|---|---|
| Country offer | `Maps/Countries/CountryUnlockSheetViewController.swift:84-98` | pageSheet, one detent, map undimmed | N. **?** ↑ on a one-detent sheet is UIKit's. A Mapbox gesture behind closes it (no fly-back); a one-finger **snapped step does not** (it skips `onMapGesture`) | ✕ |
| Comments | §10 | pageSheet, custom detents | N; refused with the keyboard up | ✕ |
| Wallet | §14 | pageSheet, small + large | N | ✕ |
| Sound sheet | `Snap/Sound/SoundSheetViewController.swift:440-480` | pageSheet in a nav controller; pushes get UIKit's own back | N; the header's scrub makes ancestor pans wait (`Snap/PlayheadBar.swift:233-245`) | Close |
| Share sheet (and the QR card) | `Packages/Core/ShareSheet/Sources/ShareSheet/ShareSheetViewController.swift:204-243` | pageSheet, content detent | N; **blocked while searching** (`isModalInPresentation`, `:758`) | Close |
| Text-post composer | `Packages/Features/Feed/Sources/Feed/TextPost/TextPostAssembly.swift:146` | pageSheet [resting, large] | Guarded: asks when unsaved or publishing (`TextPostComposerViewController.swift:468, 951`) | Cancel |
| New message | `Chat/ChatFeatureBuilder+NewMessage.swift:20-24` | pageSheet [.large], plain nav controller; pushes get UIKit's own back | N, unguarded | ✕ |
| Thread media picker | §15 | pageSheet [.large] | N, **unguarded** (drops a selection) | Cancel (asks) |
| Search filters | `Packages/Features/Search/Sources/Search/Views/SearchFilterSheetViewController.swift:102-118` | pageSheet, content detent | N; **off while a segment is touched** (`setSheetDragEnabled`, `:276`) | Cancel / Done |
| Full toast message | `DS/ToastMessageSheet.swift:77` | pageSheet | N | Close |
| Sticker picker | `Up/Editor/MediaEditorOverlayMode.swift:254` | sheet [.medium, .large] | N | ? not found |
| Appeal | Settings `DecisionDetailViewController.swift:405` | `isModalInPresentation = true` | **block** | Cancel |
| Upload, camera, thread photo viewer | `UploadFeatureBuilder.swift`, `Chat/Thread/ThreadMediaViewer.swift:34` | fullScreen | No | Cancel / ✕ / tap |
| Thread video | `ThreadMediaViewer.swift:27` | `AVPlayerViewController` | ? AVKit's own | AVKit's |
| Profile switcher | `Packages/Features/Profile/Sources/Profile/Views/ProfileSwitcherMenuView.swift:68` | overFullScreen | ? not settled | VO escape (`:217`) |
| Quick composer | `TK/QuickComposer.swift:146` | overlay, not a sheet | O `UISwipeGestureRecognizer(.down)` on the bar; a touch outside | **None**; no VO escape found |
| Reaction rail (#3077, the ♥'s long press on a media or text page) | `Packages/Core/EmoteKit/Sources/EmoteKit/Reactions/ReactionRailOverlay.swift` (`+Preview`, `+Pull`, `+Back`, `+Panel`), `Snap/SnapReactionRail.swift`, `Snap/SnapReactionPreview.swift` | overlay in the window, the page blurred and dimmed under it, the post lifted into a preview over the rail (#3086); the pager held (`SnapPagerScrollLock`, `.reactionRail`) | **↑ opens the panel** (#3078, turned up by #3088): the hold's own finger carrying on up, or a new upward touch on the dimmed page or on the rail (O the overlay's pan, `ReactionRailOverlayView.gestureRecognizerShouldBegin`: more vertical than sideways; the rail's row never takes a vertical drag, `ReactionRailRow`), stretches the rail up from its bottom with a scroll view's resistance, 1:1 both ways, the chevron (⌃) a pill, the preview rising with it; past 30 pt of stretch (`ReactionPanelPull.threshold`, ~56 pt of finger) or a quick flick the rail grows into the emote keyboard's panel, the preview making room, lifted short it springs back. **↓ goes back to the post** (#3088, `ReactionBackSwipe`): in step with the finger — the copy home, the rail away, the page's interface back — finished past halfway (a quarter of the screen's height) or on a flick, sprung back otherwise; it catches the opening, a spring back or a way home another swipe let go. With the panel up, ↓ — outside it, or on it from its grid's top (`ReactionRailOverlayView.cardPan`) — first closes the panel in step, then goes home. **← → on the rail scroll its row** (N, `ReactionRailRow`: one row of every counted emote, #3086, passing behind the chevron's Liquid Glass button, #3088; a drag that starts on an emote scrolls, its tap cancelled). **The panel**: its grid scrolls (N), its first row — the rail's — sideways (N, an orthogonal section); pulled down past its top in a scroll that began lower, it closes back into the rail (`EmotePickerView.onPullDownAtTop`); its section bar taps. A tap outside the rail or the panel closes, as a reaction does — and as a tap on ❤️, the page's like (the ♥'s own tap). One per viewer (#3084, the default since #3095; with `-economy`, only under `-reaction-toggle`): a tap on the viewer's own emote, or on ❤️ when they like the post, takes it back, and closes the same way | A tap outside; the chevron (VO "All emotes") opens the panel; VO escape (the overlay is modal) |
| Toast | `DS/ToastView.swift:1319, 1728` | overlay at the top | O pan: **↑ dismisses**, other directions band | VO "Dismiss" + escape only |

Search results (pushed, Posts/Users pager): a finger on the selector suspends page and stack pans (`SearchResultsViewController.swift:664-761`) unless `-search-no-gesture-gate`; the same probe is in `HeroPageViewController.swift:723-748`. Search entry (`SearchViewController`) is `.nativeBack` since #3092: → L-edge and → in are UIKit's back, ‹ the same without the gesture; a swipe let go keeps the query and the keyboard.

## Inconsistencies

**Same slot, different meaning on comparable screens**

1. **→ in on a pushed screen** is back on the thread, Settings, the Shop, the place page, group info and a pushed profile's first tab; the previous tab on a pushed profile's later tabs; the previous item or nothing in the upload editor and finalisation, where back is edge-only (`UploadNavigationController` gate); a custom close on the full-screen post.
2. **← T-edge** means nothing of its own everywhere except two screens, which disagree: on the map it switches tab; on the full-screen post it pushes the author on a single media but opens the side list on a carousel.
3. **← in on a content screen** opens the side list on a media post, pushes the author on a text page (after the Recent tab), pushes the peer in a 1:1 thread and does nothing in a group thread. "Open the author" is a ← in on two screens and an edge-only swipe on the third.
4. **↓ on what is presented**: native sheets close; the full-screen post closes on its first post when opened by a hero or a plain push, but **blocks** when opened by a route (notification, deep link), ↑ on the last post likewise; the full-screen upload picker has no swipe-down at all, while the same picker as a sheet closes on a swipe and skips Cancel's discard question; the quick composer closes by our own swipe recogniser; a toast closes ↑ (it sits at the top).
5. **A hero-opened text page with no landing** has no drag close on any axis: back ‹ only.
6. **Composer bar ↕**: pages the feed on the full-screen post (`onPageSwipe`), is consumed doing nothing in the thread and the comments sheet, closes the quick composer.
7. **↓ at the top**: refresh on Messages, Profile, the place page, notifications and the person lists; none on Settings, the Shop, the wallet; older history in the thread; a refresh that may never end in group info (**?** above).
8. **No neighbour**: past Profile's last tab and on a guest's map right edge, the tab switch rubber-bands the screen alone on black; everywhere else past an end it is the content's own rubber band.

**An edge that does nothing where the interior acts (the owner's case)**

9. **Upload picker, → L-edge**: nothing at any album, while → in pages back. The pager yields its strip to a back swipe the root does not have.
10. **Map, ← in vs ← T-edge**: the interior pans or steps, and only a 22 pt strip reaches Messages; Messages' leading end reaches the map from anywhere on its first page. The reverse case of the owner's rule: the interior is the content's, so the edge carries the screen's action.
11. **Pushed profile and person lists past the first tab** (**?**): the pager refuses 0–28 pt and the gate refuses the full-surface pop, so only UIKit's ~20 pt edge pop is left; 20–28 pt may do nothing.
12. **Five edge widths** (20, 22, 28, 36, 44 pt), and the emote strip starts taking touches at 24 pt (`backSwipeEdge`) inside the 28 pt close strip.

**Two recognisers for one slot**

13. Full-screen post: the emote strip's trailing 44 pt against the arbiter's edge rule (both may run); the emote strip's 24–28 pt band against the close; the caption slide against the leading edge; the feed's pans under the open comments sheet; R opening's content pop against the carousel, caption, strip and the text page's tabs pager. All **?** above.
14. Thread: ~~the arbiter recognises simultaneously with the stream's scroll, so a diagonal leftward drag can scroll and push at once~~ (fixed by #3042: the push locks the screen it leaves, so the stream's scroll is cancelled where it stands and a second finger does nothing); the composer bar's pan against the field's scroll (**?**); nothing suspends the back swipes during a voice hold (**?**).
15. Quick composer: its swipe-down and the bar's own vertical pan, both on the bar, no delegate (**?**).
16. Map with the country offer open: a Mapbox gesture closes the offer, a one-finger snapped step (same slot, flag on) does not.
17. Settings → follow requests: the leading row swipe (Confirm) against the full-surface back swipe; no code of ours settles it.
18. Back is decided in four ways: the enabler on tab stacks; the upload stack's own edge gate; UIKit's default on sheet stacks (wallet, new message, sound sheet) and on a Shop pushed over a full-screen presentation; none on the drawer's stack. The full-screen post also disables UIKit's edge pop outright and closes with its own gesture.

**Gesture-only actions**

19. Media post: next and previous post (the text page has VO "Next post" / "Previous post"); opening the side list.
20. Map: pan, rotate; the snapped step for sighted users (VO has the "Posts" rotor; the zoom has VO "Zoom").
21. Pull to refresh on Profile, the place page and the person lists (no button; Messages and notifications at least refresh on their own).
22. Upload: tray reorder, the editor's paging between items; timeline piece reorder (**?**, only seam actions found).
23. Toast dismissal without VO; the quick composer has no VO escape.
24. Shop shelves other than Countries (no "See all").

Stale doc comments met on the way, for whoever touches them: `ConversationListViewController.swift:19-24` (multi-selection editing that does not exist), `PostHistoryRowCell.swift:31` (a trailing swipe with no provider), `NotificationsDrawer.swift:47` (a screen pushed in the drawer).

## Proposed grammar

One meaning per slot, app-wide, in the epic's resolution order (system → content under the finger → edge slot → interior slot → container → rubber band). "Changes" names the screens that would move.

| Slot | Meaning | Changes |
|---|---|---|
| **→ L-edge** | Pushed screen: **back**, always, on every stack, UIKit's pop (a screen that closes with its own gesture, the hero or the slide, gives the edge the same meaning). Tab root: **pass through** to → in. Presented root: pass through | Upload stack, sheet stacks and the drawer's stack join the one back policy; the picker's pager stops reserving its edge at the root (→ L-edge = previous album); pushed profile and person lists: no dead band |
| **← T-edge** | **Pass through** to ← in. The one declared exception: a screen whose interior is content that blocks (the map) puts its tab exit on this edge | Full-screen post: one meaning from the edge and the interior |
| **← in** | Content first. Then the screen's forward action: tab root → next page, then **next tab**; a post or a 1:1 thread → **open the author** (push); otherwise pass through → band | Full-screen post (side list moves to a button, see Q2); group thread unchanged (nothing) |
| **→ in** | Content first. Then: tab root → previous page, then **previous tab**; pushed screen → previous page, then **back**; full-screen post → **close** | Upload editor and finalisation (back at the first item); text page and comments keep their tabs first |
| **↑ in** | Content first (scroll, next post). At the end of a full-screen feed: **close**. Otherwise band | Route-opened post (closes instead of blocking) |
| **↓ in** | Content first (scroll, previous post). At the top: **refresh** where the screen refreshes; on anything presented or full screen: **close**, unless the screen blocks for a stated reason or asks first because work would be lost | Route-opened post; full-screen upload picker (↓ closes, asking first as Cancel does); thread media picker (asks first) |

Fixed with it: every declared action has its equivalent (§ Inconsistencies 19–24 get one, or are declared content); one edge width (28 pt) for every strip of ours.

## Questions for the owner

1. **The map's tab exit.** The interior is the map's (pan, steps), so the tab switch stands on a 22 pt right edge only. *Recommend:* keep it on the edge, declared as the map's edge slot, at the app's one width (28 pt). *Alternatives:* (a) no swipe out of the map, tab bar only; (b) a two-finger horizontal swipe.
2. **The full-screen post's leftward swipe.** Today: side list from the interior; author push from the edge on a single media, side list from the edge on a carousel. *Recommend:* ← (edge and interior alike) opens the side list on every media post, which gets a button as its equivalent; the author stays a tap. *Alternatives:* (a) ← pushes the author everywhere, as on the text page and the thread, the side list by its button only; (b) keep today's split.
3. **One back gesture rule for every stack.** The upload stack (edge only), the sheet stacks (UIKit's default) and the drawer's stack (none) each go their own way. *Recommend:* one policy on every navigation stack, the enabler's: edge and full-surface, gated by the screen's content. *Alternatives:* (a) keep the upload stack edge-only, as the editor's canvas is all content; (b) change nothing.
4. **Back from the interior in the upload editor and finalisation.** *Recommend:* → in at the first item goes back, as on every pushed screen. *Alternative:* keep back on the edge only (the canvas is mostly content).
5. **A post opened from a notification or a link (R).** ↓ on the first post and ↑ on the last are dead. *Recommend:* they close, as from every other door. *Alternative:* keep them blocked and state why.
6. **Swipe-down on a full-screen or sheet picker holding a selection.** *Recommend:* ↓ closes the full-screen picker too, and both ask "Discard N items?" first, as Cancel does. *Alternatives:* (a) the full-screen picker keeps no swipe-down (declared block); (b) the sheet keeps closing without asking.
7. **Are content gestures held to the equivalent rule?** Map pan and rotate, carousels, scrubs, shelf scrolls. *Recommend:* no: content declares `block` or scrolls natively, and VO's own scrolling stands for it; screen actions do need an equivalent (next/previous post on the media page, the side list, refresh, the map's zoom without its flag). *Alternative:* every gesture, content included, gets an action.
8. **Pull to refresh with no button.** *Recommend:* a VO custom action "Refresh" on refreshable screens, no visible button. *Alternatives:* (a) a visible button; (b) refresh on appear, as Messages does, and leave the pull gesture-only.
9. **A hero-opened text page with no landing.** *Recommend:* fall back to the plain slide close, so every opening closes by a swipe. *Alternative:* keep back ‹ only.
10. **The composer bar's vertical swipe.** *Recommend:* where it has nothing to page (thread, comments sheet), it passes through instead of being consumed. *Alternative:* keep it consumed (no accidental scroll from the bar).
11. **The drawer.** Opened by the bell only since 2026-12-10. *Recommend:* keep it, and record it as the grammar's rule (no swipe opens a panel that a tab swipe could own). *Alternative:* → L-edge on the map, the one root whose leading edge has nothing to do.

## Owner's decisions (2026-12-11)

The owner, in the working session, on 2026-12-11: "fais tes recommendations pour tous les points". Every question takes its recommendation, so the proposed grammar above stands as written.

1. **The map's tab exit** stays on the map's trailing edge, declared as the map's edge slot, at the app's one width (28 pt).
2. **The full-screen post's ←**, from the edge and the interior alike, opens the side list on every media post. The side list gets a button as its equivalent. The author stays a tap.
3. **One back policy for every navigation stack**, the enabler's: edge and full surface, gated by the screen's content. The upload stack, the sheet stacks and the drawer's stack join it.
4. **The upload editor and finalisation**: → in at the first item goes back, as on every pushed screen.
5. **A post opened from a notification or a link**: ↓ on the first post and ↑ on the last close it, as from every other door.
6. **Swipe-down on a picker holding a selection**: ↓ closes the full-screen picker too, and both the full-screen picker and the sheet ask "Discard N items?" first, as Cancel does.
7. **The equivalent rule** binds screen actions, not content. Content declares `block` or scrolls natively, and VoiceOver's own scrolling stands for it. Screen actions get an equivalent: next and previous post on the media page, the side list, refresh, and the map's zoom without its flag.
8. **Pull to refresh**: a VoiceOver custom action "Refresh" on refreshable screens, no visible button.
9. **A hero-opened text page with no landing** falls back to the plain slide close, so every opening closes by a swipe.
10. **The composer bar's vertical swipe** passes through where it has nothing to page (the thread, the comments sheet).
11. **The drawer** opens by the bell only. Recorded as a rule of the grammar: no swipe opens a panel that a tab swipe could own.
