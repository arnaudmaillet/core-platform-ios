# The map under load (#3128)

Three levels. The first runs in CI; the other two are run by hand, when the map, the reader or the playback changes in a way that could cost frames.

| Level | Answers | Runs | Fails a pull request |
|---|---|---|---|
| 1. Counters | Does anything pile up, or draw for nothing? | Every pull request that touches the map, the reader or playback | Yes: on counts, never on a duration |
| 2. Crowd | Does a frame cost the faces drawn, or the posts received? | By hand, simulator or device | Only its counted half (`MapFrameWorkTests`) |
| 3. Endurance | Does the map keep its first minute's frame rate for 15 minutes? | By hand, Release, on an iPhone | No |

## Level 1: the counters

`LiveCensus` (CoreNavigation / `Instrumentation`) is the one owner of the counts. An object that must not pile up registers a source; the tests, the journey's log and the debug dashboard ("Live objects") read the same numbers. It is compiled in Debug, and in Release with `LOAD_SUITE` only.

- Maps: `MapHeldObjectsTests`, `MapStillFramesTests`, `MapFrameWorkTests`, `MapScreenReturnTests`, `MapLoadCachesTests`, `MapWholePicturesTests`
- Feed: `PlayersHeldOverManyOpensTests`

They drive the real scene, model, marker store and renderer without a map view, on a clock they hold.

## Level 2: the crowd

The mock serves N posts in one view, and the map pans and zooms over them once:

```sh
xcrun simctl launch --console-pty booted cn.wynn.core-platform-ios \
  -mock-auto-login -map-load-crowd -maps-mock-posts 10000 -map-load-label crowd-10000 | tee crowd-10000.log
python3 -I dev/performance/map-endurance.py crowd-10000.log
```

Run it at 100, 1000, 5000 and 10000. `Posts walked to draw a frame` and `Faces' own code a frame` must stay level from 1,000 up: the faces drawn are capped (300 faces, 600 dots).

The images held follow the faces drawn too (#3166): `markers.sheets` and `markers.covers` stay under `faces.placed` plus the 12 spares of `MapWholePictures`, whatever the number of posts. The line gives the footprint at the end (`memory`) and its peak since the launch (`memoryPeak`), in MB: the peak differs from run to run, so take several.

On an iPhone, use the Release build below: it carries the mock's preview sheets and places (`LOAD_SUITE`), without which no marker wears a sheet and the figures are too low.

## Round the globe

`-map-load-globe 2` turns the globe half-way round and back for two minutes (#3238). Each stop brings a viewful of posts at once, which neither the crowd nor the journey does. Read `Longest turn given to posts coming or going` (`postsBlock`), beside `postsCame` in the line: a frame has 8.3 ms at 120 Hz. Run it a second time with `-voice-posts -channels`.

## Level 3: the endurance journey

`-map-load-journey 15` plays the same lap once a minute through the map's own gesture and opening paths: pans and zooms over Paris, a rest on a clip, a rest on a post with no moving picture, a rest untouched, two posts opened and closed, one of ten cities. One JSON line a minute goes to the console and to `Documents/map-endurance`.

The cities change for ten minutes, then repeat. **What the counters still gain after minute 11 is held for nothing.**

### Build it

Release with the suite's code in it. In the worktree to measure:

```sh
zsh Scripts/mapbox-token-xcconfig.sh        # a device only: a simulator never carries the token
xcodebuild build -project core-platform-ios.xcodeproj -scheme core-platform-ios -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath <a folder> -allowProvisioningUpdates -skipMacroValidation \
  CODE_SIGN_ENTITLEMENTS=core-platform-ios-device-debug.entitlements \
  'OTHER_SWIFT_FLAGS=$(inherited) -D LOAD_SUITE'
```

The app is `Build/Products/Release-iphoneos/core-platform-ios.app` in that folder, bundle id `cn.wynn.core-platform-ios.demo`: it stands beside the Debug app.

### Run it

Same conditions each time, or two runs do not compare: the phone cool (off its charger for 20 minutes), unplugged, above 50 % of battery, Low Power Mode off, the same brightness, Wi-Fi on, other apps closed, lying flat, untouched for the 16 minutes. The ring switch and the volume choose heard or muted: note which.

```sh
UDID=<the iPhone>                            # xcrun devicectl list devices
APP=cn.wynn.core-platform-ios.demo
xcrun devicectl device install app --device $UDID <the .app>
xcrun devicectl device process launch --device $UDID --terminate-existing $APP -- \
  -mock-auto-login -voice-posts -channels -map-load-journey 15 -map-load-label after
```

Launched without `--console`, the cable can be pulled out at once (a charging phone is a warmer phone). When the map has stopped moving for a minute, plug it in and fetch the files:

```sh
xcrun devicectl device copy from --device $UDID --domain-type appDataContainer --domain-identifier $APP \
  --source Documents/map-endurance --destination ./map-endurance
```

### Read it

```sh
python3 -I dev/performance/map-endurance.py RUN.jsonl                        # what grew in one run
python3 -I dev/performance/map-endurance.py BEFORE.jsonl AFTER.jsonl         # two builds
python3 -I dev/performance/map-endurance.py BEFORE.jsonl AFTER.jsonl --html curves.html
python3 -I dev/performance/map-endurance.py AFTER.jsonl --reference          # a row for the table below
```

| What the curve shows | What it means | Next |
|---|---|---|
| Frame rate falls, thermal level rises, counters level | Heat: the map asks too much all the time | Look at the still lines (`Frames drawn, still`) and GPU time a frame |
| Frame rate falls, thermal level flat, a counter climbs | Accumulation: that counter names the owner | Its `LiveCensus` source |
| Frame rate falls, both flat | Neither: something not counted yet | Time Profiler, below |
| Memory climbs, counters level | Held outside the counted objects | Allocations, mark a generation each minute |
| Frame rate level | The build passes | Add its row below |

Then the short test that separates the two causes on any build: **when it lags, kill the app and open it again at once.** Smooth again: something had piled up in the app. Still slow: the phone is hot, wait ten minutes and it comes back.

### The runs #3128 asks for

One run each, everything else the same:

| Question | Runs |
|---|---|
| Did the fixes work? | branch `feat/load-suite-3128`: its first commit, the suite alone (`before`), and its tip (`after`) |
| Is it new since `develop` of 2026-12-23 (269c4a282)? | that commit with the suite's commit cherry-picked on it (one conflict, in `MapFacesModel.swift`), the tip |
| Voices | with and without `-voice-posts` |
| Video heard or muted | ring switch on, ring switch off |
| Every country open, or the economy | with and without `-economy`, in a build that has that flag |

### When a curve is not enough

Two traces, once in the first minute and once when it lags, Release, same place on the map, 20 s each:

```sh
xcrun xctrace record --device $UDID --template 'Time Profiler' --attach core-platform-ios --time-limit 20s --output cold-time.trace
xcrun xctrace record --device $UDID --template 'Metal System Trace' --attach core-platform-ios --time-limit 20s --output cold-metal.trace
```

A function heavier in the second Time Profiler than in the first is work that grew. The same functions, each slower, is a throttled chip.

## Reference numbers

First minute / last minute, Release, iPhone. Add a row with `--reference`; never compare across models or iOS versions.

| Date | Build | iPhone | iOS | Configuration | Minutes | Moving, fps | Slowest 1 %, ms | Main thread, ms/s | GPU a frame, ms | Still, clip, fps | Still, no clip, fps | Still, untouched, fps | Memory, MB | Thermal | What rose |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|

No run yet: the first one is #3128's, on the owner's iPhone.
