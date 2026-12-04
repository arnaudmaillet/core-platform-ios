# core.comment: the owner's lined speech bubble (#2674)

The owner's speech bubble with two lines inside is the comment glyph: every glyph that means comments. `AppSymbol.comment` / `.commentFilled` and `PostActionSymbol.comments` / `.commentsFilled` resolve it (the post's action rows and column, the comments' empty state and placeholder, the post card menu, list rows), and so do Settings' "Who Can Comment" and "Comments on Media" rows. It replaces Phosphor's `chat-teardrop-text` (#1128).

| Symbol | Face |
|---|---|
| `core.comment` | the ring and the two lines |
| `core.comment.fill` | the filled bubble, the two lines knocked out |

## The drawing (`source/`)
- `commentaire-a-lignes.svg`: the outline, on a 64 grid. One even-odd path holds the bubble's outer edge and its inner edge:
  - the outer edge is a soft squircle of arcs (about 8.4 to 55.6 wide, 10.2 to 53.2 tall), with a small tail at the bottom, left of centre (between x ≈ 16 and 36);
  - the inner edge is the same squircle 5 units in. It has no notch for the tail, so the tail is solid ink.
  
  A second path holds the two lines, `M21 25H43M21 35H35`, stroked at 5 with round caps.
- `commentaire-a-lignes-plein.svg`: the fill. The same outer edge, with the same lines knocked out through a mask.
- `commentaire-apercu.png`: the owner's preview. It shows both faces large, then at small sizes beside the house and the Messages bubble.

## The recipe (`source/gen-comment.swift`)
The owner's vectors are taken as they are, with the shared SVG reader (`../owner-trace/README.md`), as for the house (#2617) and the Messages bubble (#2643). Nothing is traced.

1. **The scale:** 1.7 template units per drawing unit. The bubble then stands as tall as the system's `ellipsis.message` at 12 pt semibold, as Phosphor's glyph did (`AppSymbolTests`' size pairs). A swap never grows the line it sits on.
   - `size-check.swift` gives 14.00 against 14.00 pt at 12 pt for both faces, and −1.7 % (outline) and −0.9 % (fill) at 100 pt.
2. **The set's weight (the owner's choice, 2026-12-02):**
   - **The ring:** 6.4 template units, the weight of `core.heart` and the owner's icon family (#2693; the owner's choice of 2026-12-02). That is 3.76 drawing units at this scale, where the owner's 5 would be 8.5 units.
   - **The outer edge stays the owner's.** The inner edge is the owner's inner squircle, grown all round by the difference (5 − 3.76), so the ring is even everywhere.
   - **The tail stays solid ink, as in the drawing:** the inner edge never enters it. The owner asked for exactly this, after a render of both weights.
   - **The lines take the ring's weight**, as in the drawing (both 5 there): the owner's centre lines, round caps.
3. **The fill comes from the outline's geometry:** its outer edge, with the lines knocked out where the outline draws them. Both faces share one box, so a swap never moves the bubble.
4. **At the owner's own weight** (`RING=5`), the rebuilt faces are the owner's files to 0 units² (outline 933, fill 1,566).
5. Every curve is split at its extremes (`splitAtExtremes`), so the compiled image is the ink's size.

## Regenerate
```bash
cd dev/symbols/comment/source
../../owner-trace/run.sh gen-comment.swift ../../template-head.svg \
  ../../../../Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets ../previews
cd ../../owner-trace
./compile.sh ../../../Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets /tmp/symbols
swift size-check.swift /tmp/symbols core.comment=ellipsis.message core.comment.fill=ellipsis.message.fill
```

## Previews (`previews/`)
- `row-before.png` and `row-after.png`: the action row (heart, comment, star, send, repost) at 17, 22 and 28 pt, light and dark, before (Phosphor's teardrop) and after.
- `states.png`: the outline and the fill beside the heart's, at 17, 22 and 34 pt.
- `beside-messages.png`: the comment beside the Messages bubble (`core.message`), which also has a line inside, at the tab bar's 17 pt, the action row's 22 and 28.
- `system-pair.png`: beside the system's `ellipsis.message`, at 12, 17 and 22 pt semibold.
- `core.comment.png` and `core.comment.fill.png`: each face large, from the generator.
