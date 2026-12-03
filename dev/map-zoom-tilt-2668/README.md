# #2668 part 2 evidence: the tilt follows the zoom (`-map-zoom-tilt`)

The Mapbox map (`-map-engine-mapbox`) tilts as it zooms in, behind the DEBUG flag `-map-zoom-tilt` ("Map: zoom tilt"
in the debug dashboard, off by default). Everything here comes from the iOS simulator (iPhone 18 Pro, iOS 27.2,
60 Hz), in a Debug build of this branch. The owner measures the device.

## The rule

- **pitch = 45° · smoothstep((zoom − 13.5) / 3)**: flat at Neighbourhood (13.5) and below, and 45° at Street
  (16.5) and closer. The slope is zero at both ends and 22.5° per level at its steepest (zoom 15). There is no step
  and no kink.
- **One rule for every camera move.** `MapZoomTiltDriver` runs after every camera change (Mapbox's
  `onCameraChanged`): a pinch, a quick zoom, a fly, an ease, a cluster opening or an instant move. It only ever sets
  the pitch, never the zoom or the centre, so it cannot feed back: the change its own set causes finds nothing to
  correct.
  - The pinch tilts about its fingers, and the quick zoom about where it began (Mapbox's own anchors), so the ground
    under the fingers stays put.
  - The edge zoom sets its pitch in the same camera set as its zoom, about the same anchor, so the rule has nothing
    left to do (`corrections=0` on that path).
  - Animations get no pitch of their own (`move(to:)` strips it). Mapbox's fly would otherwise ease the pitch on its
    own clock, staying at 45° over a zoomed-out flight. Instant moves take their zoom's pitch in the same set.
- **The viewer still cannot tilt by hand.** `pitchEnabled` stays off. With the flag off, nothing is installed and
  the map stays flat.

## No sky under the top bar

At 45°, the top edge of the view looks 63.4° from straight down (Mapbox's vertical field of view is 36.87°), which
is still on the ground.

| Still | What it shows |
|---|---|
| `street-light-se.jpg`, `street-dark-se.jpg` | iPhone SE (3rd generation), Street at 45°, light and dark: ground up to the top bar. |
| `street-light-promax.jpg`, `street-dark-promax.jpg` | iPhone 18 Pro Max, the same. |
| `street-light-18pro.jpg`, `street-dark-18pro.jpg` | iPhone 18 Pro, the same. |

The SE and Pro Max simulators were created for these shots and deleted afterwards. The test
`fortyFiveDegreesKeepsTheTopOnTheGround` checks both screen sizes: the rays through the top corners still meet the
ground at 45°, and they would not at 75°.

## 3D buildings

- Standard's `show3dObjects` turns on once the pitch reaches 1° (zoom ≈ 13.7) and off below it.
  - Standard draws buildings only from about zoom 15, so the switch itself is never seen, and the buildings rise as
    the zoom goes on.
  - Trees, landmark models and facades stay off. The buildings take the theme's own colours (faded or monochrome),
    under the day or night light.
- ⚠️ `setStyleImportConfigProperties` with the 3D keys alone reset the rest of the import to Standard's defaults on
  the simulator: the faded theme, the night light and the hidden points of interest all came back. The keys are now
  set one at a time, which leaves the base alone. The dark stills show the night light kept.

## The faces through the tilted camera

- **Glued to their spot.** The faces were already projected through Mapbox's matrices (#2626/#2628), which carry
  the pitch. At every Street stop, `anchor_gap_max_pt` (the largest gap between where a face's anchor is drawn and
  Mapbox's own `point(for:)`) reads 0.000 pt. At City it reads 0.33 pt, the same as when flat.
- **Upright, smaller in the distance.** Each face is a billboard, sized by Mapbox's rule for its own symbols: half
  the perspective, `0.5 + 0.5 · depth_centre / depth`, capped at 1 so no face grows past its flat size or past its
  placement room. At Street the farthest face on screen is 0.83–0.85 of its size (`scale_min`).
  - The shader computes it (`FaceUniforms.tilt`, `mBase.w`), and so does its CPU twin (`MapFacesFrame`), for taps,
    VoiceOver, the hero frame and the placement.
  - The globe never tilts (the tilt starts at 13.5, the globe ends at 6), so its faces keep their sizes.
- **Placement in screen space, no overlap.**
  - Each candidate is placed at its scale where it lands: footprint, reach, spiral and margins are all the tier's
    values times that scale. At scale 1, every value is the flat one, to the bit (`atScaleOneThePassIsTheFlatOne`).
  - The region is the ground the tilted screen sees: the four corners' rays (`MapFacesFrame.groundRect`), culled to
    the screen and its overscan as on the globe.
  - A tilted camera that moves reruns the pass at the globe's 10 Hz (`tiltTick`), since a pan is no longer a
    translation.
  - At every stop: `overlaps=0 covered=0`.
- **Behind the horizon.** At 45° no ground beyond the horizon is on screen. A spot behind the camera
  (`clip.w ≤ 0`) is neither drawn nor placed (`behind_drawn=0`; test `aSpotBehindTheTiltedCameraIsHidden`).
- **The featured view.** Since #2645, no featured view stands over the packed faces; the top three stand in its
  place.
  - The top three are faces like the rest, sized and placed the same way.
  - Without packed faces, the featured view is a Mapbox view annotation, which Mapbox keeps on its coordinate under
    any pitch.
- ⚠️ `CustomLayerRenderParameters.pitch` is in **radians** (0.7853 at the camera's 45°), while the camera state uses
  degrees. Compared without conversion, every tilted frame read as stale, so taps, VoiceOver and the hero lost the
  faces. The renderer now converts it.

## The edge zoom with the tilt

The bubble names the angle once the map tilts ("Neighbourhood 8°", "Street 45°"). A new level crossfades, as in part
1. A new angle is written in place, and the bubble's width springs to fit.

## The rail, tick by tick

After the owner validated the tilt on the device, the edge zoom's rail stopped revealing through a window mask. It is
now a wave of ticks, each animating on its own. All its constants are in `MapEdgeZoomMotion`.

**Coming in (centre out):**
- Each tick stays fully transparent until its turn, then its opacity fades in over 0.12 s.
- 20 ms later, its length is flicked out on an underdamped spring (damping 0.6, response 0.22 s) to 1.5 × the resting
  tick, 6 → ~9 pt, with the magnifier's extra on top. Its width swells 25 % at the peak.
- It then settles back to rest with one soft bounce (0.95).
- The wave accelerates: step i waits 0.2 s · (i/6)^0.75.
- Each tick's delay and spring response vary by a stable ±12 %, seeded by its level, so the variation is the same
  every time.

**Leaving (`.outsideIn`):**
- The ends go first and the thumb's tick last.
- Each tick stretches to 1.03 × over 60 ms, then shrinks to 0 and fades over 0.15 s, eased in, with no bounce.
- The stagger is the same accelerating shape, mirrored, over 0.16 s.

**Uniform ticks:** half levels, whole levels and named stops all have one base length and ink
(`MapEdgeZoomScale.restingTick`). The magnifier near the thumb is the only variation. The named stops are carried by
the glass label and the haptic. `markNamedStops` (off by default) gives them a slightly darker ink at the same length.

**Re-grab:** each tick turns round from its own length, velocity and opacity.

**Reduce Motion:** fades only.

**Device rounds:**
- A first pass used 12 ms per step on a spring; it read as every tick moving at once.
- A 35 ms eased wave was right, but the owner found it "brut, robotique".
- With uniform 6 pt ticks, the springy wave read as all at once again. This was perception, not a regression: the
  reveal log showed the drawn ticks arriving one after another, but a 6 pt tick growing from 0 with a 9 % overshoot is
  too small a motion to see. Hence the flick to 1.5 ×.

`sim-reveal.log` is the simulator's run of this version (`-map-edge-zoom -map-edge-zoom-demo
-map-edge-zoom-reveal-log`). Each line gives a tick's presence and its drawn length; "centre" is the tick under the
sliding thumb.
- **Coming in:** the tick three steps out is still absent at 0.12 s, appears at 0.17 s, and is drawn at 6.9 pt at
  0.21 s, 10.0 pt at 0.26 s (the flick) and 8.8 pt at 0.31 s. The window's ends start at about 0.2 s.
- **Leaving:** the ends fade from 0.09 s and are gone by 0.21 s. The tick three steps out is still whole until about
  0.2 s, and the thumb's tick goes last.

The film strips below were taken before the rail changed.

## Films (60 Hz simulator, variable-rate capture, 640 px strips)

| Strip | What |
|---|---|
| `zoom-city-to-street-ease-strip.jpg` | City → Street by an ease (the fly/ease path), 2 frames a second: the map tilts from Neighbourhood, the buildings rise, the faces stay on their spots and shrink toward the top. |
| `zoom-city-to-street-edge-strip.jpg` | City → Street by the edge zoom's scripted thumb (`-map-edge-zoom`), 2.5 frames a second, the bubble naming the angle. |
| `street-pan-strip.jpg` | A pan at Street, 45°: the faces glued to their spots. |
| `zoom-out-strip.jpg` | Back out to zoom 12: laid flat again (`pitch=0.0000`). |

The films (1206 × 2622) stay out of the repository.

## The instrument

`-map-zoom-tilt-run [edge]` (DEBUG) runs these steps over Paris: City (10.5), a zoom to Street (an ease, or the edge
zoom's thumb with `edge`), a pan at Street, a rest, a flight to the Louvre, and a zoom back out to 12.

- It adds a street-dense crowd of 400 synthetic faces round the spot.
- It logs one `MAPTILT` line at each stop: zoom, pitch against the rule, 3D objects, corrections, faces, the anchor
  gap against Mapbox, overlaps, faces drawn behind, the smallest scale, and whether the top still sees ground.
- It logs one `MAPFACES phase` line per move (#2628's numbers).

Run it with and without `-map-zoom-tilt` to compare tilted and flat.

## The budget (simulator, two runs each, no recording)

Frame p95 is the interval between drawn frames (16.7 ms at 60 Hz). GPU is the faces layer's own time. Placement runs
off the main thread. Each cell gives run 1 / run 2.

| Phase | Frame p95 ms, tilted | Frame p95 ms, flat | Faces GPU p95 ms, tilted | flat | Placement p95 ms, tilted | flat |
|---|---|---|---|---|---|---|
| zoom City → Street (4 s ease) | 22.11 / 24.16 | 19.85 / 18.94 | 0.60 / 0.67 | 0.48 / 0.50 | 12.91 / 12.21 | 15.09 / 13.08 |
| pan at Street | 18.38 / 17.46 | 17.99 / 17.85 | 0.68 / 0.59 | 0.47 / 0.45 | 2.91 / 2.21 | 7.63 / 1.40 |
| fly to the Louvre | 19.57 / 19.21 | 18.29 / 18.63 | 0.58 / 0.80 | 0.60 / 0.66 | 2.92 / 3.26 | 4.70 / 5.36 |
| zoom out to 12 | 19.37 / 19.18 | 20.12 / 19.85 | 0.67 / 0.62 | 0.66 / 0.63 | 5.21 / 5.54 | 6.23 / 4.79 |

- **Pan, fly and zoom out are level.**
- **The zoom-in costs 2–5 ms more at p95.** The tilted camera loads and draws more tiles toward the top, the 3D
  buildings come in, and the pass reruns at 10 Hz while tilted.
- **There are 30–50 % more faces on screen at Street** (75–81 against 50–53): the tilted view sees more ground. The
  faces' GPU time rises with them (+0.1–0.2 ms at p95).
- **At rest, nothing is drawn either way.**
- **The device numbers (CPU, GPU, frame time, flat against 45° at Street, panning and zooming) come from the owner.**
  The simulator's GPU is the Mac's.

## Logs and script
- `sim-perf-tilt.log`, `sim-perf-tilt-2.log`, `sim-perf-flat.log`, `sim-perf-flat-2.log`: the budget runs above.
- `sim-film-tilt.log`, `sim-film-tilt-edge.log`: the filmed runs (the edge one with its `[edge-zoom]` lines).
- `sim-street-light-se.log`, `sim-street-light-promax.log`: the SE and Pro Max stops.
- `cap.sh`: `install`, `run <name> [rec] -- <args>`, `shot <udid> <name> <look> -- <args>`, `shutdown`. Every run
  passes `-mock-auto-login -select-tab 0 -idle-calm-off -map-engine-mapbox -map-packed-markers`; add
  `-map-zoom-tilt-run` (and `-map-zoom-tilt`, `edge -map-edge-zoom`).
