# 0018. One swipe table per screen, one pure resolver (design doc)

Issue: #2842 (epic #2840, step 2) · Author: Claude (agent session), for the owner · Status: Accepted (the owner, 2026-12-11: every recommendation taken) · Read at `develop` `0d1d70da9` (2026-12-11), with the inventory and the owner's 11 decisions in [`GESTURES.md`](../GESTURES.md)

This is a design doc ([template](../DESIGN_DOC_TEMPLATE.md)) kept with the decision records, as #2842 asks. The owner approved it on 2026-12-11 and answered its six questions (§ Decisions needed): its § Design is the decision.

**Update, the owner 2026-12-15 (#2943):** swiping between the main tabs is the app's behaviour, in Debug and Release. It no longer ships behind a launch switch, so the tab switch is unavailable only when the shell says so (something presented, a switch under way, the screen not its stack's root).

Path prefixes are those of [`GESTURES.md` § Legend](../GESTURES.md#legend): `CN/` CoreNavigation, `Tr/` Transitions, `DS/` DesignSystem components, `Snap/`, `Maps/`, `Shell/` (`App/Shell/`).

## Problem

A screen's swipes are decided by about fifteen pieces, each born of one issue, and 47 source files make their own pan or edge-pan recognisers. No screen says, in one place, what each of its swipes does. Precedence is settled pairwise, with `require(toFail:)`, a delegate or a hit-test walk at each meeting point. That is where the 24 inconsistencies in [`GESTURES.md` § Inconsistencies](../GESTURES.md#inconsistencies) come from: an edge that does nothing where the interior acts, two recognisers for one slot, the same slot meaning different things on comparable screens, and actions that exist only as a gesture.

The tab swipe (#2821) showed the cure on one axis. A tab root declares only which way it can be left (`TabSwitchParticipant.tabSwitchExits`). The shell finds the neighbour and drives the switch. #2840 asks for the same thing for every swipe of every screen.

## Goals and non-goals

Goals (each a check a reviewer can make):
- A screen declares one **swipe table**: for each slot, `action`, `passThrough` or `block`. The table is read when a drag begins.
- One **pure resolver** turns a drag's start, the content under the finger, the screen's table and its container's answer into one winner and the level that won. It has unit tests for every level, the owner's rule, `block`, the fixed rules and the equivalence requirement.
- **Native gestures are deferred to, never rebuilt.** UIKit's two pops, sheet dismissal, scroll views and Mapbox keep their recognisers. The resolver answers their begin question through the delegates we already hold, or makes our own recognisers stand aside.
- The shell, the side drawer and the tab roots (map, Messages, Profile, Settings) declare their tables in step 2. `TabSwitchParticipant` is removed. Every cell of the inventory for these screens behaves as today, apart from the owner's fixes listed in § Plan.

Non-goals:
- Migrating the other screens (full-screen post, text page, thread, sheets, upload…), the debug overlay and the `RepoGuards` check. All three are step 3 (#2843).
- Taps, long presses, pinches, double taps. They stay each element's own.
- Right-to-left layouts beyond what `SwipeStageArbiter` already mirrors. Slots are named in reading terms, so nothing here blocks right-to-left support later.

## Prior art

- **UIKit** settles conflicts pairwise, with failure requirements (`require(toFail:)`, `shouldRequireFailureOf` / `shouldBeRequiredToFailBy`) and begin vetoes (`gestureRecognizerShouldBegin`) ([UIGestureRecognizerDelegate](https://developer.apple.com/documentation/uikit/uigesturerecognizerdelegate); WWDC14 *Advanced Scrolling and Touch Handling Techniques*). It has no notion of a screen-level precedence order. The system edges are protected by a gate that runs before any app recogniser, and an app can only ask to defer them (`preferredScreenEdgesDeferringSystemGestures`). Cost: every pair is a separate decision, written where the two meet. That is our situation today.
- **Android nested scrolling** ([`NestedScrollingParent3`](https://developer.android.com/reference/androidx/core/view/NestedScrollingParent3), Compose's [`NestedScrollConnection`](https://developer.android.com/develop/ui/compose/touch-input/pointer-input/scroll#nested-scrolling)). A fixed protocol between a scroller and its ancestors: the parent gets pre-scroll, the child scrolls, the parent gets what is left. `HorizontalDragClaiming` already cites it. Cost: it is about consuming distance mid-drag, and it assumes every party is a cooperating view. UIKit's private recognisers (the pops, the sheet) do not cooperate.
- **Flutter's gesture arena** ([gesture disambiguation](https://docs.flutter.dev/ui/interactivity/gestures#gesture-disambiguation)). Every recogniser under the pointer enters an arena. The first to accept wins, and the last one standing wins by default. Cost: the order emerges from timing, not from a declaration, which is the "case by case" #2840 wants to leave.
- **Telegram-iOS** (open source, [`InteractiveTransitionGestureRecognizer`](https://github.com/TelegramMessenger/Telegram-iOS) in its Display module). One recogniser per container asks the view under the touch which directions it allows, at the touch's start. Cost: it replaces UIKit's pop with its own, which our owner's rule forbids ([ADR 0005](0005-native-chrome-belongs-to-uikit.md), and the owner on 2026-11-05: native gestures are UIKit's).
- **In this repository**, the pattern that works is "one pure answer, asked by both sides": `SnapVerticalDragRouter` (#2056) decides once whether the pager or the dismissal owns a downward drag, and both recognisers' gates ask it. `NativePopPolicy` and `DismissalArbiter` are pure tables of the same kind.

**Chosen:** the Telegram shape for the *declaration* (the screen answers per direction, read at the start) combined with this repository's "one answer asked by every gate" for the *execution*. The decision moves into one pure function. The recognisers stay where they are, native ones included, and each begins only when the resolver names the action it carries. UIKit keeps its arena. We only make every contestant read the same verdict.

## Similar and neighbouring code: how today's pieces map

**Kept** stays as it is or almost. **Gate** means the piece stays but its begin decision now asks the resolver. **Absorbed** means it is removed and the table says it. **Adapter** means it stays unchanged in step 2 because only step-3 screens use it.

| Piece | How it decides today | Step 2 | Step 3 |
|---|---|---|---|
| `TabSwitchParticipant.tabSwitchExits` (`CN/TabSwitch.swift`; adopters `Maps/MapsViewController+TabSwitch.swift`, `Packages/Features/Chat/Sources/Chat/Inbox/MessagesInboxViewController.swift:942`, `Packages/Features/Profile/Sources/Profile/Views/ProfileViewController+TabSwitch.swift`) | A root lists the ends it can be left by. The shell treats a root with none as not taking part | **Absorbed.** The roots declare tables. The shell reads participation from them | — |
| `TabSwitchPull` (`CN/TabSwitch.swift`) | Forwards a pull to the shell if the exits contain the end | **Gate.** It stays the transport from a pager or the edge recogniser to the shell. Its check becomes "the resolver names `switchTab`" | — |
| `TabSwitching`, `TabNeighbours`, `TabSwitchTransition` (`CN/TabSwitch*.swift`, `Shell/ShellTabBarController+TabSwitch.swift`) | The shell owns the bar order and the motion | **Kept.** They are the shell container's answer and its executor | — |
| `PagerEndPullTarget` / `PagerEndPullTracker` (`DS/PagerEndPull.swift`) | The pager's own pan past an end feeds a target | **Kept.** DesignSystem stays unaware of the contract: the pager's pan carries the container's action | — |
| `TabSwitchEdgeRecognizer` (`CN/TabSwitchEdgeRecognizer.swift`, `Maps/Canvas/Mapbox/MapboxCanvas+TabExit.swift`) | An edge strip and an 8 pt start decide the exit | **Gate.** It executes an edge-slot action that no pan carries (the map's). Its strip goes to 28 pt, with the edge zoom's (Q2) | — |
| `SwipeStageArbiter` / `SwipeStageHosting` (`CN/SwipeStageArbiter.swift`; hosts: Snap feed, conversation thread) | Per screen, `swipeStage(for:at:)` picks a panel or a push | **Adapter**, unchanged. Both hosts are step-3 screens, and the side list has no equivalent until decision 2's button | **Absorbed** into the table. The arbiter stays as the executor of `openPanel` / `push` |
| `HorizontalDragClaiming` (`DS/HorizontalPagerView.swift:678`; Snap side list, `SnapCaptionLabel`, gone since #3276: `SnapFootSlide` owns the drag) | An ancestor in a state, or a view, holds horizontal drags; the pager yields | **Adapter**, unchanged | The side list's state becomes a runtime table change; the caption becomes content that owns its drag |
| `HorizontalDragOwning` (`DS/HorizontalPagerView.swift:690`) | A view that drags without scrolling declares it | **Kept for good.** It is how content says it *owns* a drag (see `SwipeContent`) | Kept |
| `SideDrawerDragClaiming` (`CN/SideDrawerDragClaiming.swift`; `Packages/Features/Notifications/Sources/Notifications/Views/NotificationsViewController+Select.swift:225`) | The drawer's screen claims a row's swipe; `closePan` refuses that touch | **Absorbed** into the general `SwipeContentClaiming`. `closePan`'s gate asks the resolver | — |
| Drawer `edgePan`, `OpenRegion`, `canOpenInteractively` (`CN/SideDrawerContainerViewController.swift:101-111, 177`; `Shell/NotificationsDrawer.swift:51, 63`) | Dead since #2821 (`openRegion = .none`) | **Removed**: decision 11 made a rule | — |
| `NativePopPolicy` (`CN/NativePopPolicy.swift`) | Pure: may UIKit's pop begin | **Kept.** It is the navigation container's input: is back available now | Kept |
| `NativePopGestureEnabler` (`Tr/NativePopGestureEnabler.swift`; in `Shell/` until #2843), `ContentPopDelegateProxy` (`CN/ContentPopDelegateProxy.swift`) | Hold the delegates of UIKit's edge pop and content pop | **Gate.** They begin when the resolver names `back`. The proxy's veto handling is unchanged | Installed on every stack (decision 3): the wallet sheet's first (`adoptBackPolicy(rootPlace:)`), so the enabler left App for a feature to reach it |
| `ContentPopGating` (`CN/ContentPopDelegateProxy.swift`; Profile, relationships, person lists, Snap) | A screen limits where the full-surface pop begins | **Adapter.** For a screen without a table it is read as the content input | **Absorbed.** Those screens declare tables and content claims. The full-screen post is the last to use it |
| `NativePopSubordination` / `CustomBackPopper` (`CN/NativePopSubordination.swift`) | UIKit's pops wait for our custom closes to fail | **Kept**: the one-popper-per-swipe guarantee. On an `.ownGesture` screen, `back` is carried by the custom popper | Kept |
| `StackArbiter` (`CN/StackArbiter.swift`) | Programmatic closes, one at a time. It owns no recogniser | **Kept**, outside the contract. The `back` and `close` actions end there | Kept |
| `DismissalArbiter` (`Tr/DismissalArbiter.swift`) | Which carrier performs a close (hero or card) | **Kept**, outside. It picks the carrier of a close the resolver granted | Kept |
| `VerticalPullClosing` (`Tr/InteractiveSlideDismissal.swift:1184`) | A plain-pushed post closes by a pull | Untouched | **Gate.** `beginPull` asks the resolver |
| `SnapVerticalDragRouter` (`Snap/SnapVerticalDragRouter.swift`) | Pager or dismissal for a downward drag | Untouched | **Absorbed.** Its `Situation` becomes the post's content input (is there a previous post?) against the container's close |
| `MapEdgeZoomArbitration` (`Maps/Canvas/Mapbox/EdgeZoom/MapEdgeZoomGesture.swift:77`) | Inside the map: the edge zoom against Mapbox's own gestures | **Kept.** It is the canvas's own content. Its strip goes to 28 pt with the tab exit (Q2) | Allowlisted by the guard |
| `PagedScreenDismissalPolicy.edgeZone` / `.trailingEdgeZone` (`DS/PagedScreenDismissalPolicy.swift:38, 53`) | The 28 pt and 44 pt strips | **Kept** as the one definition, which the contract reads: 28 pt for every strip (Q3) | Kept. 44 pt only for the full-screen post's right edge, its one declared exception (Q3) |

## Design

### Types (CoreNavigation, `SwipeContract.swift`)

```swift
/// Where a drag starts and which way it goes, in reading terms.
public enum SwipeSlot: CaseIterable, Sendable {
    case fromLeadingEdge   // → from the leading strip
    case fromTrailingEdge  // ← from the trailing strip
    case leftward, rightward, upward, downward   // from the interior
}

public enum SwipeAnswer {
    case action(SwipeAction)
    case passThrough            // the default: the next level takes it
    case block(reason: String)  // consumed, nothing below gets it; the reason shows in the overlay
}

public struct SwipeAction {
    public enum Kind: Equatable, Sendable {
        case back, close, switchTab(TabStep), page(Step), refresh
        case openPanel, closePanel, push   // step 3 (executor: SwipeStageArbiter)
    }
    public let kind: Kind
    public let equivalent: SwipeEquivalent   // required: no initializer without it
}

public enum SwipeEquivalent: Equatable, Sendable {
    case backButton, tabBar                 // UIKit's own
    case control(String)                    // a visible button or menu item, by its accessibility label
    case accessibilityAction(String)        // a VoiceOver custom action, by name
    case accessibilityEscape
}

public struct SwipeTable {                  // every slot `.passThrough` unless set
    public subscript(slot: SwipeSlot) -> SwipeAnswer { get set }
}

@MainActor public protocol SwipeDeclaring: AnyObject {
    /// Read when a drag begins: never cached, so a pager page, an edit mode or
    /// a flag changes it. Cheap: no layout. `origin` is in the screen's view,
    /// for a screen whose table differs by region (the thread's composer, step 3).
    func swipeTable(at origin: CGPoint) -> SwipeTable
}

@MainActor public protocol SwipeContentClaiming: AnyObject {
    /// The screen's own content that takes a drag a hit-test walk cannot see
    /// (a list row's native swipe actions). Replaces SideDrawerDragClaiming.
    func claimsSwipe(_ slot: SwipeSlot, at point: CGPoint, in space: UIView) -> Bool
}
```

- **Slots.** The epic lists ← and → from each edge and from the interior. ← from the leading edge and → from the trailing edge cannot be drawn: the finger leaves the glass at once ([`GESTURES.md` § Slots](../GESTURES.md#slots)). They fold into the interior slot of their direction, as does a vertical drag from an edge strip. `SwipeSlot.classify(origin:velocity:bounds:layoutDirection:)` is pure. It reads the strips from `PagedScreenDismissalPolicy`: 28 pt (`edgeZone`) for both, unless the screen declares the wider trailing strip (`trailingEdgeZone`, 44 pt), which only the full-screen post does, in step 3 (Q3). It mirrors right-to-left as `SwipeStageArbiter.direction` does. The top and bottom edges are the system's and have no slot.
- **An action names its equivalent.** `SwipeAction` cannot be built without one, and `SwipeEquivalent` has no `none` case: a gesture-only action does not compile. Content is not an action, so a carousel, a map pan or a scrub needs no equivalent (decision 7).
- **Runtime changes** are the table's own computed answer: Profile in select mode, Messages in search mode, the map pushed or at its root. `switchTab` on a screen is a request to the container. When the container's tab switch is unavailable (something presented, a switch under way, the screen not its stack's root), it reads as `passThrough`. Whether the switch can happen is read in one place, the shell's context.
- **Features never name another screen.** Kinds are verbs (`switchTab(.next)`, `back`, `refresh`). A `push` (step 3) carries a maker from the feature's own router, as `SwipeStage.push` does today.

### The resolver (CoreNavigation, `SwipeResolver.swift`, CoreGraphics only)

```swift
public enum SwipeResolver {
    public static func resolve(_ slot: SwipeSlot, content: SwipeContent,
                               screen: SwipeTable, context: SwipeContext) -> SwipeResolution
}
public enum SwipeContent { case none, scrolls, owns }   // under the finger, that way
public struct SwipeContext {                            // built by the container
    public var place: Place          // .tabRoot, .pushed, .presented, .drawer
    public var back: BackAnswer      // pushed: .available(.native | .own) or .held(reason), from NativePopPolicy + leaving
    public var tabSwitch: TabSwitchAnswer   // tab root: .unavailable, .available(hasNeighbour:)
    public var closesDownward: Bool  // presented, or full screen (an .ownGesture screen)
}
public struct SwipeResolution: Equatable { public var winner: Winner; public var level: Level }
// Winner: .content, .action(Kind), .block(reason), .rubberBand
// Level: .content, .fixedRule, .edgeSlot, .interiorSlot, .container, .rubberBand
```

The order, most specific first (the owner, Q1). The first level that answers `action` or `block` wins:

1. **The system.** It is not an input: UIKit's system gate runs before any recogniser of ours, there is no top or bottom slot, and no screen defers a system edge.
2. **Content that owns its drag** (`.owns`: a `HorizontalDragOwning` view, a slider, a crop surface, a row's swipe claimed through `SwipeContentClaiming`) → content.
3. **Fixed rule F1.** A pushed screen's `fromLeadingEdge` is `back`: UIKit's pop for `.nativeBack`, the screen's own close for `.ownGesture`. `.held` (mid-transition, `.controlsOnly`, a hidden back button) is a block. The screen's table is not read for this slot. A DEBUG check fails a table that sets it.
4. **The screen's edge slot**, when it says `action` or `block`.
5. **Content that scrolls that way** (`.scrolls`: a carousel, a shelf or a pager page with travel, a list not at its top) → content.
6. **The screen's interior slot.** An edge slot that passes through is read here as its direction's interior slot. That is the owner's rule.
7. **The container.**
   - Tab root: ← and → are `switchTab` when available and a tab stands that way. With no tab beside, nothing answers and the content's own rubber band shows (Q4).
   - Pushed: → is `back` (UIKit's full-surface pop, gated as today).
   - Presented or full screen: ↓ is `close`. This is fixed rule F2: the screen escapes it only with its own interior action (a previous post) or a `block` with a reason.
   - Drawer: ← and → are `close`.
8. **Nothing answered** → the rubber band.

Levels 2 and 5 split the epic's "content" level. That matches today: every edge that acts beats a scroller under the finger, which gives up its strip (`reservesLeadingEdge`, `EdgeYieldingScrollView`, `ShopShelfRowScrollView.keepsDrag`). Only a control that owns its drag keeps the edge. The owner took this order on 2026-12-11 (Q1).

The **content input** comes from one UIKit-side probe, `SwipeContent.probe(at:slot:in:)`. It is `HorizontalPagerScrollView`'s hit-test walk (`ownsHorizontalDrag`, `hasTravel`, `DS/HorizontalPagerView.swift:598-661`) made public in DesignSystem and extended to vertical travel, plus the screen's `SwipeContentClaiming`. There is one walk, used by the pager and the resolver alike ([ADR 0007](0007-one-implementation-per-concept.md)).

**Decided once, at the drag's start**, as `tabSwitchExits` and `SnapVerticalDragRouter` are today. One exception is kept on purpose. A pager's end-pull asks when the pager reaches its end, so a drag that pages to the first page and on past it reaches the tab beside in one movement. That is how `PagerEndPullTracker` behaves today.

### How native gestures fit: deferred to, never rebuilt

The resolver never drives a gesture. Every recogniser that carries an action **begins only when the resolution names that action**, and the means depends on whose recogniser it is.

| Recogniser | How the resolver reaches it |
|---|---|
| UIKit's edge pop and iOS 26 content pop | Through the delegates we already hold: `NativePopGestureEnabler` and `ContentPopDelegateProxy`. Their `gestureRecognizerShouldBegin` returns `winner == .action(.back)`. The proxy keeps forwarding everything else to UIKit's delegate (#1324, #1328). |
| Our pans: pager end-pull (`TabSwitchPull`), `TabSwitchEdgeRecognizer`, the drawer's `closePan`; in step 3 `SwipeStageArbiter`, the slide and hero grabs | Their own begin gate asks the resolver. Where they must beat a native recogniser, they do it from our side: `shouldBeRequiredToFailBy` (the drawer's `closePan` over its list), or `require(toFail:)` set on the other recogniser (the map's edge over Mapbox). This is how both work today. |
| Native recognisers whose delegate we must not take: a scroll view's pan, a table's swipe actions, Mapbox's, a sheet's dismissal | They are content (levels 2 and 5) or the container's close, and they win when ours decline. A `block` holds them off only through UIKit's own API: our scroll view subclasses' `gestureRecognizerShouldBegin` (`HorizontalPagerScrollView`), or, for a sheet, `isModalInPresentation` / `presentationControllerShouldDismiss` (step 3). |

### Layering

- **CoreNavigation** holds the contract: `SwipeContract.swift`, `SwipeResolver.swift` (pure) and the context builders. Every screen in step 2's scope already imports it (Maps, Chat, Profile, Settings, Notifications, HeroPage).
- **DesignSystem stays below.** Pagers carry content drags and the end-pull. They learn that an edge is held above them through the Bool or closure the screen sets (`reservesLeadingEdge`, as Profile's `applyTabRootEdges` does), never through the contract's types. The content probe lives there too.
- **Features declare** (`SwipeDeclaring`, `SwipeContentClaiming`) and never name another feature's screen ([ADR 0002](0002-package-layers-and-feature-interfaces.md)). **Neighbours come from the shell** (`TabNeighbours` over the bar's order), as in #2821.
- **Containers build the context.** The shell builds it for tab roots, the enabler for pushed screens, the drawer container when it is open. No trait and no shared instance is added. In DEBUG, `SwipeTrace` keeps the last resolution while step 3's overlay is on (`SwipeOverlay`, DebugTools).

### Step 2's tables

The tables below reproduce today's inventory cells (§§ 1–4, 6, 7). Empty means `passThrough`.

| Screen | → L-edge | ← T-edge | ← in | → in | ↑ in | ↓ in |
|---|---|---|---|---|---|---|
| Map | | `switchTab(.next)`, `.tabBar` | block "map canvas" | block "map canvas" | block "map canvas" | block "map canvas" |
| Messages | | | | | | `refresh`, VO "Refresh" (Q6, PR C) |
| Messages, searching | | | block "search covers the pager" | same | | |
| Profile (root or pushed) | | | | | | `refresh`, VO "Refresh" (Q6, PR C) |
| Profile, selecting | | | block "select mode" | same | | |
| Settings (guest root) | | | | | | |
| Settings (member, pushed) | (F1 back) | | | | | |
| Notifications list (drawer) | | | | | | `refresh`, VO "Refresh" (Q6, PR C) |

Guest Settings declares nothing: it joins the tab swipe, and the shell's `switchTab` answers its ← and → (Q5).

The containers answer the rest:
- The shell gives `switchTab` with `.tabBar` as its equivalent.
- The navigation stack gives `back` with `.backButton`.
- The open drawer gives `close` in both directions, with `.control("Close notifications")` and `.accessibilityEscape`. The rightward overshoot is the close drag's own rubber band, as today.
- Every interior block above is already "nothing" today. The map's canvas gestures stay Mapbox's and the map's own content.

## Alternatives considered

- **Do nothing.** Each new screen keeps settling precedence pairwise, and the 24 inconsistencies stay.
- **One master recogniser per screen that owns every drag and forwards it** (Telegram's shape). Rejected: it would have to replace UIKit's pops and the sheet's dismissal, which [ADR 0005](0005-native-chrome-belongs-to-uikit.md) and the owner (2026-11-05) forbid. It would also put our latency in front of scroll views.
- **Priorities as numbers on recognisers** (an arena with weights). Rejected: precedence would still be set at each meeting point, which is the problem.
- **The contract in DesignSystem, beside `StackScreen`**, so the pagers could read it. Rejected: every declaring screen already sees CoreNavigation, and the pagers need only a Bool.
- **The epic's order taken literally** (all content before the edge slot). Rejected (the owner, Q1): carousels and shelves at the left edge of a pushed screen would take back's strip.

## Risks and measurements

- **Executors asking at different moments could disagree.** Each one asks only for its own slot and action. The inputs are read at that moment, and tables are pure computed values. DEBUG logs each resolution (`-swipe-trace`, declared as a `LaunchArgument`), and step 3's overlay shows it.
- **No behaviour change has to be shown without injected touches**: the simulator does not accept them (`NativePopPolicy`'s header). So:
  - every old gate that becomes a resolver call gets an old-against-new sweep test (below);
  - the owner checks on device (#2842's done-when).
- **Cost at touch-down.** The resolver is a few comparisons. The probe is the hit-test walk the pager already does. A table must not lay out. Instruments' hitches on a tab swipe before and after, on device, in the PR.
- **UIKit's private veto** (#1328): unchanged. The proxy and its CI test stay as they are.
- **File sizes.** Removing the drawer's edge pan shrinks `CN/SideDrawerContainerViewController.swift` (883 lines). The new files stay small. The FileSizeGuard baseline is checked before the push.
- **Xcode 26** builds CI. The contract uses no Swift that only 27 accepts.

## Plan

### Pull requests (one commit per piece, based on `develop`)

1. **A: contract and resolver.** CoreNavigation only: the types, the resolver, the slot classifier, the content probe made public in DesignSystem, and the tests. Nothing adopts it yet. Lanes: CoreNavigation, DesignSystem's closure, RepoGuards.
2. **B: adoption (the riskiest piece, alone).** In order:
   - the shell's context and `TabSwitchPull`'s gate;
   - the map, Messages, Profile and Settings tables;
   - `TabSwitchParticipant` removed;
   - the enabler and proxy gates;
   - the drawer's `closePan` gate;
   - `SideDrawerDragClaiming` becomes `SwipeContentClaiming`;
   - the dead edge pan is removed;
   - the drawer's stack gets the enabler (decision 3; nothing is pushed there today, so nothing visible);
   - the map's exit and the edge zoom at 28 pt together (decision 1, Q2);
   - past the last tab, the content's own rubber band instead of the screen alone on black (Q4);
   - guest Settings joins the tab swipe (Q5).

   Packages: CoreNavigation, Maps, Chat, Profile, Settings, Notifications, App. Debug app build locally. CI runs the selected lanes.
3. **C: equivalents on step 2's screens** (Q6, its own small pull request): VO "Refresh" on Messages, Profile and the notifications list, and VO "Zoom" on the map without the edge zoom's gesture (decisions 7, 8).

### Tests (Swift Testing, `Packages/Core/CoreNavigation/Tests/CoreNavigationTests/SwipeResolverTests.swift`, pure, no window)

- **Every level wins when those above are silent:**
  - owning content;
  - F1;
  - an edge action;
  - scrolling content;
  - an interior action;
  - each container (tab root, pushed, presented, drawer);
  - the rubber band.
- **The owner's rule:**
  - edge `passThrough` → interior action;
  - edge and interior `passThrough` → container;
  - edge `passThrough` with scrolling content → content.
- **`block`:**
  - an edge block over an interior action;
  - an interior block over an available tab switch;
  - a block over a presented ↓.
- **Fixed rules:**
  - F1 beats a table's edge entry and scrolling content, and loses only to owning content;
  - `.held` → block;
  - F2: presented ↓ with `passThrough` → close; with block → block; with scrolling content → content.
- **Equivalence:**
  - every container action carries its equivalent;
  - table validation rejects `openPanel` on a horizontal slot of a tab root (decision 11) and any entry on a pushed screen's leading edge.
- **Slots:**
  - the 28 pt and 44 pt strips;
  - right-to-left mirroring;
  - vertical from an edge → interior;
  - ← from the leading edge → interior.
- **No behaviour change (old against new):**
  - a sweep of `NativePopPolicy`'s inputs, where the enabler's old answer equals the resolver's;
  - each step-2 root (Messages, Profile root, pushed and selecting, map root and pushed), where the old `tabSwitchExits` equals the ends the table now lets the container take; guest Settings (Q5) and the ends with no tab beside (Q4) are the owner's two changes, tested as such;
  - the shell's tab switch available and unavailable.
- **Kept suites stay green:**
  - `TabSwitchTests`, `SideDrawerContainerTests` (the edge-pan cases go with the edge pan);
  - `NativePopPolicyTests`, `ContentPopDelegateProxyTests`, `PagerGestureYieldingTests`;
  - `InboxTabSwitchExitsTests` and `ProfileTabSwitchExitsTests`, rewritten against the tables.
- **Device check (the owner):** back, the tab swipe at both ends, the drawer opening and closing, the map's edge, a carousel inside a tab root.

### The owner's 11 decisions: step 2 or step 3

| # | Decision | Lands |
|---|---|---|
| 1 | The map's tab exit as its edge slot, 28 pt | **Step 2** (B), with the edge zoom's strip (Q2) |
| 2 | ← opens the side list on every media post, with a button | Step 3 |
| 3 | One back policy on every stack | **Step 2**: F1 in the resolver, and the drawer's stack joins. **Step 3**: the upload stack, the sheet stacks, a Shop over a full-screen presentation |
| 4 | Upload editor and finalisation: → in at the first item is back | Step 3 |
| 5 | A route-opened post closes on ↓ (first post) and ↑ (last post) | Step 3 |
| 6 | ↓ on a picker holding a selection asks first | Step 3 |
| 7 | Equivalents for screen actions, not for content | **Step 2**: the types enforce it (A), and the map's zoom gets VO "Zoom" without its flag (C, Q6). **Step 3**: next and previous post, the side list |
| 8 | VO "Refresh" on refreshable screens | **Step 2**: Messages, Profile, notifications (C, Q6). **Step 3**: the place page, person lists, relationships, group info |
| 9 | A hero-opened text page with no landing falls back to the slide close | Step 3 |
| 10 | The composer bar's vertical swipe passes through where it has nothing to page | Step 3 |
| 11 | The drawer opens by the bell only, as a rule | **Step 2**: the edge pan is removed, and table validation enforces it |

## Decisions needed

The owner answered all six on 2026-12-11, in the working session: "tout reco", every recommendation taken (#2842). Each answer follows its question, and § Design, § Plan and the tests above apply it.

1. **Edges before scrolling content (Q1).** The epic's order puts the content under the finger before the screen's edge slot. Today, every edge that does something beats a scroller under it:
   - a pushed screen's back from the left edge beats a carousel, a shelf or a pager, which give up their 28 pt strip;
   - the full-screen post's right edge opens the side list over a carousel;
   - the map's right edge beats the map.

   Only controls that drag (a crop surface, a slider, the upload editor's band) keep the edge. *Recommend:* write the order as system → content that owns its drag → the screen's edge slot → content that scrolls → interior slot → container → rubber band. This keeps today's behaviour. *Alternative:* the epic's order as written, where a carousel at the left edge of a pushed screen would take the back swipe.

   **The owner, 2026-12-11: recommendation taken.** The order is system → content that owns its drag → F1 (a pushed screen's leading edge is back) → the edge slot → content that scrolls → the interior slot → the container → the rubber band, as § The resolver writes it.
2. **One strip on the map (Q2).** Decision 1 widens the map's tab exit from 22 to 28 pt. That strip is shared with the edge zoom (then a DEBUG flag; the map's own since #2944), and the first 8 pt of movement decide between them: leftward switches tab, vertical zooms. *Recommend:* both move to 28 pt together. Otherwise, between 22 and 28 pt a leftward drag switches tab but a vertical one pans the map instead of zooming. *Alternative:* only the exit widens.

   **The owner, 2026-12-11: recommendation taken.** The map's tab exit and its edge zoom share one 28 pt strip.
3. **The full-screen post's 44 pt right edge (Q3).** Decision 1 says one edge width, 28 pt. On 2026-10-22 you widened the full-screen post's right strip to 44 pt because your thumb landed past 28 ("44 again"). *Recommend:* 28 pt everywhere, with the post's right edge as the one declared exception at 44 pt, since its trailing column is the edge there. It is settled in step 3 with the post. *Alternatives:* (a) 28 pt there too; (b) 44 pt for every right-edge strip, the map's exit included.

   **The owner, 2026-12-11: recommendation taken.** Every strip is 28 pt. The full-screen post's right edge stays at 44 pt, declared as the one exception, and is settled with the post in step 3.
4. **Past the last tab (Q4).** With the tab swipe, a swipe past Profile's last tab, or a guest's swipe from the map's right edge, slides the whole screen alone on black and springs back. Past any other end, the content's own rubber band shows. *Recommend:* when no tab stands beside, nothing answers and the content's own rubber band shows, as everywhere else (inventory inconsistency 8). The black stage then appears only when a tab really comes in. It lands in step 2 with the shell. *Alternative:* keep the band on black.

   **The owner, 2026-12-11: recommendation taken.** With no tab beside, nothing answers and the content's own rubber band shows. It lands in step 2 (PR B).
5. **Guest Settings and the tab swipe (Q5).** A guest's bar is Map · Settings. Settings takes no part today: from the map's right edge a guest gets the band on black, and on Settings a sideways swipe does nothing. The grammar says a tab root's ← and → reach the next and previous tab. *Recommend:* Settings joins. The map's right edge goes to Settings, and a rightward swipe anywhere on Settings goes back to the map, in step 2. *Alternative:* keep it out, declared as a block with that reason.

   **The owner, 2026-12-11: recommendation taken.** Guest Settings joins the tab swipe in step 2 (PR B): the map's right edge reaches Settings, and → on Settings reaches the map.
6. **Step 2's equivalents (Q6).** Decisions 7 and 8 give every screen action a way without the gesture. On step 2's screens that means:
   - VoiceOver "Refresh" on Messages' pages, the Profile tab and the notifications list;
   - VoiceOver "Zoom" on the map without the edge zoom's gesture.

   *Recommend:* land them in step 2, in their own small pull request (C), so the tables declared in step 2 are complete. *Alternative:* in step 2, treat pull-to-refresh as content (no equivalent needed yet) and move every equivalent to step 3.

   **The owner, 2026-12-11: recommendation taken.** VoiceOver "Refresh" on Messages, Profile and the notifications list, and "Zoom" on the map without the edge zoom's gesture, land in step 2, in their own small pull request (C).
