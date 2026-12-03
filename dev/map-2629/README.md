# #2629 evidence: the featured post over the Metal faces

Captures and logs for the featured post with the packed faces (epic #2607, step 10).
Everything here is from the iOS simulator (iPhone 18 Pro, iOS 27.2, 60 Hz), Debug build.
The films stay out of the repository; the strips here are cut from them at 60 fps.

> **Removed by #2645** (the owner, 2026-12-01): over the packed faces the top three (#2637) won over this featured
> preview. The handover (`MapFacesHandover`, `MapboxCanvas+FacesFeatured`, `MapFaceTwinView`), the faces' featured
> flag and pick, its QA switches (`-map-faces-featured-run`, `-open`, `-at`) and `MapFacesFeaturedTests` are gone.
> What the top three reuses stays: the placement's room and its resting chain (`PlacementRoomTests`), the hero on
> the face's circle, the springs. This page is the record of what was built.
>
> **#2695** then removed the featured room from the placement (`featuredID`, `featuredRoom`, the keep-out,
> `featuredChanged`) and `PlacementRoomTests` with it. The resting chain stays, for the top three alone, and is
> tested in `MapFacesTopThreeTests`.

## The scripts
- `cap.sh`: simulator runs and films (`install`, `run <name> <secs> [args]`, `REC=1` films, `mp4`,
  `slow` for a 0.1× clip, `grid` for a strip).
  Every run passes `-mock-auto-login -select-tab 0 -idle-calm-off -map-engine-mapbox -map-packed-markers`.
- `handover_check.py <run.log>`: reads the `MAPFACES frame=…` lines and checks every rendered frame of a handover.

## The instruments (DEBUG)
- `-map-faces-featured-run`: at zoom 13 over the mock's Paris posts: a rest (an unfold), a 12 pt pan (the pick stays),
  a slow pan across posts (the live pick hands over while the map moves), a quick move, and back.
  - `MAPFACES frame=…`: one line per rendered frame while a featured view stands: its phase, whether its Metal face
    was drawn, whether its view showed and at what size, the face's diameter, how many face centres the view covers,
    and whether the face would be on screen.
  - `MAPFACES handover step=…`: place (the twin), hide-face, fold-to, show-face, remove.
  - `MAPFACES featured-room step=…`: at each rest, the room the view takes and the centres under it.
- `-map-faces-featured-at <lat>,<lng>`: where the run starts (`48.90879,2.37827` is a photo post, post-0109).
- `-map-faces-featured-open`: after the first rest, the featured post is opened (its hero). Pair with `-maps-demo-grab 2`.
- `MAPFACES hero card from=face|preview resting_corner=…`: the hero's flying card, with `-map-icon-hud-log`.
- `-map-faces-synthetic <n>` (#2628) adds n neighbours, so there is something to make room.

## One face in every frame
`check-*.txt` is `handover_check.py` over each run:

| Run | Frames logged | No face at all (face on screen) | Face + a view that isn't its twin | Shown frames with a centre under the view |
|---|---|---|---|---|
| `film` (600 synthetic) | 680 | 1 (screen edge, below) | 0 | 4 (the twin's square, below) |
| `hud` (same path, HUD on) | 576 | 0 | 0 | 0 |
| `hud-photo` (from the photo) | 364 | 0 | 0 | 0 |
| `room` (photo, 1,500 synthetic) | 380 | 0 | 0 | 0 |
| `hero-featured` | 155 | 0 | 0 | 0 |

- **The one gap** (`film`, frame 497): a featured view folding while a quick move (0.7 s) takes its post off the
  screen's edge. Mapbox hides the view annotation a frame before the face, hidden under it, would have left the
  screen. It's one 60 Hz frame at the edge during a fast move. Making the host cover the face's offset didn't change
  it (tried, reverted).
- **The 4 "covered" frames** (`film`, frames 28–31) are the twin's frame at launch, before the room is made: the
  check tests the card's square, and a neighbour's centre sat in the square's corner, outside the circle.
- The handover order per post: `place` at frame N, `hide-face` at N+1, and the view grows at N+2 (`sim-*.log`).

## The pick
The pick reads the layout model (`MapCanvas.pickPoint` → `MapFacesScene.pickCentre`): the faces only, never a dot.
The tests are in `tests-final.log`, `MapFacesFeaturedPickTests`:
- the face nearest the centre is picked;
- a 15 pt pan with another face 2 pt nearer keeps it (within the 18 pt give), and a 30 pt pan changes it;
- a dot (a face still waiting for its picture) is never picked;
- the featured face still counts under its view.

The `featured-room step=small-pan` lines show the same featured id after the 12 pt pan, in every run.

## Text, photo, video
| Kind | Post | Room | Evidence |
|---|---|---|---|
| Text (glass bubble) | post-0011, post-0104 | 291×74, 301×74 | `unfold-text-strip.jpg`, `pan-handover-strip.jpg` |
| Photo (grown face) | post-0109 | 175×188 (162×174 at rest, ×1.08 for the overshoot) | `unfold-photo-strip.jpg`, `featured_live=0` |
| Video (grown, live) | post-0118 | 136×242 (126×224 at 9:16) | `unfold-video-strip.jpg`, `featured_live=1` |

The HUD (`MAPICONHUD` lines in `sim-hud*.log`) shows main-thread frame p95 at 16.67 ms on the simulator's 60 Hz,
in every 2 s window while the featured post is a text bubble (16 windows), a photo (15) or a playing video (6).
The 150 ms windows are the app's launch, before any featured post. Device numbers are the owner's.

## The neighbours make room
- The layout tests are in `tests-final.log`:
  - `PlacementRoomTests`: no centre lies in the grown view's room; neighbours are nudged out rather than hidden;
    they go back to their resting slots once the room goes; the featured face keeps its slot.
  - `MapFacesRoomSpringTests`: on the model's springs, out and back, with the slots checked once they rest.
- `tests-mutation-no-keepout.log`: the same suites with the room's keep-out switched off. Every room test fails (7 issues).
- `featured-room … covered=0` at every rest of every run, with up to 73 faces around.

## The hero
- **From a plain face** (`-map-no-featured -maps-open-first-pin -maps-demo-grab 2`): `hero-face-open-strip.jpg` and
  `hero-face-close-strip.jpg`. The card takes off from and lands on the face's circle. `sim-hero-face.log` reads
  `resting_corner=24.0` for the 48 pt face; it was the media tile's 22.4 before.
- **From the featured photo** (`-map-faces-featured-open -maps-demo-grab 2`): `hero-featured-open-strip.jpg` and
  `hero-featured-close-strip.jpg`. It leaves from the grown card and lands back on it, unchanged (`from=preview`, 22.4).
- The hero strips are from the build before the face twin and the overshoot margin. Neither touches the hero.
  The final build's logs read the same corners.

## The films (not in git: `$S/cap2629/`, 640 px)
`film.mp4`, `room.mp4`, `hero-face.mp4`, `hero-featured.mp4`, and the 0.1× clips:
- `film-slow-11.4.mp4`: the text unfold at rest;
- `film-slow-19.8.mp4`: the fold and the unfold while the map pans;
- `film-slow-21.4.mp4`: the video unfold;
- `room-slow-13.9.mp4`: the photo unfold among 1,500 faces.

## Builds and tests
- `builds.log`: the app in Debug and in Release for the simulator (Xcode 27.2, locally), both succeeded.
- `tests-final.log`: the Maps suites this change touches or adds, 210 tests in 36 suites, all passed
  (build-for-testing first, then test-without-building).
