# The hero's landing bounce becomes uniform (#2646)

Shot on the iPhone 18 Pro simulator (iOS 27, 60 Hz), mock account, Debug build. Before: develop 531757dbd. After: this change.
The films stay out of git. The strips here are cut from them at 640 px.

## How it was measured
- `cap.sh`: installs and runs the app, `REC=1` films, `mp4` downscales, `slow`/`grid` cut clips and strips.
  Every run passes `-mock-auto-login -idle-calm-off -grab-geometry`.
- **Mapbox tap-back:** `-select-tab 0 -map-engine-mapbox -map-packed-markers -map-no-featured -maps-open-post post-new-03 -auto-pop 11`.
  `post-new-03` is a 48 pt round face. `-auto-pop` closes the feed with the back route, which is the tap-back's animator.
- **Mapbox released grab:** the same marker with `-maps-demo-grab 2`: a short grab that springs back, then one that commits.
- **Profile tile tap-back:** `-open-profile prof-1 -profile-open-post 1 -auto-pop 9`. It lands on the gallery's first tile (370 × 463).
- `landing.py <log> [section]` reads `ZoomGeometrySampler`'s per-frame lines and prints the drawn width and height,
  each as a share of the landing, plus the width / height against the landing's own ratio (1.00 means the landing's shape).
  - Since this change the sampler also prints `flight=W×H s=sx,sy`: the moving card with its transform, and its scale on each axis.
  - The before logs have only `cardRect`, which is the picture's card without its transform. That is the moving card on the map. On the profile tile, which flies a page window, it is the picture inside the window.
- `fit.py` fits the new landing curve to the old spring (`fit.txt`).

## The cause, measured (Mapbox tap-back onto the 48 pt face)
`map-tap-before.txt` and `map-tap-before.sampler.log`. The card's frame flew home on one spring (damping 0.82).
That spring overshoots by 1.1 % of each axis's own travel: 3.9 pt across (354 pt travelled) and 9.1 pt down (826 pt travelled).

| frame | t (ms) | width | height | w/h ÷ landing |
|---|---|---|---|---|
| f012 | 200 | 47.9 | 47.7 | 1.00 |
| f013 | 217 | 45.3 | 41.6 | 1.09 |
| **f015** | **250** | **44.1 (92 %)** | **38.8 (81 %)** | **1.13** |
| f018 | 300 | 45.3 | 41.7 | 1.09 |
| f021 | 350 | 46.8 | 45.2 | 1.04 |
| f025 | 417 | 48.0 | 48.0 | 1.00 |

The released grab is the same (`map-grab-before.txt`): 44.6 × 40.0 at its deepest, w/h 1.11.

## After
`map-tap-after.txt`. The travel arrives on the face at f012 (200 ms), the frame the old spring first touched it.
From there the drawn shape is the face's own. The dip is a uniform scale: 0.921 on both axes at its deepest, then back to 1.

| frame | t (ms) | width | height | w/h ÷ landing | scale x, y |
|---|---|---|---|---|---|
| f011 | 183 | 49.4 | 51.3 | 0.96 | 1.000, 1.000 |
| f012 | 200 | 46.0 | 46.0 | **1.00** | 0.958, 0.958 |
| **f014** | **233** | **44.2** | **44.2** | **1.00** | **0.921, 0.921** |
| f017 | 283 | 46.5 | 46.5 | 1.00 | 0.970, 0.970 |
| f020 | 333 | 47.8 | 47.8 | 1.00 | 0.996, 0.996 |
| f023 | 383 | 48.0 | 48.0 | 1.00 | 1.000, 1.000 |

- **Released grab** (`map-grab-after.txt`): w/h is 1.00 from the arrival (f070) on. The deepest frame is 0.921 on both axes (f072).
- **Profile tile** (`grid-tap-after.txt`): the window travels from 402 × 874 to 370 × 463. w/h is 1.00 from f012, and the scale reaches 0.922 on both axes (f014).
  The before log measured the picture inside the window, so it has no window shape to compare.
  - By the same 1.1 %, the old spring took about 4.5 pt off the window's height (411 pt travelled) and 0.4 pt off its width (32 pt travelled): w/h about 1.01. That is small on this large tile.
  - On small tiles it grows. The unit tests check a square tile and a landscape tile.

## Strips
- `map-tap-before-landing-60fps.jpg` and `map-tap-after-landing-60fps.jpg`: every 60 fps frame across the landing, cropped on the face.
  Before: the face lands as a horizontal oval for a few frames. After: it stays round and dips a little.
- `map-grab-*-landing-60fps.jpg`: the same for the released grab.
- `*-strip.jpg`: 30 fps, 0.8 s around each landing, cropped on the face (map) or the whole screen (profile tile).
- Hand-off: in every after film the card is taken over by the marker or tile at the same size and place. There is no flash and no jump, and the hand-off code did not change.

## The films (not in git: `$S/cap2646/`, 640 px)
- `map-tap-{before,after}.mp4`, `map-grab-{before,after}.mp4`, `grid-tap-{before,after}.mp4`.
- Side by side at 0.25×: `strips/map-tap-0.25x-before-after.mp4`, `strips/map-tap-0.25x-before-after-closeup.mp4`, `strips/map-grab-0.25x-before-after.mp4` and `strips/grid-tap-0.25x-before-after.mp4`.

## A trap found on the way
The first version timed the travel and the bounce as keyframes inside the critically damped spring animator. The shape was right: w/h 1.00 from the arrival, and a uniform dip.
But UIKit does not time keyframes nested in a spring animator by the spring. The travel arrived at 317 ms instead of about 210 ms, and the bounce was squeezed into the last 60 ms.
The landing now runs on a cubic, and keyframes ride a cubic. The cubic is (0.25, 0.35) (0.05, 1), with the travel taking 0.90 of the progress.
`fit.py` fitted it: it follows the old spring's rise within 0.017 of the travel and arrives at 0.214 s, the old first contact.
