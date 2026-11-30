# #2628 evidence: packed faces in Metal

Captures and logs for the packed faces behind `-map-packed-markers` (epic #2607, step 9).
The films stay out of the repository; the strips here are cut from them.

## The scripts
- `cap.sh`: simulator runs (`install`, `run <name> <secs> [args]`, `REC=1` films).
  Every run passes `-mock-auto-login -select-tab 0 -idle-calm-off -map-engine-mapbox -map-packed-markers`.
- `dr.sh`: unattended runs on the owner's iPhone. It never uninstalls the app.

## The instruments (DEBUG)
- `-map-faces-synthetic <n>`: n extra faces with drawn pictures, three in four around Paris and the rest over the world.
- `-map-faces-sweep`: holds at zooms 9, 10.5, 12, 13.5 and 15 over Paris, then turns the globe at zoom 1.6.
  Each hold logs `MAPFACES sweep=… overlaps=… past_horizon_drawn=…`, read from the layout model.
- `-map-faces-run`: the budget run, in five phases: rest, pan, zoom reflow, globe turn, globe ↔ Mercator switch.
  Each phase logs one `MAPFACES phase=…` line with its frames, frame p95, CPU and GPU ms, and placement ms.
- `-map-icon-hud-log`: the HUD's line gains the faces' columns, and every face tap logs `MAPFACES tap … latency_ms`.

## The files
| File | What |
|---|---|
| `sweep-zoom-strip.jpg` | The simulator, 600 synthetic faces plus the mock's, at zooms 9 → 15. |
| `sweep-globe-strip.jpg` | The globe at longitudes 2, 60, 120, −170 and −90: nothing past the limb. |
| `sim-sweep.log` | Each hold: `overlaps=0` and `past_horizon_drawn=0` at every step. |
| `film-pan-strip.jpg`, `film-zoom-reflow-strip.jpg` | Frames from the 1× film of the pan and the zoom reflow. |
| `sim-budget.log` | The budget run on the simulator. Its GPU numbers are the simulator's, not a phone's. |
| `hero-open-grab-close-strip.jpg`, `sim-hero.log` | The hero, opened from a face and closed by a scripted grab. It lands on the face's 48 pt frame. |
| `sim-tap.log` | Taps injected on the simulator, from the touch's lift to our handler. |
| `sim-a11y.log` | `-maps-a11y-dump`: one element per face, and dots grouped by area. |
| `device-budget.log` | The owner's iPhone, 2026-11-30: `-map-faces-run` with `-map-faces-synthetic 1500` (300 faces placed). |
| `device-baseline.log` | The same path with only the mock's markers (10–47 faces), for the faces' own cost. |
