# Design doc: the feed prewarms its neighbours and never blocks (#2855)

Issue: #2855 · Status: **approved** by the owner on 2026-12-11 ("c'est bon pour le doc #2855, reco pour les deux"); the decisions are recorded on the issue · Prerequisite: #2844 (PR #2848, not merged yet)

**Where this doc lives.** In `dev/design/`, as the [template](../engineering/DESIGN_DOC_TEMPLATE.md) says. Decision 0018 went straight to `decisions/` because its issue asked for that; #2855 asks for a design doc, so the decision record (ADR) is written after approval ([decisions README](../engineering/decisions/README.md)). `dev/design/` has no index to add a row to.

**Line numbers** are those of `b07f3c70e`: `develop` `35d7d29ec` plus #2844's one commit, which `CommentsRepository`, `PostDetailViewModel` and `PostCommentsAssembly` need. Paths drop the `Packages/Features/Feed/Sources/Feed/` prefix where it is obvious.

## Problem

The owner on device, while checking #2844: "La sélection de l'annotation et le slide dans le feed est assez lent et saccadé." The owner's three rules:

1. The next posts are prewarmed, their first comments included.
2. A tap or a swipe never waits on data or on layout. A skeleton stands in until the data arrives.
3. The scroll is held only past an unloaded pagination.

### What was measured

- **Setup:** Debug build on the iPhone 18 Pro simulator (iOS 27), headless, with `-presentation-budget`, which times each main-thread run-loop turn and samples the main thread every 2 ms.
- **What the numbers are good for:** comparing turns with each other only. On the simulator Instruments' Animation Hitches will not record ("Hitches is not supported on this platform"), and `-interaction-latency` needs real touches. Hitch counts and tap → frame times therefore need the device.

| Path | Main-thread turn | What the sampler blamed |
|---|---|---|
| Text marker → native slide push | 605, 692, 1220 ms; 2141 ms (a marker standing for 9 posts) | `willDisplay` → `SnapCommentsCoordinator.presentRestingComments` → a whole `PostDetailViewController` built and installed before the slide starts |
| Media marker → hero flight | 695 (first open), 177, 293 ms; then 82 ms more after landing | `ZoomAnimator.present` running the feed's first layout; then the text panel's mount |
| Swiping the feed (`-snap-fling 8`, gentle and fast) | 33 and 37 turns over 16 ms, of which 6 were over 100 ms; worst 272 and 233 ms | A text page mounted at `willDisplay`, **even when it was built ahead** (`setEngagedInsets`, `joinFeed → cutStreamsToRoom`, `TextPageCardCell.cardHeight`, `applyStream`). Then the settle's synchronous neighbour build (67–70 ms) and the staged sheet warm (30–84 ms) |

### What the code does today

**Tap → feed.** Nothing is awaited before the push (charter P12 holds). Everything else runs inside the tap's turn:
- **Text marker:** `Maps/…/MapsViewController+Canvas.swift:228` → `SnapFeedAssembly+PlainOpening.swift:319` pushes a fresh feed. UIKit lays the feed out in the same turn, and `willDisplay` mounts the panel (`Snap/SnapFeedViewController+Delegates.swift:109` → `Snap/SnapCommentsCoordinator.swift:621-703`).
- **Media marker:** builds a fresh feed (`:423`), loads its view (`:476`), and pushes it (`:513`). `ZoomAnimator.present` lays the feed out inside the flight setup (`Core/CoreNavigation/Sources/Transitions/ZoomAnimator.swift:283`, `:310`).
- **Placeholder:** one exists for flights, `Snap/RestingCommentsPlaceholderView.swift:30` installed by `installRestingPlaceholder`, but only behind the DEBUG flag `-defer-resting-comments` (`Snap/SnapFeedViewController.swift:159`).

**Swipe and settle.**
- **At settle:** `warmSettledWindow` (`Snap/SnapWarmPlanner.swift:208`) warms comment streams, players (`VideoLookahead`), decoded images for −1…+2 and emotes. It also **builds the text panels for ±1 synchronously**, including a `layoutIfNeeded` (`SnapCommentsCoordinator.swift:324-347`; the warm holds 3 panels, `:134`).
- **At release:** `scrollViewWillEndDragging` asks `reachableCeiling()`, which builds the next panel synchronously if it is not ready (`Snap/SnapPageReadiness.swift:102-114`; `+Delegates.swift:236`). The text page's drag asks it on every frame (`Snap/SnapPagerDrive.swift:268-273`) and builds the previous page mid-drag (`:148`).
- **The readiness gate:** `isPageReady` (`SnapPageReadiness.swift:47`) makes a text page whose panel is not built read as the end of the feed. That blocks the swipe, against rule 2.
- **The pattern to reuse:** only the media page's sheet warm is already staged over `RunLoopTurn.afterCommit` turns (`SnapCommentsCoordinator.swift:247`).

**Comments.**
- **What the warm holds:** `PostOpenWarm` (`Core/PostSurfaces/…/PostOpenWarm.swift`) keeps Recent's first page (50 comments) and the `ListPreviews` seeds (5) for one post.
- **What a text page opens on:** Popular, asked for one screenful by #2844 (`PostDetail/PostCommentsAssembly.swift:73`). A page of that size is never the cached page (`Comments/CommentsRepository.swift:388-390`), so every text page asks Popular over the network when it mounts (`PostDetail/PostDetailViewModel.swift:1238`, `RankedCommentsStream.swift:69`).
- **Replies:** each such page also asks the replies of every thread that has any (`CommentsRepository.swift:417`).
- **What the map warms:** the visible posts and their Recent page, at most 16 (`Maps/…/MapsViewController+Previews.swift:47`, `Snap/FeedPlaybackWarms.swift:87`).

**Pagination.**
- **When the next page is asked:** at the displayed index `count − 5` (`Core/MediaCore/…/ListLookahead.swift:37`; `ViewModels/FeedViewModel.swift:586`).
- **A failed page:** fails silently and is asked again only by a later `willDisplay` (`:753`).
- **At the end of what is loaded:** the pager bounces natively, and the paging loader never shows, because `atCorpusEnd` is always true there (`Snap/SnapPageLoaders.swift:91`).
- **What the screen cannot know:** `RenderState` carries no paging state (`FeedViewModel.swift:35-41`).
- **Which feeds paginate:** map feeds are complete sets. The Feed tab and the feeds opened from a grid with a continuation do paginate.

## Goals and non-goals

**Goals** (the issue's done-when):
- [ ] A marker tap starts its transition in the tap's own turn. On the device, Animation Hitches shows no hitch over one frame.
- [ ] The settle after a swipe hitches nowhere. A neighbouring page, its first comments included, is already laid out when it comes on screen.
- [ ] Comments still loading show a waiting state, and nothing jumps when they land.
- [ ] Past the last loaded post, while the next page loads, the feed holds and does not bounce into an empty page. It moves on only if the reader asked for "next" during the hold. Unit-tested.
- [ ] The PRs carry before and after numbers.

**Non-goals:**
- No backend change: the `limit` of #2844 is reused.
- No player pool change: decoders stay as few as today.
- No change to the viewport rule ([0014](../engineering/decisions/0014-viewport-share-decides-playback.md)).

## Prior art

- **Texture (AsyncDisplayKit, Facebook, then Pinterest): [intelligent preloading](https://texturegroup.org/docs/intelligent-preloading.html).**
  - Three ranges, measured in screens: *preload* (fetch the data), *display* (decode and lay out off the main thread) and *visible*.
  - The ranges are larger ahead than behind, and swap when the scroll turns around.
  - Cost: a parallel node tree and layout off the main thread. Far too heavy to adopt here, but the ranges map onto our window directly: data −1…+2, built pages ±1, the page on screen.
- **UIKit's [`UICollectionViewDataSourcePrefetching`](https://developer.apple.com/documentation/uikit/uicollectionviewdatasourceprefetching).**
  - UIKit guesses from scroll velocity which items will show, and warns that the call is only a hint.
  - Cost: nothing warms at rest. `SnapWarmPlanner` already keeps this callback and adds a window stated at every settle (`SnapWarmPlanner.swift:195-207`).
- **Apple, ["Explore UI animation hitches and the render loop"](https://developer.apple.com/videos/play/tech-talks/10855/).**
  - A *commit hitch* is main-thread work that misses a frame's deadline. The measure is the hitch time ratio.
  - That defines the target: build in turns that commit no animation frame, never in the turn of a gesture.

## Similar and neighbouring code

| Piece | Decision |
|---|---|
| `SnapWarmPlanner` + `SnapWarmWindow` (players, images, comment streams, emotes) | **Reused:** the one prewarm path. It gains the text page's data and the staged builds. |
| `PostOpenWarm` (warm now / warm later, batches) | **Reused** for the Popular screenful. No second warmer. |
| `CommentsRepository.topPages` (synchronous cache) | **Extended** with the opening page, keyed by post. |
| Media sheet warm on `RunLoopTurn.afterCommit` (`SnapCommentsCoordinator.swift:247`, `Core/CoreNavigation/…/TabBarRevealPolicy.swift:173`) | **Factored:** the text panels' builds use the same staging. |
| `RestingCommentsPlaceholderView` + `installRestingPlaceholder` (`:426`) | **Reused** as the skeleton everywhere, not only in flights. |
| `SnapPageReadiness` | **Its gate is removed.** `reachableCeiling` keeps only the hold on unloaded data. |
| `TokenPager` / `FeedViewModel` paging | **Extended** with an explicit pagination state. |
| `SnapFeedViewController` reuse through `repoint` (`:2577`) | **Left apart** (alternative C). |

## Design

### 1. One prewarm path: data −1…+2, built pages ±1

`SnapWarmPlanner.warmSettledWindow` states the window at each settle:
- **Data, −1…+2:** the posts, plus their first comments. For a text post that is its **Popular screenful**. For a media post it stays Recent and the previews.
- **Pages, ±1 (text):** the panels, at most 3 as today.

**The Popular screenful cache** (Feed, `CommentsRepository`):
- The first Popular page at `TextPageOpening.screenfulLimit` is kept in a lock-protected cache beside `topPages`, read synchronously (`cachedOpening(for:)`).
- `RankedCommentsStream.loadFirst` renders from it with no skeleton, then refreshes behind it, as Recent already does.
- `PostOpenWarm` warms it for text posts.
- **Map:** text markers and the top three are warmed (the owner's decision); media markers keep today's warm.

### 2. Built off the gesture's turns

A neighbour's panel is built in stages: construct, then lay out at the size it will be mounted at, insets, the room cut and the card height included. Each stage runs on its own `afterCommit` turn, and only while the list is quiet (not tracking, dragging or decelerating, and no transition running). An interrupted stage resumes on the next quiet turn.

**Nothing is built in** `willDisplay`, `willEndDragging`, `reachableCeiling`, a drag frame, or the settle's own turn.

### 3. Mounting is a re-parent

`installRestingPanel` moves a warmed panel into its cell. Everything that depends only on the post and the page's size is already done, so the mount recomputes nothing. What depends on the cell (the top inset) is compared, and applied only when it changes.

### 4. The skeleton, never a blocked swipe

- **A page not built in time:** at `willDisplay`, it shows `RestingCommentsPlaceholderView` (the caption, the comments the warm holds as real rows, bones for the rest), drawn to the layout of #2704 and #2844. The real panel replaces it on the next quiet turn, on the same pixels.
- **The readiness gate goes:** any page whose model exists can be reached.

### 5. The pagination hold

- **`FeedViewModel.RenderState.pagination`:** `idle | loading | failed | exhausted`.
- **`SnapPaginationHold`:** a pure value type, unit-tested, kept with the other feed models. It decides from the offset, the page height, the post count and the pagination state:
  - `holds` is true at the last loaded post while the next page is `loading`.
  - `wantsNext` is set by a "next" gesture during the hold (a release toward the next post, or a text page's turn).
- **Wiring:**
  - the native pager: `scrollViewWillEndDragging` clamps to the last loaded post;
  - the text drag: it rubber-bands there;
  - the paging loader shows while the feed is held.
- **How it ends:**
  - **The page lands:** with `wantsNext` set, the feed settles onto the next post through the normal settle; otherwise it waits for the next swipe (the owner's decision).
  - **The page fails:** the hold is released and a retry is offered.
  - **The source is exhausted:** today's end stays, and a swipe up on a complete set closes the feed (#628).
- **When the next page is asked:** also at settle, and again while the feed is held.

### 6. The map open

- **Text marker:** no panel is built in the push. The feed's first layout installs the skeleton, and the panel mounts once the slide has landed.
- **Media marker:** nothing comment-related in the flight setup. `-defer-resting-comments` becomes the rule, and its flag is removed.

**What the map gives the feed:** the data it warmed (the post and its opening). The tap's turn is left with the controller, the push and the flight.

## Alternatives considered

- **A. Do nothing more:** the owner's report stands.
- **B. Build and lay out off the main thread (Texture's display range):** UIKit views and Auto Layout belong to the main thread, and a parallel layout engine is a rewrite. Rejected; the staged main-thread builds get most of the benefit.
- **C. Keep one warm feed controller for the map, re-aimed with `repoint`:** it would also save the bar glass that UIKit builds inside the push (`ZoomAnimator.swift`, `ZoomFlightProfiler` notes). It costs one more feed held in memory, and reuse has a history of bugs (the reset list at `SnapFeedViewController.swift:~2540-2577`). Deferred: measured after PR 4, and proposed only if the media open still hitches.
- **D. A skeleton post cell past the last loaded post:** that is exactly the "bounce into an empty page" the owner refused.

## Risks and measurements

**Risks:**
- **Memory:** at most 3 built panels (as today), plus data-only caches for +2. The Popular cache is bounded like `topPages` and cleared on a viewer change.
- **Network:**
  - a Popular screenful asks the replies of every thread it shows (`CommentsRepository.swift:417`), so the warm stays limited to text posts and the map's top three;
  - batches go through `PostOpenWarm`, which never asks for the same post twice.
- **The skeleton jumping:** the placeholder must match the text page's card (#2704) and its locked opening (#2844). Each PR compares simulator captures of the skeleton and of the panel.
- **A page stranded:** the gate has stranded pages twice before (`SnapPageReadiness.swift` comments). With the gate gone a page can no longer be unreachable; the risk moves to a skeleton that never gets replaced. A test holds it: every skeleton is replaced once the list is quiet.
- **Players:** no change. `VideoLookahead` keeps +1 warm and −1 kept.

**Measurement, before and after each PR:**
- **Simulator** (Debug build, run while nothing else builds, three runs each, the same post every time through `-maps-open-post <id>`), all with `-presentation-budget`:
  - the tap's turn for a text marker and for a media marker;
  - the turns over 16 ms during `-snap-fling 8` (gentle and fast) and `-snap-page-demo`.
- **Device** (the owner): `-interaction-latency` for tap → first presented frame; Instruments Animation Hitches for the hitch time ratio and the hitch count on both paths.
- **Tests:**
  - `SnapPaginationHold` and `FeedViewModel` pagination states;
  - the window that is warmed;
  - "nothing is built in `willDisplay` or `willEndDragging`", checked with a counter of panel builds;
  - every skeleton replaced once the list is quiet.

## Plan

| PR | Content | Packages | Verified by |
|---|---|---|---|
| **1. The data warm** | Popular screenful cache, `RankedCommentsStream` renders from it, planner window −1…+2, map warm for text markers and the top three | Feed (+ Maps wiring) | Feed lane; Debug build; `-warm-log`, `-presentation-budget` |
| **2. The pagination hold** | `RenderState.pagination`, `SnapPaginationHold`, clamp, loader, continue only if asked, failure release | Feed (+ MediaCore if `LookaheadPaging` moves) | Unit tests; simulator run with `-mock-latency` |
| **3. Staged pages (riskiest, alone)** | Staged ±1 builds, mount as a re-parent, skeleton at `willDisplay`, readiness gate removed | Feed | Feed lane; fling and page-demo budget runs; captures; owner's device check |
| **4. The map open** | Skeleton in the push and the flight; `-defer-resting-comments` becomes the rule | Feed, Maps | Budget runs for the tap; owner's device check with `-interaction-latency` + Animation Hitches |

PR 1 needs #2844's screenful (PR #2848): **it stacks on #2848 or waits for it to merge.** PRs 2 and 3 are based on `develop`. PR 4 follows PR 3, since it uses the same skeleton, and is stacked if PR 3 has not merged yet.

After approval, the decision becomes an ADR: "A feed prewarms its neighbours; a gesture never builds a page".

## Decisions needed

The owner took all of these on 2026-12-11 (issue comment):
- auto-continue only when "next" was asked during the hold;
- the map's Popular opening warmed for text markers and the top three only;
- data −1…+2 and built pages ±1;
- the skeleton, never a blocked swipe;
- this doc first.

Answered by the owner on 2026-12-11, with the recommendation taken for both:
- **After a failed page:** the loader turns into an inline retry control, with no toast.
- **Alternative C after PR 4:** it is proposed only if the device numbers still show a hitch when a media post opens.
