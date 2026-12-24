# #2668 part 1 evidence: the edge zoom

A one-thumb zoom along either edge of the Mapbox map (`-map-engine-mapbox`), first behind a DEBUG flag and the map's
own, in Debug and Release, since #2944. The owner validated part 1 on the device on 2026-12-02.

**Since #2941** the gesture below is stricter: the right edge only (the left never zooms), a start within 16 pt of the
screen's edge, its first 12 pt within 20° of vertical; anything else steps, scrubs or pans. The one-handed quick zoom
(a double tap held, then slid: up in, down out, about the tap) shares the scale and the ruler. `GESTURES.md` § Map has
the current rules.

## What ships

- **The gesture**: a 22 pt strip on each edge, between the top bar's items and the bottom chrome (the "See posts around you" card and
  the filter pills). It begins when the first 8 pt are more vertical than horizontal; a horizontal start pans the map,
  a lift under 8 pt is a tap. The left strip is off on a pushed map (the back swipe's). Pinch and the edge zoom never
  run together: the first to start wins.
- **The relative model ("comme Snapchat")**: zoom = zoom at touch-down + (y0 − y) / 40 pt — one level per 40 pt from
  any grab height, up zooms in. Nothing jumps at touch-down. The zoom is applied about the centre of the visible map.
- **The infinite tape, frozen at the bounds**: ticks every half level, 40 pt apart, longer at the named stops, laid at
  touch-down with the zoom's tick under the thumb and still on screen for the whole grab; the thumb slides along it.
  It runs on past the camera's bounds with the same ticks (named stops there are plain ticks), so it never shows an
  end. At a bound (Mapbox's `cameraBounds`, maxZoom lowered by the depth ceiling of #1907) the zoom stops, the tape
  does not move, the firm haptic plays once, and the thumb's first move back zooms again (no dead zone). Only a ±120 pt
  window around the thumb shows; the magnifier is centred on the thumb.
- **The label**: the level's name in a `UIGlassEffect` capsule beside the thumb, 56 pt inboard.
- **Release**: a 0.25 s glide carrying a flick (at most 1.5 levels); a lift without speed leaves the zoom where it is.
  The tape leaves 0.6 s later.
- **Haptics**: `Haptic.tick` on each named stop crossed, `Haptic.boundary` once at either bound.
- **VoiceOver**: one adjustable "Zoom" element; a swipe zooms one level; the value is the level's name.
- **The hint**: one ~2 s glow along the right edge, once ever — after the viewer's third pinch to zoom since #2940 (no longer at the first run, which teaches the step alone).

### The named stops (Mapbox zoom)

| Stop | Zoom |
|---|---|
| World | 1.5 |
| Country | 4.5 |
| Region | 7 |
| City | 10.5 |
| Neighbourhood | 13.5 |
| Street | 16.5 |

### The motion (`MapEdgeZoomMotion`, one place to tune)

| Constant | Value | What |
|---|---|---|
| `labelFollowResponse` | 0.12 s | the label follows the thumb on a critically damped spring |
| `widthResponse` | 0.2 s | the bubble's width springs to a new name's |
| `appearResponse` | 0.2 s | the tape opens from the thumb to its window; the label grows and fades in |
| `disappearResponse` | 0.25 s | the tape closes toward the thumb and fades; the label shrinks and fades |
| `appearScale` / `disappearScale` | 0.9 / 0.92 | the label's scale coming in / leaving |
| `nameSwapDuration` | 0.18 s | a name change: an in-place crossfade, chaining on interruption |
| `tickSmoothing` | 60 ms | each tick's look eases toward the magnifier's |
| `hideDelay` | 0.6 s | after the zoom settles |

One display link steps it all from the values on screen, so a re-grab during the exit turns it round from where it is.
Reduce Motion: fades only.

## The owner's rounds (2026-12-02)

1. **First device try**: the full-range ruler (top of the strip = closest zoom, bottom = the globe) was not right. The
   owner chose, by question card, the **relative displacement** ("comme Snapchat").
2. **"Rendre le rail infini"**: at a bound the tape showed its end and moved (a rubber band). Now the tape is
   **infinite and frozen at the bounds**, with re-anchoring on reversal.
3. **"Brut, pas très organique"** on fast moves: the label follows on a spring, names crossfade, the width springs, the
   tape opens and closes from the thumb, ticks ease — the **organic motion** pass.
4. **The names superimpose in place**: the name change is a **pure crossfade**, no slide.
5. **"C'est bon pour #2668 partie 1"**: validated on the device.

## Captures

iOS simulator (iPhone 18 Pro), Debug build of this branch, 640 px. The simulator takes no injected touches, so each run
plays a scripted grab with **`-maps-edge-zoom-demo [out]`**: about 5 s after the map is built, a grab mid-way down the
right strip, a 135 pt slide up (or down with `out`) over 1.5 s, a 6 s hold, the release, logged as `[edge-zoom]` lines.
Every run passed `-mock-auto-login -select-tab 0 -idle-calm-off -map-engine-mapbox -map-packed-markers` and the flag;
the sea runs add `-maps-set-region 46.0,-6.0,3` (Bay of Biscay), the bound run `-maps-set-region 20,0,60`.

| Still | What it shows | Log (held) |
|---|---|---|
| `city-light-in.jpg` | Paris, light: the tape under the thumb, the magnifier on the thumb, "Neighbourhood" | 11.62 → 14.99 |
| `city-dark-in.jpg` | Paris, dark: the reversed ink (light ticks, dark halo) | 11.62 → 14.99 |
| `sea-light-out.jpg` | Over the sea, light, zooming out: "Country" | 6.56 → 3.18 |
| `sea-dark-in.jpg` | Over the open sea, dark, zooming in: "City" | 6.56 → 9.93 |
| `bound-dark-out.jpg` | At the minimum zoom (0.77 on this view): the thumb slid on past the bound, the zoom held, the tape still and running on below — no end, no rubber band; "World" (the tiles had not drawn yet) | 2.24 → 0.77 |

After each release the log reads `ruler_shown=0 moving=0`: the tape has left and the map is at rest. The haptics,
the left edge, the pushed map, the pinch's exclusivity and VoiceOver cannot be shown here: they are the device's
(where the owner validated part 1), and the tests cover their rules (`MapEdgeZoomTests`).
