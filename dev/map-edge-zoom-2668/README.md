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
- **The tape, carried by the finger**: a tick every half level, 20 pt apart, laid at touch-down with one under the
  thumb, which takes them along: one level per 40 pt. It has no end; at the camera's bounds the zoom stops and the tape
  with it, and the finger's first move back carries it again. After a flick it runs on with the zoom while it fades.
- **An even row** (#3264): every tick is 8 × 1.5 pt at 60 % of its ink, wherever the thumb is. Over space the ticks
  are white with no halo; over the map they keep the map's ink. Each tick changes alone, as the globe's edge passes it.
- **The label**: the level's name alone (#3266: no angle, though the map still tilts) in a `UIGlassEffect` capsule beside the thumb, 56 pt inboard.
- **Release**: a 0.25 s glide carrying a flick (at most 1.5 levels); a lift without speed leaves the zoom where it is.
  The tape leaves at the lift, its name the thumb's last (#3237).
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
| `appearResponse` | 0.2 s | the label grows and fades in |
| `disappearResponse` | 0.25 s | the label shrinks and fades |
| `appearScale` / `disappearScale` | 0.9 / 0.92 | the label's scale coming in / leaving |
| `nameOutDuration`, then `nameInDuration` | 0.06 s, 0.12 s | a name change, in place: the old name has gone before the new one shows; names crossed meanwhile do not queue, the last one comes in |
| `tickFade` | 0.2 s | the ticks fade in and out, all at once, at their own length |

One display link steps it all from the values on screen, so a re-grab during the exit turns it round from where it is.
Reduce Motion: fades only.

## The owner's rounds (2026-12-02, then 2027-01-01)

1. **First device try**: the full-range ruler (top of the strip = closest zoom, bottom = the globe) was not right. The
   owner chose, by question card, the **relative displacement** ("comme Snapchat").
2. **"Rendre le rail infini"**: at a bound the tape showed its end and moved (a rubber band). Now the tape is
   **infinite and frozen at the bounds**, with re-anchoring on reversal.
3. **"Brut, pas très organique"** on fast moves: the label follows on a spring, names crossfade, the width springs, the
   tape opens and closes from the thumb, ticks ease — the **organic motion** pass.
4. **The names superimpose in place**: the name change is a **pure crossfade**, no slide.
5. **"C'est bon pour #2668 partie 1"**: validated on the device.
6. **2027-01-01** (#3264, #3266): the magnifier around the thumb goes, every tick is the same; one name after the
   other instead of the crossfade of round 4; no more degrees after "Neighbourhood" and "Street".
7. **The same evening**: the ruler shows along the whole edge, and its ticks **fade in and out all at once**, at their
   own length: no wave from the thumb, no growth, no bounce.
8. **And then**: the finger **carries the ruler** instead of sliding along a still one; it stops with the zoom at a bound.

## Filming it

The simulator takes no injected touches: **`-maps-edge-zoom-demo [out]`** plays a scripted grab about 5 s after the map
is built — mid-way down the right strip, a 135 pt slide up (or down with `out`) over 1.5 s, a 6 s hold, the release —
logged as `[edge-zoom]` lines. The captures of 2026-12-02 showed the magnified ruler and left with it (#3264).
