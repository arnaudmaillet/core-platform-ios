# Profile → media post: the toolbar leaves with the pop (#2667)

iOS 27.2 simulator, iPhone 18 Pro (402 × 874 pt), 2026-12-02. Recorded with
`simctl io recordVideo`, read at 60 fps (some strips at 20 or 30 fps for a
longer span), the bottom of the screen only. Path: `-open-post post-0012`, a
tap on the author line's name pushes the profile (Rosa Iglesias, not
followed: `[Follow][💬][QR]`; the owner filmed a followed one,
`[🔔][Message][QR]`, the same bar). "Before" is `develop` 3d0d6ac85.

## Before

| Strip | What it shows |
|---|---|
| `before-swipe-60fps.jpg` | Back swipe: the profile's `[Requested][💬][QR]` stays drawn over the post for the whole swipe, fixed to the screen; at the end the word drops in one frame and the glyphs shrink away. The owner's recording. |
| `before-back-60fps.jpg` | ‹: the items go in one frame as the pop starts. |
| `before-cancel-20fps.jpg` | A swipe let go: the bar never moves. |
| `before-text-swipe-20fps.jpg` | Profile → text post: the bar stays and UIKit morphs the items into the page's at the end. |

Cause, measured: the media page's toolbar held #2651's invisible 1 pt item,
so the profile's `hide(leaving:)` saw a page with items and kept the bar up;
UIKit only swaps a kept bar's items when the pop completes.

## After

| Strip | What it shows |
|---|---|
| `after-back-60fps.jpg` | ‹: the bar fades out over the pop's first ~6 frames, the word with the glyphs. The post's footer does not move. |
| `after-swipe-60fps.jpg` | Back swipe: the bar fades out as the swipe begins, over the profile, never over the post. |
| `after-cancel-30fps.jpg` | A swipe let go (a flick back from 40 %): the bar fades out, then fades back in while the profile slides back; the same items. |
| `after-text-swipe-20fps.jpg` | Profile → text post: unchanged. |
| `after-map-open-30fps.jpg` | Map pin → media post (zoom present): no bar, the footer lands where it rests, no step. |

## The safe area

`-dock-trace` prints the page's bottom inset (`[zone]`):

- `develop`, a media page (the spacer bar up): 34 → **86** pt once the bar's
  inset lands, a pass after the page's first layout. A text page's bar gives
  the same 86: the bar's height, not its items'.
- After, a media page: `provided=34 extra 0 → 52`, `safeB=86` from the first
  pass, and it stays 86 through the profile's push and pop (no callback
  fires: the page under a push keeps its insets).
- After, a text page opened cold (a media page until it settles): the zone
  is held until the bar's inset arrives, so the page never reads 34.

#2651's "~49 pt" was read off a screenshot; the trace says 52.
