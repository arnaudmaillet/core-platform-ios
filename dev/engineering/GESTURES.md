# Gestures: the inventory

What every screen does today with each swipe, slot by slot: who decides, and the way to do the same thing without the gesture. Then the inconsistencies, a proposed app-wide grammar and the owner's questions.

This is step 1 of the gesture contract epic [#2840](https://github.com/arnaudmaillet/core-platform-ios/issues/2840), issue [#2841](https://github.com/arnaudmaillet/core-platform-ios/issues/2841). Step 2 ([#2842](https://github.com/arnaudmaillet/core-platform-ios/issues/2842)) starts from the grammar the owner fixes at the end of this page.

**How it was made:** the code on `origin/develop` was read on 2026-12-11 (`540bf2f08`). Nothing was run: the simulator does not accept injected touches (see `NativePopPolicy`'s header), and the Mac is shared. A cell the code does not settle is marked **?**, with what was read and why it stays open.

## Who declares its table

Checked against the code on 2026-12-27 (`79f5fe519`, then the first batch of [#2843](https://github.com/arnaudmaillet/core-platform-ios/issues/2843)). "Own arbitration" is what still decides a slot outside the resolver. In a DEBUG build the overlay shows the same on the screen in hand: debug dashboard › Interface › Swipe table, or `-swipe-overlay`. `ScreenPanGuardTests` keeps a new pan out of the screens: its two lists are the pans that stay, each with its reason, and the ones a screen of the last rows still owes. The first batch's screens were driven with real drags in the simulator that day.

| Screen | Table | Own arbitration left |
|---|---|---|
| 2 Map | Since #2842 | None. The canvas's own (edge zoom, quick zoom) is content |
| 3 Messages inbox | Since #2842 | None |
| 4 Profile, tab root | Since #2842 | None |
| 5 Someone else's profile, relationships, person lists | #2843, first batch | None. The pager still refuses its first 28 pt itself (inconsistency 11) |
| 6 Settings | Since #2842 | None. Its sub-screens declare nothing: the stack's back answers |
| 7 Drawer, notifications list | Since #2842 | None |
| 8 Full-screen media post | **No** | `SwipeStageArbiter` asked without a table, `ContentPopGating`, `SnapVerticalDragRouter`, `InteractiveSlideDismissal`, the hero grab, `SnapSideListEdgePull`, the foot's slide (`SnapFootSlide`) |
| 9 Text post page | **No** | As 8, and the page's drive (`CommentsInputBar`'s page swipe, `PostPull`) |
| 10 Comments sheet | **No** | The sheet's own detents, the composer bar's pan |
| 11 Conversation thread | #2843, first batch | The composer bar's pan, consumed for nothing here (decision 10, with the comments sheet: one bar) |
| 11 Group and channel info | #2843, first batch | None |
| 12 Place page | #2843, first batch | None |
| 13 Shop, country list | #2843, first batch | None. Pushed over a full-screen presentation, UIKit's own back rules (decision 3) |
| 14 Wallet sheet | #2843, first batch: root, Stakes, Activity, How it works | None |
| 15 Upload flow | **No** | `UploadNavigationController`'s edge-only gate, the pickers' pagers, the editor's surfaces |
| 16 Presented sheets and overlays | **No** | The new message and sound sheets' stacks on UIKit's own back rules (decision 3); the quick composer's swipe down |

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

**Flags:** launch flags that change the cell (`DebugFlags`, `Packages/Kit/LaunchArguments/Sources/LaunchArguments/DebugFlags.swift`, or a feature's `LaunchArgument`). QA-only openers and log flags are not listed. No flag changes the full-screen post's layout: it has one (#2651, #2946).

## The pieces that decide

Every table below points at one of these.

| Piece | What it owns | Where |
|---|---|---|
| UIKit's edge pop | → L-edge on a pushed screen. Its delegate is taken by `NativePopGestureEnabler`, which asks `NativePopPolicy`: never at a root, never mid-transition, only when `StackScreen.leaving == .nativeBack`, never under a hero destination that owns its dismissal | N + O policy. `Tr/NativePopGestureEnabler.swift`, `CN/NativePopGate.swift`, `CN/NativePopPolicy.swift`, `Packages/Core/DesignSystem/Sources/DesignSystem/Foundation/StackScreen.swift` |
| UIKit's full-surface pop (iOS 26, the app's minimum) | → in on a pushed screen. `ContentPopDelegateProxy` stands in front of UIKit's delegate (it lifts one private veto), adds the same policy, then the screen's claims and its table (`NativePopGate.contentPopBegins(on:)`). The full-screen post alone still answers through `ContentPopGating` | N + O. `CN/ContentPopDelegateProxy.swift`, `CN/NativePopGate.swift` |
| Both pops: on which stacks | The enabler is installed on the three tab stacks (`Shell/MainTabCoordinator.swift`), on the drawer's (#2842) and on the wallet sheet's (`UINavigationController.adoptBackPolicy(rootPlace:)`, #2843). The new message and sound sheets' stacks keep UIKit's default delegate. The upload stack has its own edge-only gate | — |
| Custom back poppers | `InteractiveSlideDismissal` (full-surface slide, pulls) and `ZoomDismissInteractionController` (the hero grab). UIKit's pops `require(toFail:)` them (`NativePopSubordination`); `DismissalArbiter.heroCarries` says which of the two closes | O. `Tr/InteractiveSlideDismissal.swift`, `Tr/ZoomDismissInteractionController.swift`, `CN/NativePopSubordination.swift`, `Tr/DismissalArbiter.swift` |
| Tab switch (#2821; the default with no flag since #2943, Debug and Release) | Since #2842 a tab root declares its swipe table (`SwipeDeclaring`; `TabSwitchParticipant` and `tabSwitchExits` are gone) and the shell asks `SwipeResolver`; it finds the neighbour from the bar's order (member: Map · Messages · Profile; guest: Map · Settings, where Settings now takes part from its whole surface). Fed by a pager's end-pull, the map's edge recogniser or Settings' surface recognisers. With no neighbour nothing answers: the content shows its own rubber band (Q4) | O. `CN/TabSwitch.swift`, `CN/TabSwitchTransition.swift`, `CN/TabSwitchEdgeRecognizer.swift`, `DS/PagerEndPull.swift`, `Shell/ShellTabBarController+TabSwitch.swift` |
| Pagers | `HorizontalPagerView` and `HeroPagePager` refuse drags born in the 28 pt leading strip (`reservesLeadingEdge`, true by default; tab roots set false) and feed `endPullTarget` past their ends. `HorizontalDragClaiming` (an ancestor claims) and `HorizontalDragOwning` (a descendant owns) settle them against the screen | O on N scroll. `DS/HorizontalPagerView.swift`, `HP/HeroPagePager.swift` |
| `SwipeStageArbiter` (#1525) | One pan per screen for horizontal stages: a panel, or an interactive push. Used by the full-screen post (side list, author push) and the conversation thread (peer profile push), whose table it asks first (#2843). A push locks the screen it leaves (`LeavingScreenLock`, #3042): its gestures in flight are cancelled, its scrolls stop, a new touch (a second finger) stops on a shield, until the push commits or springs back; a `viewDidAppear` safety net releases any lock left | O. `CN/SwipeStageArbiter.swift`, `CN/LeavingScreenLock.swift` |
| `SnapVerticalDragRouter` (#2056) | Who owns a downward drag on the full-screen post: the pager (previous post) or the close | O. `Snap/SnapVerticalDragRouter.swift` |
| Side drawer | The notifications drawer. `openRegion = .none` since #2821: the bell only. Its `closePan` and dim tap close it | O. `CN/SideDrawerContainerViewController.swift`, `Shell/NotificationsDrawer.swift` |
| Pull to refresh | One rule (`PullRefreshRule`: 160 pt, fires during the drag, from the top only, never a fling): `AppRefreshControl` on lists, `HeroPullToRefreshView` on hero pages | O. `DS/Loader/PullRefreshRule.swift` |
| Mapbox | Its own pan, pinch, rotate and two-finger tap. Changed: no double-tap zoom, no quick zoom (it zoomed in as the finger went down; ours replaces it, #2941), no pitch (`Maps/Canvas/Mapbox/MapboxCanvas+Events.swift`, `configureMapView`) | N (Mapbox 11.36) |

## Inventory

### 1. The shell

The tab bar and the system edges take no part in the slots. A horizontal drag along the iOS 26 tab bar moves its selection lens between tabs; that is UIKit's own, and is not in our code. The tab bar never minimises on scroll (only DebugTools' LensLab arms `tabBarMinimizeBehavior`). The drawer opens from the bell only, on a tab root at rest with nothing presented (`NotificationsDrawer.edgeBelongsToDrawer`); a guest has no bell. While a tab switch, a push or a presentation runs, nothing else may start.

### 2. Map (tab root)

`MapsViewController`, the Mapbox canvas. The answer depends on where the finger lands: **on the map**, or **on the row** (`MapFilterBarView`, a horizontal collection view above the tab bar, a sibling of the map). **Free navigation** (#2996, the owner 2026-12-17; the map's only navigation since #3037, Debug and Release, no flag): one finger pans the map freely, and the post in the viewfinder — its face on the reticle at the free map's centre, the focus spot (#3067) — is the one heard; none there, none heard. Snapped navigation (#2803, #2924, #2931, #2982, #2994) and its steps, satellites, aim, reach, scrub and ghost thumb are gone. A double tap on the ground zooms in one level (#2924); held or slid on its second touch it is the quick zoom (#2941). One edge strip, the right one, 28 pt wide (22 pt before #2842), from the top safe area to the row: the left edge never zooms (#2941).

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | Same as → in. No back (root), no drawer (`openRegion = .none`), no tab exit (exits `[.trailing]`), no edge zoom (#2941): nothing waits, the pan follows at once | N Mapbox | As → in | — |
| ← T-edge | **Member: switch to Messages**, interactive. The first 8 pt decide (leftward ≥ vertical); the edge zoom fails as soon as the thumb goes sideways past its 20° cone (#2941). **Guest:** switch to Settings. With something presented over the shell: the shell refuses, same as ← in. **?** Whether the country offer sheet counts as presented for the shell (`presentedViewController == nil`) depends on UIKit's presentation context, which the code does not settle | O `TabSwitchEdgeRecognizer` (`CN/TabSwitchEdgeRecognizer.swift`, `Maps/Canvas/Mapbox/MapboxCanvas+TabExit.swift`) | Tab bar | — |
| ← in | **Map:** one finger pans freely — Mapbox's own pan, its glide a little shorter (`MapFreeNav.glideDeceleration`, 0.996 a millisecond against Mapbox's 0.998) — and frees the map: no face is heard while it moves. At the lift, the post the glide will stop on, in the viewfinder, is heard at once and grows while the map glides (below). **Row:** the row scrolls, snapping (`MapBarSnap`); the fold's chips rubber-band | N Mapbox, O `MapboxCanvas+FreeNav`, `MapFocusNavigator` (`Maps/Canvas/Mapbox/Navigation/`); N row | Pan: none. VoiceOver: every visible face is an element, activating one opens it, and VoiceOver's own swipe moves through them (`MapboxAccessibility`) | — |
| → in | Mirror of ← in | Same | Same | Same |
| ↑ in | **Map:** after a tap (tap, then the second touch held ~0.2 s or slid ~10 pt) **quick zoom in**, one level per 40 pt, about the tap, the map free, with the edge zoom's ruler (#2941). Otherwise one finger pans. **From the right bezel** (landing within 16 pt of the edge, the first 12 pt within 20° of vertical): the edge zoom **zooms in**, one level per 40 pt, about the heard face's true point — read once at the grab, as a coordinate, so the face stays put on the screen and stays heard, its halo, tether and sound going on through the zoom and after it (#3066, the owner's device check 2026-12-21: « s'il y a une annotation regardée, zoomer sur sa zone »; `MapEdgeZoomAnchor.heard`) — or, with no face heard, about the centre of the free map, the map free (#2941); a start a little inside or diagonal pans instead. **Row:** nothing (horizontal-only) | O `MapEdgeZoomController` / `MapEdgeZoomRecognizer` / `MapQuickZoomRecognizer`; N Mapbox | Zoom: VO adjustable "Zoom" (`MapEdgeZoomAccessibilityView`, `MapEdgeZoomController.swift`). Pan: none | — |
| ↓ in | Mirror of ↑: after a tap **quick zoom out**; otherwise a pan; right bezel: zoom out | Same | Same | Same |

Two fingers pan, pinch and rotate through Mapbox. **Every move of the viewer's frees the map** (`MapFocusNavigator.viewerMoved`): a pan, pinch or rotation, the double tap's zoom, the quick or the edge zoom (but not the edge zoom about the heard face, #3066) — never a touch, a tap or a long press that moves nothing. **No face is heard while the map moves** (the owner 2026-12-17): the heard face springs back to its true point at its plain size, its halo, tether and sound out (`MapFacesScene.placedTops` lays no top while free). **At once both ways** (the owner's device check 2026-12-17, "the latency is horrible": it shrank ~0.4 s after the map moved and grew ~1.8 s after it visibly stopped): the heard face goes neutral in the very frame the gesture frees the map — from the last pass's resting layout, not a pass later — on quick springs (`MapFreeNav.unhearResponse` 0.15 s for `unhearWindow` 0.25 s, not the faces' 0.4 s), its halo out at once (`MapFacesScene+FreeNav`); and the map is at rest once it **looks** still — the pan let go and its centre slower than `MapFreeNav.stillSpeed` (20 pt/s) on the screen for two camera changes running (`MapFreeNavGlide`), which stops Mapbox's inertia there, or the inertia's own end (Mapbox's velocity under 35 pt/s an axis), whichever comes first; never the tiles or the map's idle. **Heard at the finger's lift** (the owner's device check 2026-12-17: "still a delay between the lift and the face growing", ~0.5–0.95 s on his recording, mostly the glide's tail): when a pan lets go with a glide, the post that will rest in the viewfinder is heard at once (`MapFocusNavigator.hopBackAtLift`) and grows and drifts while the map glides on. Where the glide stops is worked out from the release velocity as Mapbox runs it (`MapFreeNavGlide.travel`, from Maps SDK 11.36's `GestureDecelerationCameraAnimator`: each frame of `dt` moves `v·dt`, then the velocity decays to `v·q` with `q = factor^(1000·dt)`, till both axes are under 35 pt/s, so the whole travel is the geometric series `v·dt·(1 − qⁿ)/(1 − q)`); the faces' pass lays the heard face's drift for the free map as it will stand at rest (`faces.freeArea` shifted by what the glide still has to run). **A fling hears nothing at its lift** (#3065, the owner's device check 2026-12-21: after a very fast swipe the heard face "runs all over the screen"): a pan let go faster than `MapFreeNav.flingSpeed` (1,500 pt/s, a glide of ~370 pt) leaves every face at its plain size, no halo, tether or sound; once the map's own speed on the screen falls under `MapFreeNav.flingRehearSpeed` (500 pt/s, ~125 pt still to run), the post in the viewfinder where the glide will stop is heard from the remaining travel (`MapFreeNavGlide.slowedForHearing`) and grows the short rest of the way. The two speeds differ, so the state cannot flicker; a gentler release is heard at the lift as before. In DEBUG, `-map-fling-speed` and `-map-fling-rehear-speed` tune them. At rest the viewfinder is looked at again (`MapFocusNavigator.checkAtRest`): another post takes over only when it stands more than `MapFreeNav.correctionMargin` (12 pt) nearer the focus spot, and a pick the glide left off the reticle is heard no more. A pan let go with no glide, and any other move (a pinch, a zoom), is heard `MapFreeNav.restDelay` (0.05 s) after the rest, on the post in the viewfinder, a zoom or not, the camera staying put (#2923); a move before then cancels it. **Heard only in the viewfinder** (#3067, the owner's device check 2026-12-21: « l'annotation regardée doit se déclencher que si elle est dans le viseur »): a post is heard only when its face, at its plain size (the size it has when not heard — never the heard 88 pt, nor a text post's tile), overlaps the reticle's 18 pt ring (`MapFocusViewfinder.ring`, `MapFocusPick.inViewfinder`); among those, the nearest to the focus spot. None there: nothing is heard — no halo, no tether, no sound, the map stays free — until a rest finds a face on the reticle. The same rule at rest, at the lift on the predicted stop, after a zoom and at the opening (`pickAtRest`: never the largest face off the reticle; a face whose picture arrives on the reticle at rest is heard then). At rest the heard face keeps its place until its outline leaves the ring by `keepMargin` (6 pt): no flicker at the ring's edge. In DEBUG, `-map-heard-viewfinder ring|dot|<pt>` and `-map-heard-viewfinder-margin <pt>` tune the rule. A finger landing on the glide (a catch) frees the map again, the face neutral; while a finger stays down on a free map at rest nothing is heard, and its lift is the rest. The heard sound waits a 0.25 s dwell (`MapFocusTuning.dwell`): a run of quick changes plays only the last. **The focus spot is the free map's centre** (the free map between the chrome, `topThreeViewport`), marked by a **reticle**: a 4 pt dot and a 1.5 pt ring 18 pt across, white over a soft dark shadow, at 0.85, static, drawn in the faces' flowers pass so above the map and under every face (`MapFreeNavReticle`), taken by no tap, unseen by VoiceOver, following the chrome (`refreshCalmChrome`). **The heard face drifts toward it as it grows**, the camera never moving (the owner 2026-12-17: no heard face spilling off an edge or under the chrome): from its true point, half the way to the centre (`PlacementHeardDrift.heardCentrePull`) and at most half its heard size (`heardCentreDrift`), never past the centre, kept 16 pt inside the free map as far as that cap allows; the lens holds it there, the other faces laid round it (`PlacementLens`); it goes with the heard face's grow spring and springs back to its true point when the map is freed; past 12 pt its true point shows as a dot with a discreet tether (`PlacementConfig.tetherShift`, `PlacementLayout.tethers`). `MAPFACES freeNav` lines (move, neutral applied, lift projected, fling, slowed, still, heard, corrected) time each edge in the console (DEBUG). A pushed map (not its stack's root) has no tab exit; it was not inventoried further.

**A glide may curve onto a post (#3213).** One navigation, no mode, nothing before the lift: when a pan lets go with a glide, a post near its predicted stop takes the glide's end, and with none there the glide is Mapbox's own, unchanged. The rule (`MapGlideSnap`): a circle round the predicted stop, 50 pt on a brief swipe, 70 pt once the glide reaches 200 pt, fading out for an aiming finger (whole from 41 pt of glide, gone at 16); a post counts once its plain-size face's edge touches it, a face hiding a group as one; the nearest centre wins; never a turn sharper than 40° (brief) to 25° (long) off the swipe, never behind. The motion is one arc (`MapGlideArc`), not an offset added to the glide: it leaves at the finger's speed and direction, brakes harder or softer, never goes back, and ends with the post's true point on the focus spot, so its face rests under the reticle with no tether and no second look. It runs on the ground (`MapGlideGround`), so a tilted map lands as exactly. `MapGlideSteering` decides, once a glide: at the lift, or, with no post there but the stop past what is known, as soon as the faces round it are, at the latest while 41 pt are left to run (the least from which the circle is whole), nothing heard till then; not known by then, the glide stays free. Once it is decided, Mapbox's inertia is cancelled and the arc runs from the same frame. For the stop to be known, the map asks for more than the screen (`MapAheadPosts`): half a screen more each way once at rest, and the stop's own screen as the finger lifts, unless the first holds it. Those posts stand beside the map's own answer, never in it, and only where the faces are not grouped by place. The post it takes is the one heard: at a gentle lift, or once a fling slows. It keeps its face until then, though a neighbour on the same spot turns out to have more likes (`MapGlideSteering.chosen`). A finger landing on it stops the map at once; any other move of the map's takes over. Never steered: the globe, a gesture two fingers took part in, a pinch, a rotation, a zoom, a pan let go with no glide. No haptic of its own. In DEBUG, the debug overlay's "Last glide" layer draws the circle, the free stop and the steered one.

**A short, brisk swipe goes to the first post in its direction (#3235, the owner 2026-12-31).** Decided at the same lift, by the same `MapGlideSteering`, from one number: where the free glide would stop. Under 40 pt (a finger that held the map and let go still) or over 180 pt (a big swipe), the rule above, unchanged; between the two (`MapGlideRing`), the first post on the screen within 35° of the swipe, whatever the distance: the nearest ahead, a point aside counting for one and a half, never the one already within 28 pt of the reticle, so a second swipe goes on to the next. No post that way: the rule above. It is measured from the lift, not from where the finger started, and only at the lift: a late decision never looks at the ring. Its arc is the brisk one (`MapGlideArc(brisk:)`): from the finger's speed, 0.36 to 0.52 s, less for a faster finger, never back; it may gain speed. No step, no mode.

**The reticle leaves for the way to a post (#3235).** On a curved glide, a short swipe's or the long press's (`bringOntoReticle`), it fades out in 0.12 s (`MapReticleFade`), and is back under the post once its face has settled there (0.4 s after the rest), or at once if a finger lands. Meanwhile its ring is handed to nothing (#3073): the post's halo fades in as elsewhere. It stays while the viewer aims and on a free glide. Another move of the app's own during the way (Home flying to the viewer, a selection) keeps it away until that move rests (`MapboxCanvas.freeNavRested`).

**The preview under the finger (#3249, behind `-map-live-preview`, off by default).** Off, everything above is unchanged. On, a one-finger pan no longer closes the heard post at once, and may open one before the lift. While the finger is down the map is looked at every 0.05 s (`MapLivePreview`), its speed being its way on the screen over the last 0.1 s. Slower than 250 pt/s for two looks running, the post on the reticle is heard, picked as everywhere (`MapFocusViewfinder`). Faster than 650 pt/s, or its face more than 20 pt past the reticle, it closes; between the two speeds what is open stays and nothing opens. Another takes over when it stands 12 pt nearer, the map slow. Under the finger the heard face grows where it is, over neighbours that do not move, with no drift (`MapFacesScene.heardFloats`, `PlacementEngine.layouts`). At the lift it drifts and they make room; a glide that leaves it on the reticle keeps it, one that brings another goes straight to that one, and a release faster than 650 pt/s closes it. Its sound and its moving picture wait for the 0.25 s dwell. Two fingers, a zoom and a rotation free the map as before. In DEBUG, `-map-live-slow`, `-map-live-close` and `-map-live-margin` tune the three numbers.

**The count under the heard face (#3103) is a tap, never the ground.** In wide views the place in the reticle shows "Lyon · 214" under its face. A tap on it, within 44 pt, opens the place's page on the posts it counted; the face keeps its own tap where the two meet, a long press there is the heard face's menu, and a pan or a pinch starting on it moves the map (it is drawn by the faces' layer, `MapPlaceLabels`, with no view to catch the touch: `MapboxCanvas.placeCountHit`). The grey names take no touch. VoiceOver: "Lyon, 214 posts", activation or the action "Open Lyon".

**A city's small dot (#3161) opens the city.** A city too near a bigger one for a face shows one hollow dot of 8 pt, moved clear of the bigger one's ring. A tap within 22 pt of it, a face there coming first, zooms in about the city until it has faces of its own (`MapboxCanvas.openPlaceDot`). VoiceOver: "Amiens, 8 posts", "Zooms in on them".

**Taught by playing (#2940), no new gesture.** The edge zoom's glow comes once ever, after the viewer's third pinch, not at the first run (`MapEdgeZoomHint.pinched`). Nothing else is taught: the ghost thumb that taught the snapped step went with it (#3037).

**Who takes a one-finger touch on the map (#2941), in order:** a double tap's second touch (within 0.35 s and 40 pt of a tap on the ground) is the quick zoom's — the edge zoom fails at its touch-down (`MapQuickZoomRecognizer.claims`), and Mapbox's pan waits for the quick zoom to fail, which a first touch does once slid 10 pt (`MapQuickZoomRule.tapSlop`), about where a pan begins anyway (`installFreeNav`); lifted at once it is the double tap's one level in. A first touch in the right strip: leftward within 8 pt is the tab exit; landing within 16 pt of the edge and staying within 20° of vertical for 12 pt is the edge zoom; anything else is the pan. Mapbox's pan, pinch and rotation wait for the edge zoom to fail. **A long press** (#2928, #2995): still for 0.5 s on a face, within 8 pt (`MapFaceMenuPress`), it brings the face onto the reticle and opens its menu — Hide this post, Show less like this, Fewer from <author>, Report, Block <author> (#3064, the owner's device check 2026-12-21, variant A: the menu beside the face "appears a bit anywhere and you don't really know which annotation it belongs to"). The haptic at the press; the camera glides 0.3 s on the hero's curve (`MapPressedFaceGlide`, `ZoomFlightSpring.timing`; Reduce Motion: a jump) so the face's true point stands on the focus spot, and the face is heard — halo, tether, sound (`MapboxCanvas.bringOntoReticle`); a face already on the reticle (its true point within the ring's 9 pt) moves nothing. Then the system's menu opens out of a clear strip 8 pt right under the face at its heard size, its speaker's seat included — over it only when the room under it, to the screen's safe area, is shorter than the menu's estimated height (Dynamic Type, small phones; `MapFaceMenuAnchor.menuHeight`), so it never opens over the face and always at the same place. After the menu the face stays heard: it is under the reticle. The face's tap is cancelled, as before. VoiceOver: the same verbs as the face's custom actions.

### 2 bis. The wall of media (pushed from the map, #3244, behind `-media-wall`)

`PostSurfaces/Grid/MediaWallViewController.swift`: `PostGridPageView` in both directions, moved by `PostGrid/Layout/MediaWallScroll.swift`. One way per drag, chosen at its start; an unclear diagonal goes up or down.

| Slot | Does | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | **Back**, a slow swipe too: from the strip, the table lets the full-surface pop begin | N edge pop, `swipeTable` | Chevron | `-media-wall` |
| ← T-edge, ← in | The wall steps one or two columns to the right; at its side it comes back | O `MediaWallScroll` | VO scroll | same |
| → in | The wall steps one or two columns to the left. Never back: the table blocks it | O `MediaWallScroll`, `swipeTable` | VO scroll | same |
| ↑ in, ↓ in | Free scroll. No refresh | N | VO scroll | same |

### 3. Messages inbox (tab root)

`Chat/Inbox/MessagesInboxViewController.swift`; a `HorizontalPagerView` of Chats · Requests · Suggestions with `reservesLeadingEdge = false` and `endPullTarget = makeTabSwitchPull()` (`:220-221`); exits `[.leading, .trailing]` (`:943`). No row swipe actions (refused on purpose, `ConversationListViewController.swift:23-26`; row actions are the long-press menu). Search mode covers the pager: horizontal drags do nothing there.

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | Same as → in (the pager owns the edge at the root; the pop refuses at a root) | O pager | As → in | — |
| ← T-edge | Same as ← in | O pager | As ← in | — |
| ← in | Chats, Requests: next page. **Suggestions: switch to Profile** | O `HorizontalPagerScrollView`, `PagerEndPullTracker` | Selector segments in the bar (`PagedTabBar`, `:239-260`); Profile tab | — |
| → in | Requests, Suggestions: previous page. **Chats: switch to Map** | O | Segments; Map tab | — |
| ↑ in | The page's list scrolls; the stacked search field folds into the bar | N table view, `hidesSearchBarWhenScrolling` (`:548-556`) | VO scroll (N) | — |
| ↓ in | Scrolls back; at the top, **refresh** that page | N scroll; O `AppRefreshControl` per page | VO "Refresh" (#2842); pages also refresh when paged to and on return | — |

### 4. Profile (tab root, own profile)

`Packages/Features/Profile/Sources/Profile/Views/ProfileViewController.swift` (a `HeroPageViewController`), pager `HP/HeroPagePager.swift`. At the root `applyTabRootEdges()` sets `reservesLeadingEdge = false` and the end-pull (`ProfileViewController+TabSwitch.swift`); exits `[.leading, .trailing]`. Posts alone until the other sources answer: with one page, a horizontal drag only pulls the tab beside. Select mode (History, Saved) turns paging off: both horizontal slots do nothing, the tab switch included (`ProfilePileSelection.swift:160`).

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | Same as → in | O `HeroPagePager.PagerScrollView` (`:872-907`) | As → in | — |
| ← T-edge | Same as ← in | O | As ← in | — |
| ← in | Next tab. **Last tab:** the pager's own band (no tab after Profile, 0018 Q4). A carousel with a photo to its right keeps the drag | O pager + `MediaCarouselTouchRouting`; `TabSwitchTransition` | Selector (`PagedTabBar`, in the header, then the bar) | `-profile-many-tabs`, `-channels` (add tabs) |
| → in | Previous tab. **First tab: switch to Messages**. A carousel with a photo to its left keeps it | O | Selector; Messages tab | Same |
| ↑ in | The page scrolls; the header docks under the bar, the selector moves into it | O `HeroPageViewController.applyHeaderOffsetNow` (`:518-531`) on N scroll | VO scroll (N) | — |
| ↓ in | Scrolls back; at the top the banner stretches, then **refresh** at 160 pt | O `HeroPullToRefreshView` → `heroPageRefresh()` | VO "Refresh" (#2842) | — |

### 5. Someone else's profile (pushed), and the person lists

Same controller, pushed, `.nativeBack`. Its table (`ProfileViewController+TabSwitch.swift`, #2843) sends → in to the previous tab past the first (`SwipeAnswer.previousTab`); its claim keeps → for a carousel with a photo to its left (`ProfileDismissalPolicy`). So the full-surface pop begins only on the first tab, and not through such a carousel. No end-pull. The pager's pan waits for both pops (`PagerBackSwipeOrder`, `CN/PagedScreenSwipes.swift`) and refuses its first 28 pt.

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | **Back**, on every tab. **?** Past the first tab, the pager refuses 0–28 pt and the gate refuses the full-surface pop, so 20–28 pt belongs only to UIKit's edge pop, whose width is not in our code: a dead band may exist there | N edge pop + O enabler | Back chevron | — |
| ← T-edge | Same as ← in | O | Selector | `-profile-many-tabs`, `-channels` |
| ← in | Next tab; last tab → band | O pager | Selector | Same |
| → in | **First tab: back** (full-surface). A carousel with a photo to its left pages instead. **Later tabs:** previous tab | N content pop + O table and claim | Chevron; selector | — |
| ↑ in | As the tab root | O | VO scroll | — |
| ↓ in | As the tab root (stretch, refresh) | O | VO "Refresh" (#2842) | — |

**Relationships** (`ProfileRelationshipsViewController`) and **person lists** (`HP/Lists/PersonListsViewController.swift`) follow the same pattern with a `HorizontalPagerView` that keeps its 28 pt edge and has no end-pull: → L-edge back; → in back on the first tab only (Relationships: not while searching), previous tab after; ← last tab band; ↓ at the top `AppRefreshControl`, VO "Refresh" (#2843). The same **?** dead band past the first tab applies. Until 2026-12-28 the control refused every pull on both: it counted the titled blur's clearance, larger over an empty list, as the list fully open.

### 6. Settings (member pushed, guest tab root)

`Packages/Features/Settings/Sources/Settings/Views/Settings/SettingsViewController.swift`: a vertical list, `.nativeBack`; since #2842 it declares an empty swipe table, so a guest's Settings joins the tab swipe. Member: pushed on the Profile stack by the gear (`ProfileViewController.pushSettings`, `:721-724`). Guest: the root of the second tab (`Shell/ProfileTabCoordinator.swift:90-111`).

| Slot | Member (pushed) | Guest (tab root) | Decided by | Equivalent | Flags |
|---|---|---|---|---|---|
| → L-edge | **Back** | As → in | N edge pop + O enabler (refuses at a root) | Chevron; guest: tab bar | — |
| ← T-edge | Nothing | Nothing | — | — | — |
| ← in | Nothing | Nothing (no tab after Settings) | — | — | — |
| → in | **Back** (full-surface, ungated) | **Switch to Map** (#2842) | N content pop via O proxy; O `TabSwitchEdgeRecognizer` | Chevron; tab bar | — |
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
| ↓ in | In the drawer: scroll; at the top **refresh** + large title. Sliver: block | N / O `AppRefreshControl` | VO "Refresh" (#2842); each reveal reloads | — |

### 8. Full-screen media post

`Snap/SnapFeedViewController.swift` and friends. `leaving = .ownGesture` (`:2858`), so `NativePopPolicy` refuses UIKit's pops; the edge pop is also disabled outright (`setNativePopSuppressed`, `:232`). The **opening** decides the close:

| Opening | From | Close on →, ↓ (first post), ↑ (last post) |
|---|---|---|
| **H** hero | A media post from a grid, profile, Discover tile (`Snap/SnapFeedAssembly+HeroOpening.swift`); map media face (`Maps/MapsViewController+Canvas.swift`) | Media: `ZoomDismissInteractionController` flies the picture home. Text page reached by paging: the plain push's slide and pull (`armAsCardCloseAlongsideFlight`, #3019) when the feed can page; a feed of one post cannot |
| **P** plain push | Every text post, from every surface (`pushSnapFeed`, `presentSnapFeedHero` for words, the map's text faces, #3019), Reduce Motion | Slide: → scrubs the pop 1:1; ↓/↑ is a **pull** with an indicator, past a threshold (`SnapPagerDrive.pullToClose`) |
| **R** route push | Notification, deep link (`App/RouteResolver.swift:290-325`, `ownsInteractiveDismissal: false`) | → is UIKit's **full-surface pop** gated by `ContentPopGating` (`:2818`). ↓ on the first post and ↑ on the last: **block** (the pager yields, no driver) |

Side list closed unless said. While the reaction rail is up (the ♥'s long press, #3077; no stake menu since #3076), no slot below reaches the page: iOS's popover covers the window (#3216), the hold's finger is taken from the page (#3215) and the pager is held; its own vertical drag opens the full emote panel one way and closes the other (#3078, #3215, §16).

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge (28 pt) | **Close** per opening, even on a carousel with photos to the left (the carousel yields the strip). Side list open: **closes the list**. On the post's foot too: its slide leaves the strip (#3276) | O `SnapZoomDestination.zoomHorizontalDismissalPermitted` (`Snap/SnapZoomDestination.swift:909`); carousel `EdgeYieldingScrollView` (`Packages/Core/PostGrid/Sources/PostGrid/Cells/MediaCarouselView.swift`); R: N content pop; list: `SwipeStageArbiter` `.panel` (`Snap/SnapSideListSession.swift:164`) | Back ‹ (`Snap/SnapNavigationBarComposer.swift`); list: tap the card | — |
| ← T-edge (44 pt, or on the trailing column) | Single picture or clip: **push the author's profile**, following the finger. Carousel: **open the side list** (#1720). List open: push the card's author. **?** On the footer emote strip, the trailing 44 pt meets the arbiter's edge rule before any owner check, and the arbiter recognises simultaneously: both may run | O `SnapSideListSession.swipeStage` (`:112-190`), `InteractivePushDriver`; carousel `yieldsLeftwardDrag` (`MediaCarouselView.swift:268`) | Author: tap the author line (VO button). Side list: **none** | — |
| ← in | Carousel with pages to the right: next photo. Otherwise **open the side list**. Emote strip: scrolls. **The post's foot, from the top of the author's line to the media strip, on a clip or several photos: scrub or browse** (#3276; the caption had it from #2269 and no longer does). List open: author push from the card. Keyboard up or pager decelerating: block | O arbiter + `MediaCarouselTouchRouting`; `Snap/SnapFootSlide.swift`, `Snap/SnapMediaPageBarView.swift` | Photos: strip segment tap, VO adjustable "Photo n of N". Side list: **none** | Classic: no emote strip; the danmaku ticker scrubs (`Snap/SnapCommentTickerView.swift:1099`) |
| → in | Carousel with photos to the left: previous photo. The post's foot: scrub or browse, as ← in. Otherwise **close** per opening. Emote strip: scrolls / band. List open: closes it. **?** R opening: UIKit's content pop asks the foot's slide (`footSlideTakes`), and its gate ignores the carousel; whether it yields to a carousel with travel is UIKit's | O `zoomHorizontalDismissalPermitted` + `yieldsRightwardDrag` (`MediaCarouselView.swift:252`); R: N content pop | Back ‹ | Classic: ticker |
| ↑ in | **Next post** (the pager's own settle, #3052, `Snap/SnapSharpSettle.swift`, timed as a text page's, 0.15–0.26 s, #3141, `Snap/SnapPageTiming.swift`; native paging with `-snap-sharp-settle-off`). Last post at rest: **close upward** (H, P; P as a pull). R: **block**. The map's reader for 13–17 (#2926): **rebound** (`FeedViewModel.endRebounds`). List open on the last post: closes the list | N paging gated by O `SnapFeedCollectionView.gestureRecognizerShouldBegin` (`:28-52`), `zoomUpwardDismissalPermitted` (`SnapZoomDestination.swift:833`); `Snap/SnapSideListEdgePull.swift` | Next post: **none** (no custom action, no `accessibilityScroll` in Feed). Close: back ‹ | — |
| ↓ in | Later post: **previous post** (#2056). First post: **close** (H, P; P as a pull); R: **block**. Keyboard up, or on the emotes, the like bubble or the composer: refused | O `SnapVerticalDragRouter.downwardOwner`, asked by the pager and `zoomVerticalDismissalPermitted` (`SnapZoomDestination.swift:772`) | Previous post: **none**. Close: back ‹ | — |

### 9. Text post page

The same feed, on a text post: the pager is off (`isScrollEnabled = false`) and pages move by the drive (`Snap/SnapPagerDrive.swift`), or by the pager while the page only shows its stand-in (#2855); both settle through `Snap/SnapPagerSettle.swift`, timed by `Snap/SnapPageTiming.swift` (one rule, media pages included, #3141); comments are a resting `PD/PostDetailViewController.swift` with Popular · Recent tabs. Openings as in §8. No layout flag: #2704's page is unconditional. The card's ♥ long press raises the reaction rail (#3077) as on a media page: no slot reaches the page while it is up, and its drag opens the full panel, ↓ where it does not fit over the ♥'s row (#3215, §16).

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

Also: the voice hold on the empty field and on the microphone, keyboard up or down (← cancels, ↑ locks; a tap on the microphone, and VO "Record voice message", record locked, `TK/CommentsInputBar+TrailingBubble.swift`); the floating preview's drag to a corner or stash (`SnapCommentsPreview`, `:905`; tap un-stashes). **?** Swipes on the media above the undimmed sheet: no code vetoes them (the catcher has a tap only, the feed's pans never check for a presented sheet); whether UIKit delivers those touches to the presenter decides whether a close or the side list can start.

### 11. Conversation thread

`Chat/Thread/ConversationThreadViewController.swift`, pushed on a tab stack, `.nativeBack`, system Back button. Its table (`ConversationThreadViewController+Swipes.swift`, #2843) sends ← to a push while the peer is known, in `.full` mode; `SwipeStageArbiter` carries it. Its claim keeps ← for what drags sideways, never →. **Swipe to reply** (#3043): a leftward swipe on a message (`CommentRowView+ReplySwipe`, claimed through `SwipeContentClaiming`, ahead of the stage); a tap on the body no longer replies. Equivalents: Reply in the message menu, VoiceOver "Reply".

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | **Back**. On a voice bubble the bubble's holds must fail first (`Packages/Core/VoiceKit/Sources/VoiceKitUI/VoiceView.swift:1513-1557`) | N edge pop + O enabler | Back button | — |
| ← T-edge | Same as ← in (the arbiter knows no edge) | O | As ← in | As ← in |
| ← in | On a message that can be answered: **reply** (#3043; not on one on its way or failed, nor in a peek or a channel's reader). Elsewhere, 1:1 with the peer known: **push the peer's profile**, following the finger; the messages behind do not scroll, even on a diagonal drag, and a second finger does nothing (#3042). Declined (nothing, no band) on the composer, a text view, a voice panel, a sideways scroller (`ownsHorizontalDrag`), in a group or channel, peer loading, preview. Voice waveform: seeks; rest of the panel: **block** | O `SwipeStageArbiter` + `InteractivePushDriver` | Tap the peer pill (`didTapIdentity`); group: pill → group info. Seek: VO adjustable ±5 s | `-group-chats`, `-channels` (no push stage) |
| → in | **Back** (full-surface). Voice bubble: seek / block. **?** On the composer: no code keeps the content pop off the field's text selection | N content pop via O proxy | Back button | — |
| ↑ in | Scrolls to newer; band at the bottom. **Composer bar: block** (`CommentsInputBar.swipeRecognizer` begins on a vertical drag and does nothing: `onPageSwipe` is nil here, `TK/CommentsInputBar.swift:1641, 1945`). **?** That pan against a multi-line field's own scroll: no simultaneity rule. Holding the empty field, or the microphone beside it: slide up **locks** the recording; a tap on the microphone records locked at once (#3160) | N scroll; O bar pan; O `TK/VoiceComposer.swift`, `TK/VoiceHoldGesture.swift` | Lock: VO "Record voice message" | — |
| ↓ in | Scrolls to older; near the top **loads older** (`:2296`); no pull to refresh (removed, `:568`). Keyboard up: interactive dismiss (`:559`). Composer bar: block | N scroll + keyboard; O loader | Keyboard: tap the stream | — |

Holding the field and sliding ← cancels the recording (100 pt, or released past 55 %); once locked, the strip's buttons and the bin. **Group info** (`-group-chats`, `ConversationInfoPageViewController`, a one-tab hero page): → L-edge and → in back, ← nothing, ↑ scrolls, ↓ at the top **refresh** (`heroPageRefresh()`), VO "Refresh" (#2843): the page is read again over what is shown, and the loader ends with the read. Until 2026-12-28 nothing ended it and the dots stayed over the title. A channel's info screen is the same class.

### 12. Place page

`Packages/Features/Place/Sources/Place/PlaceProfileViewController.swift`: a hero page with one tab, pushed by `App/RouteResolver.swift:276-283` (from the map: the row's menu, the fold's "Open place"). `.nativeBack`; its table (`PlaceProfileViewController+Swipes.swift`, #2843) declares its refresh alone. Left by the native back only: the downward landing on a place page went with the clusters (#2689, `Maps/MapsViewController+Canvas.swift:521`).

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | **Back** to the map (the pager refuses the strip, `HP/HeroPagePager.swift:882`) | N edge pop + O enabler | Back button | — |
| ← T-edge | Same as ← in | — | — | — |
| ← in | On a shelf row: scrolls. On a Recent card's carousel: next photo. Elsewhere nothing (one page, no end-pull, no bounce) | N scroll views; `MediaCarouselView` | Rows: VO scroll | — |
| → in | **Back** (full-surface). A shelf with room to its left scrolls back instead, by UIKit's arbitration (seen in the simulator, 2026-12-27; a Recent card's carousel was not tried) | N content pop via O proxy | Back button | — |
| ↑ in | Scrolls; the header climbs; loads more near the end | N | VO scroll | — |
| ↓ in | Scrolls back; at the top the banner stretches, then **refresh** | O `HeroPullToRefreshView` | VO "Refresh" (#2843); "Try Again" when failed | — |

### 13. Shop

`Packages/Features/Maps/Sources/Maps/Countries/ShopStorefrontViewController.swift`, list `CountryShopViewController.swift`. Always a push (`StakeShop.push`, `DS/StakeShopOpening.swift:56-71`) on the topmost full-screen stack; the wallet sheet comes down first. `.nativeBack`, an empty table (`Maps/Countries/ShopSwipes.swift`, #2843). Pushed on a stack other than a tab stack (over a full-screen presentation), it gets UIKit's default back rules, not the enabler.

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | **Back** (shelf rows give up the first 28 pt) | N edge pop + O `ShopShelfRowScrollView.keepsDrag` | Chevron | — |
| ← T-edge | Same as ← in | — | — | — |
| ← in | On a shelf with room: scrolls. **?** At the shelf's end or off a shelf, no recogniser of ours takes it; whether the outer vertical scroll view takes a horizontal pan is UIKit's | O row / ? | Countries: "See all"; other shelves: none | — |
| → in | Shelf scrolled: scrolls back. At its start or off a shelf: **back** | O row + N content pop | Chevron | — |
| ↑ / ↓ in | Scroll, no refresh; the country list's search dismisses the keyboard on drag | N | — | — |

### 14. Wallet sheet

`Packages/Features/Wallet/Sources/Wallet/WalletSheetViewController.swift` (`wrappedInSheet`, `:171-216`): `.pageSheet` in a plain navigation controller, small and large detents, starts small, grabber, scrolling expands. No `isModalInPresentation`. Pushes inside (Stakes, Activity, How it works) go back by the app's one policy since #2843 (decision 3), with an empty table each (`WalletSwipes.swift`); Stakes and Activity switch by a segmented control, taps only.

| Slot | Today (sheet root) | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge, ← T-edge, ← in | Nothing | — | — | — |
| → in | Nothing; on a pushed screen inside: back | N | Chevron | — |
| ↑ in | Small: **grows to large**; large: scrolls | N sheet | **?** No button in our code; whether VO can operate the grabber is UIKit's | `-wallet-sheet-large` (large only) |
| ↓ in | Large at top: to small. Small at top: **close**. Scrolled: scrolls | N sheet | ✕ (`:540-545`) | `-wallet-sheet-large` (a drag closes outright) |

### 15. Upload flow

"Upload Media" and the camera are `UploadNavigationController`s presented `.fullScreen` (`UploadFeatureBuilder+Flow.swift`, `makeNavigation`). **A pull down from the top of the gallery closes it** (#3279, `PagePullDismissal`), only while it is the stack's root; the camera, the editor and the last step have none. Attaching media in a thread opens the same picker as a `.pageSheet` with `[.large]` (`UploadFeatureBuilder+Send.swift:63-75`). Back is **ours**: `Up/UploadNavigationController.swift` takes UIKit's full-width pan and lets it begin only within 20 pt of the edge, never inside `MediaEditorBandView` (`:150-243`); it does not read `leaving` or `NativePopPolicy`.

**Picker** (stack root, `Up/MediaPickerViewController.swift`): albums are pages of a `HorizontalPagerView`, album strip `PagedTabBar`.

| Slot | Today | Decided by | Equivalent | Flags |
|---|---|---|---|---|
| → L-edge | **Nothing, even on album 2 and later**: the stack gate refuses at depth 1 (`:161`) and the pager yields its 28 pt edge (`reservesLeadingEdge` default) | O both | Strip tap | — |
| ← T-edge | Same as ← in | O | — | — |
| ← in | Next album; last → band. Selection tray: long press then drag reorders (`SelectedMediaTrayView.swift:150`) | N paging in O pager; O tray | Album: strip tap or pill drag. Reorder: **none** | — |
| → in | Previous album; first → band | Same | Strip tap | — |
| ↑ in | Grid scrolls | N | VO scroll | — |
| ↓ in | Grid scrolls; at the top, full screen: **close**, the page 1:1 under the finger, past a third or on a flick; with photos picked it resists, comes back and, past 60 pt of finger or on a flick, asks the ✕'s question (#3279). In the thread sheet: **close**, without the "Discard N items?" that ✕ asks | N, then O `PagePullDismissal` (full screen) / N sheet | ✕ (asks first; VO escape = ✕) | — |

**Two fingers change how many photos stand per row** (#3163): 5, 3 or 1, as in Photos (`Up/PickerGrid/`). The photo between the fingers stays there while the grid being left fades into the one being reached, lined up on it (`MediaGridZoomStage`, `MediaGridZoomModel`); the release lands on the level the pinch was heading for (`MediaGridLanding`). From the moment the pinch is recognised until the grid has settled, the grid's scroll, the swipe between albums and the album strip are off (`MediaPickerGridZoom.hold`); a swipe it interrupts lands on the album most in view, the only one that may take the fingers. VoiceOver: "Larger photos" and "Smaller photos" on every photo. Reduce Motion: nothing follows the fingers, the level cross-fades in at the release.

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
| New message | `Chat/ChatFeatureBuilder+NewMessage.swift:20-24` | pageSheet [.large], plain nav controller; pushes get UIKit's own back | N, unguarded | ✕ |
| Thread media picker | §15 | pageSheet [.large] | N, **unguarded** (drops a selection) | Cancel (asks) |
| Search filters | `Packages/Features/Search/Sources/Search/Views/SearchFilterSheetViewController.swift:102-118` | pageSheet, content detent | N; **off while a segment is touched** (`setSheetDragEnabled`, `:276`) | Cancel / Done |
| Full toast message | `DS/ToastMessageSheet.swift:77` | pageSheet | N | Close |
| Sticker picker | `Up/Editor/MediaEditorOverlayMode.swift:254` | sheet [.medium, .large] | N | ? not found |
| Appeal | Settings `DecisionDetailViewController.swift:405` | `isModalInPresentation = true` | **block** | Cancel |
| Gallery, Text Post (#3272), New Channel (#3270) | `UploadFeatureBuilder+Flow.swift`, `Feed/TextPost/TextPostAssembly.swift`, `Chat/ChatFeatureBuilder.swift` | fullScreen | O `PagePullDismissal` (#3279): from the top bar or content at its top, once the content has nothing left to scroll; asks what the ✕ asks when something would be lost, past 60 pt of finger or on a flick; refused while sending or creating | ✕ |
| Camera, thread photo viewer | `UploadFeatureBuilder.swift`, `Chat/Thread/ThreadMediaViewer.swift:34` | fullScreen | No | ✕ / tap |
| Thread video | `ThreadMediaViewer.swift:27` | `AVPlayerViewController` | ? AVKit's own | AVKit's |
| Profile switcher | `Packages/Features/Profile/Sources/Profile/Views/ProfileSwitcherMenuView.swift:68` | overFullScreen | ? not settled | VO escape (`:217`) |
| Quick composer | `TK/QuickComposer.swift:158` | overlay, not a sheet | O `UISwipeGestureRecognizer(.down)` on the bar; a touch outside (one on the field on its way down brings it back up, #3170). Neither while a voice take is in the field: it goes by its own controls | **None**; no VO escape found |
| Reaction rail (#3077, the ♥'s long press on a media page, a text page or in the comments sheet) | `Packages/Core/EmoteKit/Sources/EmoteKit/Reactions/ReactionRailOverlay.swift` (`+Drag`, `+Panel`), `Snap/SnapReactionRail.swift` | iOS's own popover (`ReactionPopover`, #3216), right over the ♥'s row, the page as it is under it (#3215); the pager held (`SnapPagerScrollLock`, `.reactionRail`) | **One vertical line** (`ReactionDrag`): the rail, the library. The library opens the way the arrow points, settled at the opening (`RailPlacement.Direction`): ↑ where it fits over the row (always on a media page), else ↓. **The hold's finger is the rail's alone**: as the rail opens, every other recogniser that tracks it, from the ♥ up to the window, is cancelled (`UIView.takeHeldTouch(for:)`: the page's pull, the pager, the tabs, the sheet, the back swipe, the hero's dismissal), and hears only the next touch; a second finger drags nothing until the first is up. **Toward it**: the hold's own finger carrying on past 6 pt, or a new touch on the rail or the arrow (O the bubble's pan, `ReactionRailOverlayView.gestureRecognizerShouldBegin`: more vertical than sideways; the rail's row never takes a vertical drag, `ReactionRailRow`) grows it 1:1; opened past a quarter of the way or on a flick. **Away from it**: the library back into the rail, 1:1, finished past halfway or on a flick, given back otherwise; 32 pt past the rail, iOS's own closing, the finger still down. It catches a spring where it stands. UIKit's own drags of its popover are off (`ReactionPopover.holdStill`). **On the library** (`ReactionRailOverlayView.cardPan`) only from its grid's end on that side: its top when it opened up, its foot when it opened down; the grid scrolls first (N), and pulled past that end in a scroll that began in it, it folds back (`EmotePickerView.onPullPastEnd`). **The hold's finger lifted without moving picks nothing**: its touch stays the ♥'s. **← → on the rail scroll its row** (N, `ReactionRailRow`: one row of every counted emote, #3086, passing behind the arrow, #3088; a drag that starts on an emote scrolls, its tap cancelled); the library's first row and its section bar the same. A tap outside the rail or the library closes, from the opening's first frame, and reaches nothing under it, the comment field included (O `ReactionOutsideTap`, on the window). A tap on an emote, ❤️ too, gives it or takes it back whole, and closes nothing; any close sends (#3216). **A long press on an emote** (O `ReactionRailOverlayView.hold`, 0.25 s, on a new touch, on the rail and in the library alike; it cancels the tap and the scrolls it beats) brings up its repeats over it, the next one up already chosen: lifting gives it, sliding goes to the other, sliding away gives nothing; with two other emotes given it only shakes. With `-economy`, a reaction closes, and under `-reaction-toggle` a tap on the viewer's own takes it back. A close from the library takes it home whole; the ♥ pressed again meanwhile opens the next one. The page popped, covered, left for another tab or hidden with the app takes the rail with it, at once (`ReactionPageWatch`) | A tap outside, the ♥ included; the arrow (VO "All emotes", "Back to reactions") opens and folds the library; VO escape |
| Toast | `DS/ToastView.swift:1319, 1728` | overlay at the top | O pan: **↑ dismisses**, other directions band | VO "Dismiss" + escape only |

Search results (pushed, Posts/Users pager): a finger on the selector suspends page and stack pans (`SearchResultsViewController.swift:656-741`); the same probe is in `HeroPageViewController.swift:723-748`. Search entry (`SearchViewController`) is `.nativeBack` since #3092: → L-edge and → in are UIKit's back, ‹ the same without the gesture; a swipe let go keeps the query and the keyboard.

## Inconsistencies

**Same slot, different meaning on comparable screens**

1. **→ in on a pushed screen** is back on the thread, Settings, the Shop, the place page, group info and a pushed profile's first tab; the previous tab on a pushed profile's later tabs; the previous item or nothing in the upload editor and finalisation, where back is edge-only (`UploadNavigationController` gate); a custom close on the full-screen post.
2. **← T-edge** means nothing of its own everywhere except two screens, which disagree: on the map it switches tab; on the full-screen post it pushes the author on a single media but opens the side list on a carousel.
3. **← in on a content screen** opens the side list on a media post, pushes the author on a text page (after the Recent tab), pushes the peer in a 1:1 thread and does nothing in a group thread. "Open the author" is a ← in on two screens and an edge-only swipe on the third.
4. **↓ on what is presented**: native sheets close; the full-screen post closes on its first post when opened by a hero or a plain push, but **blocks** when opened by a route (notification, deep link), ↑ on the last post likewise; ~~the full-screen upload picker has no swipe-down at all~~ (#3279), while the same picker as a sheet closes on a swipe and skips Cancel's discard question; the quick composer closes by our own swipe recogniser; a toast closes ↑ (it sits at the top).
5. **A hero-opened text page with no landing** has no drag close on any axis: back ‹ only.
6. **Composer bar ↕**: pages the feed on the full-screen post (`onPageSwipe`), is consumed doing nothing in the thread and the comments sheet, closes the quick composer.
7. **↓ at the top**: refresh on Messages, Profile, the place page, group and channel info, notifications and the person lists; none on Settings, the Shop, the wallet; older history in the thread.
8. ~~**No neighbour**: past Profile's last tab and on a guest's map right edge, the tab switch rubber-bands the screen alone on black~~ (#2842: the content's own rubber band, everywhere).

**An edge that does nothing where the interior acts (the owner's case)**

9. **Upload picker, → L-edge**: nothing at any album, while → in pages back. The pager yields its strip to a back swipe the root does not have.
10. **Map, ← in vs ← T-edge**: the interior pans, and only a 28 pt strip reaches Messages; Messages' leading end reaches the map from anywhere on its first page. The reverse case of the owner's rule: the interior is the content's, so the edge carries the screen's action.
11. **Pushed profile and person lists past the first tab** (**?**): the pager refuses 0–28 pt and the gate refuses the full-surface pop, so only UIKit's ~20 pt edge pop is left; 20–28 pt may do nothing.
12. **Four edge widths** (20, 28, 36, 44 pt), and the emote strip starts taking touches at 24 pt (`backSwipeEdge`) inside the 28 pt close strip.

**Two recognisers for one slot**

13. Full-screen post: the emote strip's trailing 44 pt against the arbiter's edge rule (both may run); the emote strip's 24–28 pt band against the close; the feed's pans under the open comments sheet; R opening's content pop against the carousel and the text page's tabs pager. All **?** above.
14. Thread: ~~the arbiter recognises simultaneously with the stream's scroll, so a diagonal leftward drag can scroll and push at once~~ (fixed by #3042: the push locks the screen it leaves, so the stream's scroll is cancelled where it stands and a second finger does nothing); the composer bar's pan against the field's scroll (**?**); nothing suspends the back swipes during a voice hold (**?**).
15. Quick composer: its swipe-down and the bar's own vertical pan, both on the bar, no delegate (**?**).
16. Map with the country offer open: a Mapbox gesture closes the offer; one finger is Mapbox's pan since #3037, so every pan does.
17. Settings → follow requests: the leading row swipe (Confirm) against the full-surface back swipe; no code of ours settles it.
18. Back is decided in three ways: the enabler on the tab stacks, the drawer's (#2842) and the wallet's (#2843); the upload stack's own edge gate; UIKit's default on the new message and sound sheets' stacks and on a Shop pushed over a full-screen presentation. The full-screen post also disables UIKit's edge pop outright and closes with its own gesture.

**Gesture-only actions**

19. Media post: next and previous post (the text page has VO "Next post" / "Previous post"); opening the side list.
20. Map: pan, rotate (VO reads every visible face, and the zoom has VO "Zoom").
21. ~~Pull to refresh on Profile, the place page, the person lists and group info~~ (VO "Refresh", #2842 and #2843).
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
| **↓ in** | Content first (scroll, previous post). At the top: **refresh** where the screen refreshes; on anything presented or full screen: **close**, unless the screen blocks for a stated reason or asks first because work would be lost | Route-opened post; ~~full-screen upload picker~~ (#3279); thread media picker (asks first) |

Fixed with it: every declared action has its equivalent (§ Inconsistencies 19–24 get one, or are declared content); one edge width (28 pt) for every strip of ours.

## Questions for the owner

1. **The map's tab exit.** The interior is the map's (pan), so the tab switch stands on a 22 pt right edge only. *Recommend:* keep it on the edge, declared as the map's edge slot, at the app's one width (28 pt). *Alternatives:* (a) no swipe out of the map, tab bar only; (b) a two-finger horizontal swipe.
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
