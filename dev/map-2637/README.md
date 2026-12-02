# #2637 evidence: the top three as bigger graded discs

Captures and logs for `-map-top-three` (the owner's experiment after epic #2607, step 10): the three most popular
posts in view drawn at 88 / 72 / 60 pt, their videos animating their sprite sheets in the shader, no featured view.
Everything here is from the iOS simulator (iPhone 18 Pro, iOS 27.2, 60 Hz), Debug build. Device numbers are the
owner's iPhone's (below). The films stay out of the repository (`$S/cap2637/`, 640 px); the strips are cut from them.

> **Since #2645** (the owner, 2026-12-01): the top three is the packed faces' own behaviour. `-map-top-three` and
> `-map-no-featured` are gone, as is the featured preview over the faces (#2629): `-map-packed-markers` alone draws
> the three, and no featured view or player stands over the faces. The instruments below are unchanged, except that
> the run's start is now `-map-top-three-at <lat>,<lng>` (it was `-map-faces-featured-at`). `cap.sh` still passes
> `-map-top-three`, which nothing reads any more; its `TOP=` flag-off runs and the "Flag off" sections below
> describe a mode that no longer exists.

## The scripts and the instruments (DEBUG)
- `cap.sh`: the simulator runs (`install`, `run <name> <secs> [args]`, `REC=1` films, `TOP=` runs with the flag
  off, `mp4`, `grid`). Every run passes `-mock-auto-login -select-tab 0 -idle-calm-off -map-engine-mapbox
  -map-packed-markers -map-top-three`.
- `-map-top-three-run`: over the mock's Paris posts at zoom 13 (`-map-top-three-zoom 12` for more neighbours) — a
  rest (the pick), a 12 pt pan (the three stay), a held rest (the stats reset, then the budget), a pan east (a new
  pick), back. One `MAPFACES top3 step=…` line at each rest: the three as `face:post:rank:diameter:animates`, the
  face centres their discs cover, overlapping faces, the sheet frames a second and their GPU ms, the frame p95.
- `-map-top-three-open [rank]`: after the first rest, the post of that rank is opened (the hero). Pair with
  `-maps-demo-grab 1` for the way back.
- `-map-top-three-sheets-qa`: a photo or text post among the three animates a clip's sheet too — the budget with
  three sheets, which the mock rarely gives. A QA switch only.
- `-map-icon-hud` / `-map-icon-hud-log`: the HUD's new columns `top3=… sheet_fps sheet_gpu_ms sheet_gpu_ms_p95
  sheet_rows`, and a `MAPFACES top3 pick` line at each new pick.
- `handover_check.py` (#2629's) over the flag-off featured run.

## The three, graded, picked at rest
| Strip / still | What it shows |
|---|---|
| `graded-discs-z13.jpg` | Zoom 13: a text post at 88 pt, a video at 72 (animating), a photo at 60, 48 pt faces round them. |
| `graded-discs-z12-room.jpg` | Zoom 12, 1,500 synthetic neighbours: 88 / 72 / 60 among the 48 pt faces, none overlapping. |
| `room-grow-strip.jpg` | The three spring up from 48 pt at the first rest; the neighbours spring out of their way. |
| `repick-strip.jpg` | A pan east: the old three leave, the map rests, the new rank 1 (post-0014) springs up to 88 pt. |

- `sim-film.log`, `sim-room.log`: at every rest `covered=0 overlaps=0`, with 31 to 204 faces drawn. The 12 pt pan
  keeps the same three (`step=small-pan` repeats `step=rest`'s ids).
- The pick runs 0.15 s after the rest (`MapRestPick`, the featured pick's delay) and after each pass that lands at
  rest. While the map moves no pick runs, and the passes made while it moves keep the same three: the sizes hold.
- After the pan east and back, the face ids change (`m11` → `m41`) for the same posts: the store makes new markers
  for a new fetch, so their faces leave and enter again, as every face does since #2628.

## The sheet in the shader
- `sheet-anim-strip.jpg`: the 72 pt video disc (post-0010) over one second at 12 frames a second: its frames
  change (a cut at the 9th), with no player and no view. The 88 pt text post and the 60 pt photo stay still.
- `animates=1` in the `top3` lines is the video alone; `-map-top-three-sheets-qa` gives `1,1,1`.

## The rest budget (simulator)
| Case | Log | Frames a second at rest | GPU ms a frame (mean / p95) |
|---|---|---|---|
| Flag off (`-map-no-featured`) | `sim-flag-off-rest.log` | 0 | 0 / 0 |
| One sheet animating | `sim-film.log`, `sim-room.log` (`step=budget`) | 12.0 | 0.39–0.41 / 0.52–0.60 |
| Three sheets animating (`-map-top-three-sheets-qa`) | `sim-budget-three-sheets.log` | 12.0 | 0.35 / 0.52 |
| Three photos or texts | — | 0 (no sheet, no frame) | 0 |

- **What Mapbox does with a repaint**: asking for a frame at the sheets' 12 Hz with Mapbox's own display link left
  at 120 Hz drew about 54 frames a second at rest (`sim-repaint-trace-before.log`, from an instrumented build:
  `triggers=12 prepares=54` each second). Mapbox goes on drawing after a repaint. So at the sheets' pace the map's
  own link is slowed to the sheets' rate (12 Hz), and any other change takes the full rate back first: a gesture or
  camera move (`beginMoving`), a spring, a press or a flag (250 ms at full rate). With that,
  `sim-repaint-trace-after.log` reads `triggers=12 prepares=12`.
- **Frame p95 while moving** (`sim-faces-run.log`, #2628's `-map-faces-run` with the flag on, 600 synthetic faces)
  against #2628's `sim-budget.log`: pan 17.63 ms (18.36), zoom 17.51 (17.74), globe 17.53 (17.73), switch 20.95
  (21.79). No worse. The frames drawn only for the sheets are kept out of the frame p95 (their 83 ms beat is the
  sheet's rate, not a slow frame).
- The GPU numbers are the simulator's (the Mac's GPU), not a phone's: the owner measures the device.

## The budget on the owner's iPhone (2026-12-01)
The owner's iPhone 17 Pro Max, Debug build of this branch replayed on develop (299f35cb2). Unattended runs, the map
asking for 120 Hz.

**At rest, three sheets animating** (`device-top3.log`: `-map-top-three-run -map-top-three-sheets-qa
-map-icon-hud-log`):

| Step | Frames a second | Sheet GPU ms (mean / p95) | Covered centres / overlaps |
|---|---|---|---|
| rest (the pick) | 10.5 | 1.67 / 3.57 | 0 / 0 |
| small pan (the three stay) | 11.5 | 1.68 / 2.27 | 0 / 0 |
| **held rest (the budget)** | **12.0** | **1.63 / 1.66** | 0 / 0 |
| re-pick (pan east) | 11.0 | 1.61 / 1.66 | 0 / 0 |

Against zero frames at rest today (flag off, or three photos or texts). The 12 Hz pace holds on the device: the
map's own link follows the sheets at rest and takes 120 Hz back for any gesture.

**Moving, flag on** (`device-faces-run.log`: #2628's `-map-faces-run -map-faces-synthetic 1500`), against #2628's
device run (`dev/map-2628/device-budget.log`):

| Phase | Frame p95 (#2628) | Our CPU p95 | Placement p95 (off main) |
|---|---|---|---|
| pan (z12) | 10.28 ms (10.18) | 2.27 ms | 9.71 ms |
| zoom reflow | 10.04 ms (10.20) | 2.03 ms | 10.97 ms |
| globe turn (z2) | 8.71 ms (9.71) | 0.80 ms | 21.31 ms |
| globe ↔ Mercator | 8.95 ms (9.45) | 1.26 ms | 17.75 ms |
| rest | no frame drawn | – | – |

No worse: the pan's +0.1 ms is within noise, the others are lower.

**The owner's verdict on the device (2026-12-01):** validated as is: the three graded discs at 88 / 72 / 60 pt, the
map's 12 Hz pace at rest while sheets animate, the top three replacing the featured preview.

## The sheets' resolution against 88 pt @3x
The 175 baked sheets (`App/Resources/MapPreviews/mappreviews.json`) are all 4 columns × 6 rows, 24 frames, 83 ms a
frame (12.05 fps), cells 172 px on the short side with a 2 px transparent gutter: **168 px of picture on the short
side** (172 × 306 for 9:16, 230 × 172 for 4:3; a 9:16 sheet is 688 × 1836 px, 5.1 MB decoded). The disc shows the
centre square of a frame, so its source is 168 × 168 px.

| Disc | Pixels @3x | Source 168 px is | Pixels @2x |
|---|---|---|---|
| 88 pt (rank 1) | 264 px | **upscaled 1.57×** — soft | 176 px (0.95×, sharp) |
| 72 pt (rank 2) | 216 px | upscaled 1.29× | 144 px |
| 60 pt (rank 3) | 180 px | upscaled 1.07× (just under) | 120 px |
| 48 pt (a face) | 144 px | downscaled, sharp | 96 px |

The sheets are sharp up to 56 pt @3x. For 88 pt @3x they would need 264 px of picture on the short side (268 px
cells with the gutter): 2.5× the pixels, a 9:16 sheet about 12.3 MB decoded instead of 5.1. That is a backend
re-bake (`Scripts/import-mock-clips.py --rebake-sheets` for the mock), a follow-up. The still pictures of the three
(a photo, a text post's icon) come from the atlas's 144 px cells (48 pt @3x): at 88 pt they are upscaled 1.83×.
The slot keeps each frame at the sheet's own 168 px (`MapFacesSheets.cell`), so a re-baked sheet needs only that
constant raised.

## Taps, VoiceOver, the hero
- Taps and VoiceOver read the layout model (`MapFaceSlot`), whose radius is the drawn one: 44 pt for rank 1
  (`MapFacesTopThreeSpringTests`), and a tap anywhere on a big disc lands on it (`MapFacesTopThreeFlagTests`).
- The hero (`-map-top-three-open 2 -maps-demo-grab 1`, `sim-hero.log`): `MAPFACES hero card from=face
  resting_corner=36.0` — the flying card wears the 72 pt disc's circle both ways. `hero-open-strip.jpg`,
  `hero-close-strip.jpg`. The simulator's recorder drops most of the flight's frames, so the strips show the
  take-off and the landing more than the flight. A first run opening rank 1 (a text post) opened its page from
  the 88 pt disc (its log was not kept).

## Flag off: #2629 unchanged
`sim-flag-off-featured.log` is #2629's `-map-faces-featured-run` (600 synthetic) with this build, the flag off;
`check-flag-off-featured.txt` is `handover_check.py` over it: the same featured posts and rooms as #2629's `film`
run (`m12` 291×74, `m105` 301×74, `m286` 136×242, `m297`), `covered=0` at every rest, no frame with a face and a
view that is not its twin, and the one known gap of #2629's README (a fold at the screen's edge in the quick move).

## Builds and tests
- `builds.log`: the app in Debug and in Release for the simulator (Xcode 27.2, locally), both succeeded.
- `tests-final.log`: the Maps suites this change touches or adds plus #2629's, 231 tests in 41 suites, all passed
  (build-for-testing first, then test-without-building).
- `tests-mutation.log`: the top three's discs placed without the collision grid. The room tests fail (5 issues).
