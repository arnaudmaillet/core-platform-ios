# #2655: the full-screen post's bars dark from the first frame

All captures: iPhone 18 Pro simulator (iOS 27.2), light appearance, 60 fps
`simctl recordVideo`, `-mock-auto-login -idle-calm-off` plus the arguments
below. Each strip is the top bar, 60 frames a second, read left to right and
top to bottom. The first row of an `after` strip is the screen before the tap.

## The mechanism

The page lends its style to the navigation bar and the toolbar at
`viewWillAppear` (`SnapChromeThemeLender`). An override reaches a view's
subtree only at that view's next layout pass. During a present, the bar is
not laid out until its own item transition begins. A DEBUG trace sampled every
frame of a map present (classic layout). It logged the bar's trait and the
trait of each glass view in the bar:

```
   0 ms  willMove      bar trait L, override u    glass L L   (the map's [🔔] [+ 🔍])
  10 ms  willAppear    bar trait L, override D    glass L L   <- lent here
  78 ms  isAppearing   bar trait L, override D    glass L L
 487 ms                bar trait D                glass D D   <- the bar's next layout
 524 ms                                           toolbar glass hosted, D D D
 897 ms  didAppear
```

So for 0.3–0.6 s (it varies by run) the map's `[🔔] [+ 🔍]` stayed light over
the flying card, and ‹ and the likes platter morphed out of them light.
Setting the window's style dark made the glass dark from the first frame,
which proved the trait was the cause. It also turned the whole map dark, so
it is not a fix.

## The fix

`updateTraitsIfNeeded()` on the navigation bar, the toolbar and the toolbar's
glass container, right after the override. With it the trace reads
`glass D D` from `willAppear` + 2 ms.

## Evidence

The `*-classic-*` captures show the classic layout, which went with #2946, its
flag `-snap-layout-classic` with it.

| File | Path | Arguments |
|---|---|---|
| `before-map-classic-top.jpg` | map → post, classic: light `[🔔]` and an empty light platter for ~16 frames, then ‹ and 248 morph in from light | `-select-tab 0 -maps-open-post post-new-01 -snap-layout-classic` |
| `after-map-classic-top.jpg` | the same: the map's items turn dark on the push's first frame and morph dark into ‹ and 248 | same |
| `before-map-new-top.jpg` / `after-map-new-top.jpg` | the same on the default layout (‹ alone) | `-select-tab 0 -maps-open-post post-new-01` |
| `after-tile-classic-top.jpg` / `after-tile-new-top.jpg` | a place page's grid tile → post: the place page's ‹ and 248 turn dark on the push's first frame | `-select-tab 0 -maps-open-first-cluster -maps-open-place -maps-mock-semantic-clusters -maps-wide-region -maps-place-open-tile 0` (+ `-snap-layout-classic`) |
| `after-map-classic-pop-top.jpg` | the pop back to the map (`-auto-pop 9`): ‹ and 248 morph into the map's items, which are light once they land. There is no dark-to-light jump after the landing. The hand-back is unchanged. | map classic + `-auto-pop 9` |
| `remaining-cold-new-tabbar.jpg` | a cold open: the light pill at the bottom, over the black loading page, is the **presenter's tab bar** leaving (see below). It is unchanged. | `-open-post post-0004` |

**A side effect you can see:** the map's (or the place page's) own bar items
turn dark on the push's first frame, over the light map, while the card is
still small. They are the items the post's ‹ morphs out of, and the morph is
dark from end to end.

## Left open: the tab bar leaving on a cold open

On `-open-post`, a light empty pill (luma ~130 over black) stands at the
bottom for ~0.6 s on every layout, the new one included. **It is the
presenter's tab bar** under `_UITabContainerView`: hiding that view for
150 ms in a DEBUG run removed the pill (luma 0). `UITabBar` itself is
`isHidden` 0.1 s into the push. The pill is UIKit's leaving tab bar, not a
bar of the post's. Nothing below changed a frame (luma ~130 in every run):

- the tab bar lent `.dark` with `updateTraitsIfNeeded()`, at `viewWillAppear`
  and also earlier at `willMove(toParent:)`, before the hide;
- the same plus `layoutIfNeeded()`;
- `_UITabContainerView` (the tab bar's top ancestor) lent `.dark`;
- the floating bar container lent `.dark` with its traits pushed (it turned
  `D` in the trace and changed nothing on screen).

On the map's zoom the same pill fades over the light map in ~4 frames,
before the card reaches it.

**Recommendation:** treat it as UIKit's tab bar choreography, not as the
post's chrome. If the owner wants it gone on a cold open, the lever is how
that path hides the bar (when, and whether animated), in the opening's code.
That is a separate decision under "leave native latency to UIKit".
