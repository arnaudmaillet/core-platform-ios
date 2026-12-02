# The text window lands without squashing its source (#2653)

Shot on the iPhone 18 Pro simulator (iOS 27, 60 Hz), mock account, Debug build. Before: develop 19484e064 with the new sampler lines only. After: this change.

## What was measured
- **The close.** Map text pins open and close with the plain push since #2015, so the map's reachable text-window close is a place page closing onto its city marker, which wears the text face (Paris, a 44 × 44 pt card).
  - Tap-back: `-select-tab 0 -maps-open-first-cluster -maps-open-place -maps-mock-semantic-clusters -maps-wide-region -auto-pop 9`. `-auto-pop` closes the page with `closeScreen()`, the tap-back's animator (`RevealPopAnimator`).
  - Released grab: the same with `-place-grab-demo 0.6` in place of `-auto-pop`. A scripted grab to 0.6, released with no velocity, through `RevealDismissInteractionController`.
- **The sampler.** `cap.sh` runs every launch with `-text-reveal-log`. `RevealTrajectoryProbe` prints the window per frame: the mask's presented frame seen through the host's presented transform, and that transform's scale on each axis (`s=`). Since this change it prints the width as well as the height, and the released grab has a probe too.
- **The tables.** `landing.py <log> [pop|release]` prints the drawn width and height, each as a share of the landing, and the width / height against the landing's own ratio (1.00 is the source's shape). `*.txt` are its output, and `*.probe.log` are the raw lines.
- **The fit.** `fit.py 16.5` fits the reveal's landing cubic to the old spring (`fit.txt`). Pulsation 16.5 rad/s for damping 0.78 from rest matches the before tap-back's trajectory within 0.005 of the travel, with the animation starting 17 ms after the probe. That spring first touches the landing at 0.239 s of 0.55 s.

## The cause (before)
The close flew the window's `mask.frame` home on the reveal's spring (damping 0.78). A spring overshoots by a share of each value's own travel, about 2 % here. From 402 × 874 onto 44 × 44, the window travels 830 pt down and 358 pt across, so it loses about 16 pt off its height and 7 pt off its width.

Tap-back (`map-tap-before.txt`):

| frame | t (ms) | width | height | w/h ÷ landing |
|---|---|---|---|---|
| f012 | 242 | 47.7 | 52.5 | 0.91 |
| f013 | 259 | 42.7 | 40.9 | 1.04 |
| f015 | 292 | 37.7 | 29.5 | 1.28 |
| **f017** | **325** | **36.9 (84 %)** | **27.6 (63 %)** | **1.34** |
| f020 | 375 | 38.9 | 32.2 | 1.21 |
| f025 | 459 | 42.5 | 40.5 | 1.05 |
| f032 | 575 | 44.0 | 44.0 | 1.00 |

The released grab (`map-grab-before.txt`) is the same: 38.8 × 31.8 (88 % × 72 %) at its deepest, w/h 1.22.

The rounded text bubble (about 291 × 74 pt, #2646's estimate) loses the same ~16 pt off its height and ~2 pt off its width. `RevealLandingTests` runs the closes onto a bubble of that size.

## After
The travel arrives on the source at the old first contact. From there the drawn shape is the source's own, and the dip is a uniform scale: 0.921 on both axes at its deepest (`ZoomLandingBounce.dip`, 0.08), then back to 1.

Tap-back (`map-tap-after.txt`):

| frame | t (ms) | width | height | w/h ÷ landing | scale x, y |
|---|---|---|---|---|---|
| f013 | 258 | 46.0 | 48.6 | 0.95 | 1.000, 1.000 |
| f014 | 275 | 42.7 | 42.7 | **1.00** | 0.971, 0.971 |
| **f017** | **325** | **40.5** | **40.5** | **1.00** | **0.921, 0.921** |
| f020 | 375 | 42.0 | 42.0 | 1.00 | 0.954, 0.954 |
| f025 | 458 | 43.8 | 43.8 | 1.00 | 0.995, 0.995 |
| f030 | 543 | 44.0 | 44.0 | 1.00 | 1.000, 1.000 |

- **Released grab** (`map-grab-after.txt`): w/h is 1.00 from the arrival (f016, 259 ms) on, and the deepest frame is 0.921 on both axes (f019). The grab's release probe starts at the release in both runs. The old spring first touched at about 244 ms, and the new travel arrives at about 245 ms.
- **The hand-off.** The tap-back hands over at its animator's end, on the source exactly (f030). The released grab's settle watch now reads the window as drawn, and a bouncing landing counts as arrived within 0.1 pt. At 1 pt, a first after-run handed the 44 pt marker over at 0.987 of its size. It now hands over at 0.999 (509 ms of 550).
- **Duration:** 0.55 s, as before. The open leg, the held grab and a grab released short (back to the page, still on the spring) are unchanged.

## Strips
- `map-tap-landing-before-after.jpg` and `map-grab-landing-before-after.jpg`: 20 consecutive recorded frames across the landing, cropped on the marker. The top row is before and the bottom row is after.
  - Before: the disc lands as a horizontal oval for about six frames.
  - After: it stays round and dips a little. The marker takes over at the same size and place, with no flash and no jump.
- `map-tap-0.25x-before-after.mp4` and `map-grab-0.25x-before-after.mp4`: the same frames at 0.25× (each 60 Hz frame held four times), before on the left and after on the right, at 200 px.
- ⚠️ **Built from the recorder's frames in order, not from its timestamps.** `simctl io recordVideo` bunched the frames of the scripted grab's release into a burst a few milliseconds long, so resampling the film at 60 fps dropped the whole release. The sampler, not the film, is the clock.

The full films stay out of git, in `$S/cap2653/`.
