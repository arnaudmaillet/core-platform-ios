# #2651 — the full-screen media post's layout (the default)

> **Superseded at the bottom (#3060, 2026-12-21):** the footer's emote strip, its fold and `-snap-emote-strip-offset` are gone. The page's bottom is the comment row (#3056) and ♥ ☆ ↗ stand on the author line (#3044). The captures below record #2651's footer as it was.

The owner validated this layout on the device on 2026-12-02, and it is the
full-screen MEDIA post's page by default. The classic screen stays behind
`-snap-layout-classic` (DEBUG, the dashboard's "Snap: classic layout").
Text posts keep their classic page. `-snap-layout-v2` (#2407) is gone, and so
are the earlier variants of this layout (the danmaku footer, the raw
"Add a comment…" footer, layout 2).

```
  TOP     [‹] alone
  COLUMN  (☆/↗) one bubble, then ◉ (the post's sound)
  PAGE    (◉) name (Follow) over the caption; the page strip edge to edge
  FOOTER  [( 💬 Add a comment… )][❤️ 😆 🔥 👏 …]   counts under the emotes
          slid: [(💬)][🔥 👏 😊 …]                  the field a 40 pt circle
```

## Evidence

All captures come from the simulators (iOS 27.2): the iPhone 18 Pro
(`pro-*`) and a temporary iPhone 17 Pro Max (`max-*`, deleted afterwards).
Every launch uses `-mock-auto-login -idle-calm-off` plus the arguments
listed. `-snap-emote-strip-offset <pt>` (DEBUG) slides the footer's strip
that far on every page, for the mid-collapse and collapsed shots.

| File | What | Arguments |
|---|---|---|
| `*-rest-light.jpg` | the page over a light picture: the author line, the column, the field at rest, the emotes and their counts | `-open-post post-0004` |
| `*-rest-dark.jpg` | the same over a dark picture | `-open-post post-0012` |
| `*-mid.jpg` | slid 70 pt: the field narrowed by 70 pt, the words fading, the emotes passing behind it | `… -snap-emote-strip-offset 70` |
| `*-collapsed.jpg` | slid past the collapse: the field a circle holding 💬, sticky at the caption's edge | `… -snap-emote-strip-offset 220` |
| `*-strip-end.jpg` | the strip's end: the zero-count emotes, with no count | `-open-post post-0012 -snap-emote-strip-offset 4000` |
| `*-footer-zoom.jpg` | the footer at rest, mid-collapse and collapsed, stacked | (crops of the three above) |
| `pro-column-zoom.jpg` | the column and the author line | (crop of `pro-rest-light`) |
| `present-map-60fps-*.jpg` | a map present at 60 fps, from mid-flight to the landing: the footer is in the card throughout and does not move at the landing | `-select-tab 0 -maps-open-post post-new-01` |
| `side-list-reveal-60fps-pro.jpg` | the side list springing open: at rest, then the card with the band and the footer already gone and the strip back to its 16 pt insets. The simulator's recorder drew the spring's first frames only in part, so those are left out; `SnapLayoutsTests.theFootFadesWithTheSideListsReveal` holds the mapping frame by frame | `-open-post post-0004 -snap-side-list-open` |
| `pro-classic.jpg` | the classic screen under its flag | `-open-post post-0004 -snap-layout-classic` |

## Measured traps (kept in the code's comments)

- **Bar placement**: a custom view a bar hosts is placed by the bar (x 0,
  then 25, 27 and 33 pt in through a map present, scaled with the card),
  so the footer is the page's own view (`SnapPageFooter`). See
  `dev/BAR_CONTRACT.md`.
- **Safe area**: a hidden toolbar (or one with no items) takes its height
  out of the page's safe area. #2651 kept one invisible 1 pt item in the
  bar; since #2667 the bar is hidden over a media page, so a profile popped
  off it takes its bar with it, and the page holds the zone itself
  (`SnapToolbarZone`, 52 pt measured on iOS 27.2).
- **Flight**: the replica goes through the same `applyColumnLayout` as the
  page, so the strip is identical and at rest, and nothing moves at the
  landing.
- **Momentum catch**: a touch on the moving strip must begin its pan
  whatever the direction, and no emote may see it
  (`SnapFooterEmoteStrip.panBegins`, `touchTarget`).
- **Dark from the first frame**: a page not known yet is a media page
  (`arrivalHasMedia`).
