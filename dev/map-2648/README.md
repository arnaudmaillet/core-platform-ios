# #2648 evidence: media faces as rounded squares

Captures and logs for the packed faces' shapes (`-map-packed-markers`). The owner's idea of 2026-12-01 was rounded
rectangles by orientation; on the device the same day the owner kept **squares and circles only**, then approved the
squares as the default, the circles-only faces kept behind **`-map-face-circles`** ("Map: face circles"):

- A media post's face is a rounded square, its side the tier's diameter (48 pt, the top three 88 / 72 / 60), its
  corner the MapKit media marker's ratio of the side (`PinCardView.cornerRadius` / 56 = 0.3995: 19.2 pt at 48, 35.2 at
  88); text, icon and dot faces stay circles.
- `-map-face-circles`: every face a circle, as before #2648.
- In both, the rims are 1.5 pt (dots 1 pt) instead of 2 / 1.5: the owner's thinner borders, for every annotation.

The captures and the simulator logs are from the iOS simulator (iPhone 18 Pro, iOS 27.2), Debug builds of this branch,
taken while the squares were still behind a flag (`-map-face-shapes`, since removed) — the same faces the default draws
now. The circles-only runs there were the flag off, with the old 2 pt rims. The device numbers are the owner's.

## The scripts and the instruments (DEBUG)
- `cap.sh`: `install`, `run <name> <secs> [args]` (logs until a `MAPFACES … done` line), `shot <name> <delay>
  [secs] [args]` (a screenshot, kept here at 640 px), `shutdown`. Every run passes `-mock-auto-login -select-tab 0
  -idle-calm-off -map-engine-mapbox -map-packed-markers`; `CIRCLES=1` adds `-map-face-circles`.
- The HUD (`-map-icon-hud`, `-map-icon-hud-log`): a `shapes=c:…,s:…` column, the faces drawn as circles and squares.
- `MAPFACES top3 …` lines: each of the three as `id:post:rank:side:animates:shape`, `covered=` (centres inside the
  three's outlines), `covered_all=` (centres inside any face's outline), `overlaps=` (squares as squares), `shapes=`.
- `MAPFACES phase=…` (`-map-faces-run`) and `MAPFACES sweep=…` (`-map-faces-sweep`) end with `shapes=`; the sweep
  also counts `covered=`.
- `MAPFACES hero card … resting_corner=… frame=W×H`: the hero's card corner and the face's frame it leaves from.
- `-map-faces-synthetic <n>`: the synthetic faces are circles and squares, mixed (all circles with
  `-map-face-circles`).

## The shapes
| Still | What it shows |
|---|---|
| `shapes-z12-synthetic.jpg` | Zoom 12, the mock's posts and 1,500 synthetic faces: rounded squares and circles (the synthetic circles, the text posts' icons), dots, the top three among them. |
| `shapes-z12-detail.jpg` | The same frame at full resolution, cropped: the corner, the 1.5 pt rims, the dots' 1 pt rings. |
| `posts-z10.jpg` | Zoom 10.5, the mock's real posts only: every media post a rounded square, text and icon posts circles. |
| `shapes-z13-posts.jpg` | Zoom 13, the top three on the real posts: the clip (post-0010) as a 72 pt square, its sheet animating, beside two circles at 88 and 60. |
| `circles-z12-synthetic.jpg` | The first run with `-map-face-circles` (this build): every face round, the same thin rims. |

- The shape is the post's, from the model: a media post (`MapPin.isText == false`, a group by its representative) is a
  square from the start, whether its cover has arrived or not (a dot waits for it, as before); text posts and markers
  with no post are circles. The store hands a marker to the faces (`setPicture`) before it adds its feature, so the
  face is born a square and the placement reserves the square from its first pass.
- The picture is the cover's centre square, as before: the atlas and the sheets need no new crop, and the shader maps
  the square onto the cell exactly as it mapped the disc.

## Placement: squares, no centre covered
- `sim-top3.log` and `sim-sweep.log`: `covered=0 covered_all=0 overlaps=0` at every rest and hold, measured on the
  outlines (rounded squares), not on circles.
- `tests-final.log` (`PlacementShapeLayoutTests`): 600 candidates, circles and squares, with no two outlines
  overlapping and no centre covered, at rest and after zoom steps; two squares 36 pt apart diagonally colliding in
  their corners where their circles would not, and a circle meeting a square's corner; a kept square nudged out by
  exactly its overlap and the spacing (20 pt); the top three's media at 88, 72 and 60 pt squares.
- `tests-mutation-squares-as-circles.log`: the same suite with every square placed as its tier's circle: 5 tests fail.

## The budget (simulator, 1,500 synthetic faces)
`-map-faces-run -map-faces-synthetic 1500` (#2628's run: rest, pan, zoom reflow, globe turn, globe ↔ Mercator), the
same build twice with the squares and twice with circles only (`sim-budget-squares*.log`, `sim-budget-circles*.log`). With the squares
the synthetic faces are circles and squares mixed (`shapes=c:133,s:59` at rest).

| Phase | Frame p95, squares (ms) | Frame p95, circles | Placement p95, squares (off main) | Placement p95, circles |
|---|---|---|---|---|
| pan (z12) | 17.77 / 17.34 | 18.25 / 17.47 | 8.46 / 7.16 | 9.05 / 10.19 |
| zoom reflow | 17.91 / 17.99 | 18.18 / 18.16 | 11.47 / 16.32 | 16.63 / 16.65 |
| globe turn (z2) | 17.37 / 17.27 | 19.16 / 18.70 | 27.37 / 27.44 | 32.88 / 30.31 |
| globe ↔ Mercator | 20.82 / 20.19 | 20.57 / 20.90 | 25.06 / 24.95 | 27.50 / 27.08 |
| rest | no frame drawn | no frame drawn | – | – |

- No phase is worse: frame p95 and placement p95 with the squares are within the circles-only runs' spread or below.
  (The rectangles' version measured the switch 1.2 to 1.7 ms higher; with squares and circles it is level.)
- At rest: zero frames with nothing animating, as before; with the top three's clip animating, 12 frames a second
  (`sim-top3.log`, `sheet_fps`), as in #2637.
- #2637's simulator run had 600 synthetic faces (pan 17.63, zoom 17.51, globe 17.53, switch 20.95): the like-for-like
  comparison is the circles-only runs above, same build, same 1,500.

## The budget on the owner's iPhone (2026-12-01)
The owner's iPhone 17 Pro Max, Debug build of this branch with the squares on (then behind `-map-face-shapes`, the
default since). Unattended runs, the map asking for 120 Hz.

**Moving** (`device-faces-run.log`, `device-faces-run-2.log`: `-map-faces-run -map-faces-synthetic 1500`), against
#2637's device run (`dev/map-2637/device-faces-run.log`):

| Phase | Frame p95, run 1 / 2 (ms) | #2637 |
|---|---|---|
| pan (z12) | 9.29 / 9.58 | 10.28 |
| zoom reflow | 10.79 / 10.43 | 10.04 |
| globe turn (z2) | 8.58 / 8.60 | 8.71 |
| globe ↔ Mercator | 9.06 / 9.05 | 8.95 |
| rest | no frame drawn | no frame drawn |

Zoom is 0.4 to 0.75 ms higher, within run-to-run noise (#2628's device zoom read 10.20); the rest is level or lower.

**At rest, three sheets animating** (`device-top3.log`: `-map-top-three-run -map-top-three-sheets-qa
-map-icon-hud-log`): 12.0 frames a second at the held rest, 1.63 ms sheet GPU (1.66 p95), as with #2637;
`covered=0 covered_all=0 overlaps=0` at every step, the clip a 72 pt square among the three.

**The owner's verdict on the device (2026-12-01):** the squares approved, the circles-only faces kept behind
`-map-face-circles`.

## Taps, VoiceOver and the hero
- Taps hit the rounded square (`MapFacesShapeModelTests.aTapHitsTheSquareIncludingPastItsInscribedCircle`): inside
  its corner region, past its inscribed circle; not past its rounded corner. VoiceOver frames each face on its square.
- The hero (`sim-hero.log`, `-map-top-three-run -map-top-three-open 2 -maps-demo-grab 1`): `MAPFACES hero card from=face resting_corner=28.8 frame=72.0x72.0` — the card leaves
  from and lands on the 72 pt square with its 28.8 pt corner (72 × 0.3995), both ways.

## Builds and tests
- `builds.log`: the app in Debug for the simulator (Xcode 27.2, locally), succeeded.
- `tests-final.log`: the Maps suites this change touches or adds plus every Faces and Placement suite (#2645's list
  and the five new ones): 202 tests in 40 suites, all passed (build-for-testing, then test-without-building). The golden
  fingerprint (`PlacementDeterminismTests`, circles), the instance's layout test (80 bytes) and every existing Faces
  and Placement test pass unchanged; `MapFaceCirclesFlagTests` checks circles everywhere with the thin rims under
  `-map-face-circles`.
- `LaunchArguments`' `DebugFlagsTests` (the flag read through `DebugFlags.isOn`): 3 tests passed. RepoGuards: 110 of
  111 pass; `ViewerStoreGuardTests.theAppBuildsOneStorageScope` fails the same way on the parent branch (#2645's local
  run), unrelated to this change.
