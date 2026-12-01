# core.friends: a friend's mark (#2603)

The owner's two people, after a friend's name on every host that wore the avatar's relation badge (the person pill, a post's author band, a text post's caption row, the inbox rows, the message requests, the profile header), and on the map's Friends filter and the profile menu's Friends Filter. It is traced from the owner's 64 px filled drawing, `source/friends-fill-owner.png`; there is no outline drawing, so the outline is built from the fill.

| Symbol | `AppSymbol` | From |
|---|---|---|
| `core.friends.fill` | `.friendsFill` | the drawing, traced |
| `core.friends` | `.friends` | built from the fill (the map's Friends filter, unselected) |

## How it is drawn (`source/gen-friends.swift`)
1. **The four parts are traced as drawn** (ink 58 × 46 px at (2, 10)): the front person's head and shoulders at the bottom left, the other's at the top right.
2. **The heads are true circles**, each on its trace's centre, with its trace's area (r 9.9 px both).
3. **The front shoulders are an even oval**: the drawing's ink there, averaged with its mirror image about the oval's middle.
4. **The gap is kept and made even**: measured on the trace (4 px), everything of the back shoulders closer than that to the front oval is cleared.
5. **The outline is built from the fill**, as the megaphone's (#2415): each part outlined inward at the set's 6.4 units.
6. **Size: 1.6 units per drawing pixel**, as tall as `person.2.fill` at 12 pt semibold (`AppSymbolSizeTests`). The ink's centre of mass is placed on the cap height's middle, which stands the shoulders on the baseline.

After a name, `FriendsNameLabel` draws it from the name's own font at the small scale: its ink about the name's cap height (`FriendsNameLabelTests`).

## The outline, for the owner
One site draws the outline: the map's Friends filter at rest (and the profile menu's Friends Filter row). If it doesn't hold, those sites take the fill in both states.

## Previews
- `board.png`: the drawing, both symbols large, and both after a name at 13, 15 and 17 pt in the accent, light and dark (`source/board-friends.swift`).
- `previews/sheet.png`: both beside `person.2.fill` / `person.2` at 12, 17, 22 and 34 pt and three weights (`../owner-trace/render-sheet.swift`).
- `previews/traced-over-fill.png`, `previews/derived-outline-over-drawing.png`.

## Regenerate
```bash
cd source
../../owner-trace/run.sh gen-friends.swift ../../template-head.svg \
  ../../../../Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets ../previews
cd ../../owner-trace
./compile.sh ../../../Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets /tmp/symbols
swift size-check.swift /tmp/symbols core.friends.fill=person.2.fill core.friends=person.2
swift render-sheet.swift /tmp/symbols ../friends/previews/sheet.png "core.friends" \
  drawing=../friends/source/friends-fill-owner.png pair=core.friends.fill:person.2.fill pair=core.friends:person.2
swift ../friends/source/board-friends.swift /tmp/symbols ../friends/source/friends-fill-owner.png ../friends/board.png
```

## Known limits
- One outline, three masters, as the rest of the set: the stroke does not thicken with `.bold`.
- The owner judges it on a device after the merge.
