# The inbox's search field on the first render (#2604)

The Messages inbox's stacked `UISearchController` field could start collapsed: it showed only after the list was scrolled. This folder holds the evidence for the cause and the fix. Captures were made on the iPhone 18 Pro simulator (iOS 27.2) with `-mock-auto-login`. The films stay out of git; the strips below are cut from them.

## The cause: UIKit's default, reached through a timing

With `hidesSearchBarWhenScrolling = true` and no large title, **UIKit starts the stacked field collapsed whenever it already tracks the list at the navigation bar's first layout.**

On `develop` the field rested open only by luck of timing:
- The pager names its page's list (`onActiveScrollViewChanged` → `setContentScrollView(_:for: .top)`) from its own first layout.
- That comes after the bar's first layout, so UIKit lays the field out open. When the list is tracked a moment later, UIKit adopts the open state (offset −170, inset 170).
- See `logs/app-trace-develop.txt`: `tracked=nil` at the first `willLayout`/`didLayout`, the field already 54 pt tall, then `publish`.

Two cases start collapsed (field 0 pt, list inset 116, the bar without the field). Both were measured in a hosted window (`logs/experiments.txt`, source in `logs/experiments.swift.txt`):
- **`offWindowPreload`:** the navigation stack is laid out before it goes on screen, as a tab's can be. The pager names the list during that first, off-screen layout.
- **`trackedEarly`:** `setContentScrollView` is called before the first layout. This is the issue's first remedy, "track the page's scroll view before the first layout", and it is what makes the field collapse. That rules it out.

The simulator's plain paths open the field on `develop` as well, so they don't show the bug: launch onto Messages (`-select-tab 1`), a first tap on the Messages tab (a real tap, or `-switch-tab 1`). The owner's device reaches the collapsed case. The exact path there is not known. An off-screen layout of the Messages stack is one that reproduces it, in the app as well as in tests (`preloaded-stack.jpg`).

Ruled out in the hosted window: a list that is hidden at the first layout (the skeleton), and a list that is empty then filled. Both stay open.

## The fix: the issue's second remedy

- `hidesSearchBarWhenScrolling` is **false until the first `viewDidAppear`**, then true for the screen's life (`MessagesInboxViewController.letSearchFieldCollapse`).
- The bar always lays the field out open, and it collapses on scroll as before.
- The switch runs without animation, after a `layoutIfNeeded` on the stack. This covers a first appearance that comes before the first layout (a window shown with the stack as its root).
- Measured: the switch changes neither the bar's height nor the list's offset. The first row stays at y = 170 before and after (`logs/experiments.txt`, run 2, `flip*`).
- The pager's hand-over is unchanged.
- The comment at `configureSearchAffordance` explains why the field opens.

## Strips

Each strip is a row of frames from the film. In a two-row strip, **the top row is `develop` and the bottom row is the fix.**

| File | What it shows |
|---|---|
| `preloaded-stack.jpg` | The Messages stack laid out off screen at launch, then shown (`-switch-tab 1`, with a temporary DEBUG hook that is not committed). On `develop`, the field is collapsed from the first frame and stays so. With the fix, it is open from the first frame. |
| `launch-onto-messages.jpg` | `-select-tab 1`, the first frames of the inbox. Open in both rows: the simulator doesn't reproduce the bug on this path. |
| `first-tab-tap.jpg` | A real tap on the Messages tab after launch. Open in both rows, from the first frame. |
| `scroll-collapse.jpg` | A drag up the list: the field collapses into the bar, the same in both rows. |
| `return-to-top.jpg` | (Fix.) Back on Chats with the field collapsed, a drag down: the field comes back at the top. |
| `page-switch-collapsed.jpg` | Chats scrolled with the field collapsed, then a tap on Requests, at 15 fps. The page changes at once, the field stays collapsed, and there is no flicker. The same in both rows. |
| `page-switch-open.jpg` | (Fix.) Chats at its top with the field open, then a tap on Requests, at 15 fps. The field stays open and doesn't flicker. |
| `pull-to-refresh.jpg` | (Fix.) A pull at the top drags the field and the list down and holds them, then they settle back. The loader is not legible at this scale. |

Slow animations were not used: the simulator's toggle lives in Simulator.app's menu. The page switches were sampled at 15 fps instead. The switch is the pager's instant page change, so it is one frame either way.

## What is unchanged, and not what the issue expects

The issue describes these two as today's behaviour. On `develop` they work differently, and the fix doesn't change them (filmed on both builds):
- **A page switch carries the field's state.** From a collapsed field, Requests opens with the field collapsed even though its list is at its top. A page at its top doesn't show the field by itself. *This became the owner's shared field, below.*
- **A tap on the Messages tab scrolls the list to its first row, but the field stays collapsed.** `scrollToTopForTabReselect` scrolls to `-adjustedContentInset.top`, and a programmatic scroll never reveals the field (`logs/experiments.txt`, `backToTop`). A drag back to the top does reveal it.

Either one needed its own change. The page switch has one now (below): the field is shared by the pages. The tab re-tap is still as it was.

Also verified: back from a conversation, and leaving the tab and coming back, the list's position and the field's state are unchanged.

## Tests

`Packages/Features/Chat/Tests/ChatTests/InboxSearchFirstRenderTests.swift` hosts the inbox in a window, laid out on screen or `preloaded` off screen first. The first render comes between `viewWillAppear` and `viewDidAppear`, as in the app.
- `theFieldIsOpenUnderTheBarAtTheFirstRender`: the field is at least 36 pt tall, below the bar's items and inside the bar, and the first row starts under it.
- `nothingMovesWhenTheInboxAppears`: the first row and the field have the same frame before and after `viewDidAppear`, and the switch is on.
- `theFieldStillCollapsesAsTheListScrolls`: the field collapses on scroll, and a return leaves both the list and the field where they were.

Without the fix, the `preloaded` cases fail (`logs/tests-without-fix.txt`). With it, they pass (`logs/tests-with-fix.txt`). `InboxSystemSearchTests` now expects the switch off until the first appearance.

## Page switches (the second piece): one field for every page

**The owner's decision (device check of PR #2662, 2026-12-02):** the field is shared by the pages. If it is open on one page, it stays open on all of them; if it is collapsed, it stays collapsed. A page switch never changes the bar's height: only the pages slide. Scrolling a page collapses or reopens the field as before, and that state then holds for every page. This replaces the done-when's "the field follows the page in front".

### The jump on the owner's device

The first version opened the field over a page at its top. In the owner's film (iPhone 17 Pro Max, `v1`), the tap onto Requests at its top switches in one frame, field open. The owner then swipes back to Chats, which was scrolled. When the swipe lands, the pager hands Chats' list to UIKit, and UIKit collapses the field by itself: the bar shrinks by the field's height and the list moves with it, at the very end of the switch. That is UIKit's per-page decision, which the shared field has to neutralise.

### What UIKit does at the hand-over

The pager hands the tracked list over at each switch (`onActiveScrollViewChanged` → `setContentScrollView(_:for: .top)`). It was measured in a hosted window on `develop` (`logs/page-switch-experiments.txt`, source in `logs/page-switch-experiments.swift.txt`):
- **Open field, scrolled page:** UIKit collapses the field in the layout pass after the hand-over (`e3 switch→requests`: 54 pt right after the switch, 0 pt after the layout). It does it again whenever `hidesSearchBarWhenScrolling` turns on over that list: releasing a hold right after the hand-over collapsed it the same way (first try of the shared model, 2026-12-02).
- **Open field, page at its top:** UIKit keeps it open.
- **Collapsed field, any page:** UIKit keeps it collapsed. A page at its top rests at its collapsed top (offset −116, inset 116), its first row under the bar.
- Every page is inset by the bar, so the pages sit right under the current state without any help. A page at its top stays at its top as the inset changes, and a scrolled page keeps its distance from its top (`e1 hold laidOut`: Chats 284 → 230 as the inset grows 116 → 170).

### The fix

`MessagesInboxViewController.handOverTrackedList` runs at each hand-over:
- **Collapsed field:** nothing to do.
- **Open field, page at its top:** the collapse is held off across the hand-over, then released once the bar has laid the field out (`letSearchFieldCollapse`). UIKit keeps the field open.
- **Open field, scrolled page:** the hold lasts until that page next scrolls (`holdSearchFieldOpen(over:)`, which watches the page's `contentOffset`). A scroll down releases it, and the field collapses as on any scroll, with UIKit's bar duration. A scroll that reaches the top releases it too, and the field stays open. A scroll up that stops short of the top keeps it held. A return (another tab, a conversation) keeps the hold.
- The first render and the returns (#2640) are unchanged: before the first appearance the hand-over does nothing, and `letSearchFieldCollapse` never releases a hold that waits for a scroll.

### Tests

`Packages/Features/Chat/Tests/ChatTests/InboxSearchPageSwitchTests.swift` taps the selector (`debugSimulateTap`). It reads the frame the switch lays out, then the settled state, and expects the same bar, field and top row in both:
- `anOpenFieldStaysOpenOverAPageAtItsTop`: open, Requests' first row right under the field, and Requests' first scroll collapses it.
- `anOpenFieldStaysOpenOverAScrolledPage`: the switch UIKit collapsed on its own. The field stays open, Requests keeps its place, and its next scroll collapses the field.
- `aCollapsedFieldStaysCollapsed`: onto a page at its top (first row under the bar) and back onto the scrolled page (in its place).
- `anOpenFieldOverAScrolledPageComesBackOpen`: the hold survives another tab and back.
- `aTravellingPageChangeKeepsTheField`: an animated page change (as a swipe lands) never dips the field.

With the fix, these pass, and so do the first-render and return suites (`logs/tests-page-switch-with-fix.txt`). A film of the shared field is for the owner's next device check.

## Logs

- `logs/app-trace-develop.txt`: the app's trace on `develop` (a temporary DEBUG instrumentation, `logs/instrumentation.diff`, removed). `nan` stands for no list.
- `logs/experiments.txt`: the hosted-window experiments.
- `logs/preload-hack.txt`: the temporary hook's line, which proves the off-screen layout ran in both films.
- `logs/tests-*.txt`, `logs/builds.txt`: test runs and builds (app Debug and Release for the simulator, Chat tests).
- `logs/page-switch-experiments.txt`: the hosted-window measurements of the page switch on `develop`.
- `logs/tests-page-switch-with-fix.txt`: the page-switch test run.
