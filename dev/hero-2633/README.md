# Opening hero onto a fitted page (#2633)

Shot on the iPhone 18 Pro simulator (iOS 27), mock account, default MapKit engine, Debug build.
Each strip is 20 fps, read left to right and top to bottom. The films stay out of git.

## How the strips were made
- **Map:** `-select-tab 0 -maps-wide-region -maps-no-clustering -maps-open-post <id> -feed-cold-open 120`.
  `-feed-cold-open` forces the path a first open takes: the tapped post is not held yet, and it lands 120 ms after the tap, in the middle of the flight.
  Without the switch, a post is cold whenever no viewport warm reached it. In a scan of the map without it, 7 of the 8 non-9:16 photo posts opened cold.
- **Profile grid:** `-open-profile prof-1 -profile-open-post 1`, with the same switch.

## Posts
| Shape | Post | Page |
|---|---|---|
| Portrait 3:4 (900×1200) | `post-0088`, "Sunday market haul", Quinn Abara (the reported post) | fitted, blurred ground |
| Square (1080×1080) | `post-0019` | fitted, blurred ground |
| Landscape (1200×723) | `post-0034` | fitted, black bands |
| 9:16 clip | `post-0004` | fills |
| Near-square clip (792×720) | `post-0022` | fitted, black bands, live video |

## Before (develop, 293e4bee9)
- `before-map-portrait.jpg`, `before-map-square.jpg`, `before-map-landscape.jpg`: the window grows with the picture filling it, zoomed and cropped. Once it has landed, the picture jumps to the page's fitted layout in one frame, the same jump as the owner's device frames.
- `before-profile-portrait.jpg`: no jump. A grid hands its own posts to the feed, so the page knows its shape at take-off and the flight is a page window from the start. **The jump is specific to cold opens, and today only the map opens a hero onto a post the page has not loaded.**

## After
- `after-map-portrait.jpg`, `after-map-square.jpg`, `after-map-landscape.jpg`: the flight lands filling as before. The landing cover then becomes a page window, and its crop opens onto the page's fitted picture and ground. The cover is dropped onto an identical page: no jump.
- `after-map-clip.jpg`: the same with a playing clip. The video keeps playing through the settle and is handed to the page.
- `after-map-916.jpg`: a 9:16 page fills, so nothing changes.
- `after-profile-portrait.jpg`: a warm opening, unchanged (it was already framed).
- `after-map-portrait-close.jpg`: a scripted grab closing the page opened cold. The closing carries the page as laid out, unchanged.
