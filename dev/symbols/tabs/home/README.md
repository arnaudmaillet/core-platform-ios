# core.home: the Home tab's glyph (#2617)

The owner's house, crossed by a road with a side street, replaces their folded map (`core.map`, #2413) as the first tab's glyph, and the tab is called **Home** (it was Explore). The screen behind it is unchanged: the map.

| Symbol | `AppSymbol` | Layers |
|---|---|---|
| `core.home` | `.home` | 0: outline |
| `core.home.fill` | `.homeFill` | 0: the house solid, the road and the street knocked out |
| `core.home.badge` | `.homeBadge` | 0: outline; 1: the badge |
| `core.home.badge.fill` | `.homeBadgeFill` | 0: filled; 1: the badge |

The map's four symbolsets and `dev/symbols/tabs/map/` are gone. `TabGlyph` was their only reader.

⚠️ **The badge variants are needed although Home counts nothing.** `TabGlyph.draw` lays the plain glyph out in the badge variant's box, so a tab's glyph never jumps when its badge comes and goes (the owner, 2026-10-15). Without a badge variant there is no box.

## The source (`source/`)
- `accueil-route-rue.svg`: the outline, on a 64 grid. It has three paths:
  - the house's centre line, a rounded pentagon (roof peak r 7, shoulders r 8, bottom corners r 12), stroked at 5 with round joins;
  - the road (an S curve from the left wall to the right wall) and the side street (straight down from the road to the floor), stroked at 5 with butt caps;
  - eight fillet pieces, r 3, where the road and the street meet the walls and each other.
- `accueil-route-rue-plein.svg`: the fill. The same house, solid, with the road and the street carried past the walls and knocked out, and the same fillets.
- `accueil-apercu.png`: the owner's preview of both faces at three sizes.
- Not the source: the owner's earlier `accueil-route.svg` and `accueil-route-plein.svg`, without the side street.

## How it is drawn (`source/gen-home.swift`)
1. **Nothing to trace.** The paths are read from the two SVGs at run time and taken as they are, as the magnifier's were (#2456).
2. **The set's weight.** The wall is stroked at 7.5 template units, a main tab bar glyph's (the owner, 2026-12-03, #2693; the set's other glyphs are 6.4): 4.55 drawing units at this scale, against the owner's 5.
   - The road and the street keep the owner's ratio to the wall, which is **1**: the owner drew all three at 5 in `accueil-route-rue.svg`. #2617's body says 6 for the wall and 5 for the road (5 : 6). Those are the weights of the earlier `accueil-route.svg`, not of the source. `ROAD=0.833` regenerates at 5 : 6.
3. **One contour.** The strokes are welded by a union, and the fillets are rebuilt at the new weight the way the owner built them: each an arc of r 3, tangent to a road's edge and to the **straight** line of the wall it meets (or to the other road).
   - Where the road meets a wall's rounded corner (bottom left, top right), the owner's arc stays tangent to the straight line, and the lower-left room keeps its pointed tip. A true fillet against the curve (a plain closing) would blunt it.
   - At the owner's own weight, the rebuilt faces match the owner's files to within 1 unit² (outline: 1.0 of 1,024; fill: 0.7 of 1,617, the rounding of the owner's two-decimal coordinates). The generator prints the check.
4. **The fill comes from the outline's geometry.** Its silhouette is the outline's outer edge, so selecting the tab never moves or resizes the house (the set's "no jumps" rule). The road and the street are cut through it as gaps of the road's width that run past the walls, and the ink's corners at the gaps are rounded as the owner's are (r 3, tangent to the straight walls).
5. **Size and place.**
   - **1.65 template units per drawing unit**, so the house is 77.4 × 79.0 units.
   - It meets the size guards:
     - `AppSymbolSizeTests`: 119 against the system's `house` 124 at 100 pt (−4 %);
     - `TabGlyphTests`: the height of `core.chats` at the bar's 17 pt;
     - `TabFacesTests`: the height of the guest's gear.
   - At 1.6 it stood 6.5 % under `house`, close to the guard's 8 %.
   - The template is the set's (the shared `owner-trace` writer): three masters with one outline, a 4-unit side margin (#1566), and the box's middle on the cap height's middle.
   - Every variant is placed by the plain house's box.

## The badge
- It has the set's final size and gap, as `core.chats.badge` has: r 11.6, gap 4.27 units.
- Layer 1 is `hierarchical-1:secondary`, drawn in `TabGlyph.badgeTint`. The cut ends are round.
- It sits on the 45° ray of the roof's right shoulder: the shoulder's arc, centre (45.5, 25.2), r 8 in the drawing.
- ⚠️ **Shipped: `clear`**, pushed out along that ray until the gap only touches the wall's outer edge. The roof keeps its shoulder.
  - The other placement, **`set`**, puts the badge on the shoulder's centre line, where the other tabs put theirs on their corner. At 17 pt it takes the whole shoulder: the roof's slope stops short, the house is open at the top right, and the road's right end stands loose. The roof no longer reads as a roof.
  - The cost of `clear` is the same as the map's: the badged glyph is 95.4 units wide against the plain 77.4 (the map's grew 18.3). The plain house is drawn in that box, on its leading edge, so in the bar it sits about 2.5 pt left of its label's centre, as the map did.
- Each placement is one argument away: `gen-home.swift … clear` (the default) or `… set`.

## Previews (`previews/`)
- `board.png`: the PR's board:
  - the owner's preview beside the four symbols;
  - the two badge placements, large and at 17 pt, light and dark;
  - the bar row `[ Home · Messages · Profile ]` at 17 pt, light and dark, with Home selected and not, each tab's plain glyph drawn in its badge variant's box as `TabGlyph` draws it.
- `core.home*.png`: the generator's own thumbnails.
- `sim-bars.jpg`: the bar in the simulator (iPhone 18 Pro, iOS 27.2, mock app), member and guest, light and dark, Home selected and another tab selected (Messages for a member, Settings for a guest).
- `sim-<member|guest>-<light|dark>-<home|other>.jpg`: the same eight captures, whole screen.

## Regenerate
```bash
cd source
X=../../../../../Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets
../../../owner-trace/run.sh gen-home.swift ../../../template-head.svg $X ../previews clear
# The board: the shipped catalogue plus the `set` badges as core.home.set.*, compiled as one bundle.
rm -rf /tmp/home && mkdir -p /tmp/home/set && cp -R $X /tmp/home/Symbols.xcassets
NAME=core.home.set ../../../owner-trace/run.sh gen-home.swift ../../../template-head.svg /tmp/home/set /tmp/home set
cp -R /tmp/home/set/core.home.set.badge*.symbolset /tmp/home/Symbols.xcassets/
../../../owner-trace/compile.sh /tmp/home/Symbols.xcassets /tmp/home
swift render-board.swift /tmp/home accueil-apercu.png ../previews/board.png
swift ../../../owner-trace/size-check.swift /tmp/home core.home=house core.home.fill=house.fill
```

## Known limits
- **One outline, three masters**, as the rest of the set: the stroke does not thicken with `.bold`.
- No Draw-On annotations.
- The owner judges it on a device: whether the house reads at the bar's size, and whether selecting it jumps.
