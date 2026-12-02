# The packed faces' rounded tile (#2673)

Captures and logs for the media faces drawn as the app's rounded tile (`AvatarShape.roundedTile`, the super-ellipse 2.6) instead of a square with circular corners. Simulator: iPhone 18 Pro, iOS 27.2, `-mock-auto-login -select-tab 0 -idle-calm-off -map-engine-mapbox -map-packed-markers`, the launch view over Paris.

| File | What it shows |
|---|---|
| `face-zoom-before-after-mapkit.jpg` | One media face, ×3. Left: before (`develop`, the rounded square: straight sides, circular corners). Middle: after (the tile: the sides bulge, with no straight run). Right: the same post's MapKit marker (`PinCardView.mediaShape`), the same curve. |
| `before-light.jpg`, `after-light.jpg`, `before-dark.jpg` / `after-dark.jpg` | The launch view before and after. Every face is on the same pixels; only the media faces' outline changes. The "before" frames are #2670's (a `develop` map, same launch view). |
| `mapkit-light.jpg` | The MapKit engine, same place, for the tile's look. |
| `sim-budget-*.log` | The budget run below (`MAPFACES phase=` lines). |

## The budget (simulator, 1,500 synthetic faces)
`-map-faces-run -map-faces-synthetic 1500` (#2628's run). This build was run twice with the mixed faces (media tiles + circles, `shapes=c:133,s:60` at rest) and twice with `-map-face-circles` as the same-build reference: the circles' outline is unchanged by #2673.

| Phase | Frame p95, tiles (ms) | Frame p95, circles | GPU p95, tiles | GPU p95, circles |
|---|---|---|---|---|
| pan (z12) | 18.04 / 18.31 | 17.47 / 17.68 | 0.38 / 0.42 | 0.45 / 0.43 |
| zoom reflow | 19.34 / 19.21 | 18.85 / 18.51 | 0.40 / 0.41 | 0.39 / 0.39 |
| globe turn (z2) | 17.71 / 17.99 | 18.31 / 17.54 | 0.53 / 0.47 | 0.53 / 0.54 |
| globe ↔ Mercator | 23.17 / 21.51 | 20.17 / 21.06 | 0.59 / 0.60 | 0.59 / 0.59 |
| rest | no frame drawn | no frame drawn | – | – |

- **The GPU time is level:** the super-ellipse's `pow`s in the fragment shader cost nothing measurable (0.38–0.60 ms p95 either way).
- **Frame p95** is the main thread's (placement and Mapbox), and it is within about half a millisecond, inside the run-to-run spread (the switch phase spreads 1.6 ms between two runs of the same build).
- **Against #2648's runs** (squares 17.77 / 17.34 pan, 17.91 / 17.99 zoom, 17.37 / 17.27 globe, 20.82 / 20.19 switch, `dev/map-2648/README.md`): today's circles-only reference is itself 0.2–0.9 ms higher on this machine, so that is the like-for-like comparison.
- **Placement** is the same code (the collision shape is unchanged).
