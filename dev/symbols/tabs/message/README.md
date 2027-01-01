# core.message: the Messages glyph (#2643)

The owner's speech bubble, one round bubble with a soft point centred under it and one rounded "fold" stroke inside, is the Messages glyph: the tab, Profile's Message button, and every glyph that means messages or a conversation. It replaces the two bubbles of before (`core.chats`, `chats-teardrop`, #1191).

The owner checked the first drawing (three dots) on a device ("c'est bien"), then revised it on 2026-12-02: the dots became the fold, the tail a softer point, and (a second edit) the outline's point solid ink. The ring's weight and the badge placement they accepted are kept. **The comment glyph is not concerned**: a post's comments keep `core.comment` (`PostActionSymbol.comments`).

| Symbol | `AppSymbol` | Layers |
|---|---|---|
| `core.message` | `.message` | 0: the ring and the fold, at the set's 6.4 |
| `core.message.fill` | `.messageFill` | 0: the bubble solid, the fold knocked out, at 6.4 |
| `core.tab.message` | `.tabMessage` | the main tab bar's outline, at 7.5 |
| `core.tab.message.fill` | `.tabMessageFill` | the tab bar's fill, at 7.5 |
| `core.tab.message.badge` | `.tabMessageBadge` | 0: outline, cut round the badge; 1: the badge |
| `core.tab.message.badge.fill` | `.tabMessageBadgeFill` | 0: filled, cut round the badge; 1: the badge |

**Two weights (the owner, 2026-12-07, #2777).** The main tab bar keeps 7.5 beside the house (2026-12-03, #2693), so `TabGlyph.messages` draws `core.tab.message` in its four states. Everywhere else, `core.message` takes the set's 6.4, as the glyphs beside it: at 7.5 it read heavier than its neighbours. The badged faces are the tab bar's only.

`core.chats`'s four symbolsets, its `AppSymbol` cases and `dev/symbols/tabs/chats/` are gone.

## Where it is drawn
- **The Messages tab**: `TabGlyph.messages`, in its four states, `core.tab.message` at 7.5. Since #3258 the tab never draws the badge variants: it cuts its count into the plain glyph (`TabCountBadge`). They still give every face its box, and the count and Profile's dot their place and size.
- **Profile's Message button** beside Follow (`ProfileRelationToolbar`).
- **The sites that drew a system message glyph**, each by name through the app's catalog (`UIImage.symbol(named:)` or `AppSymbol.image`, since `UIImage(systemName:)` never finds a custom symbol):
  - the guest's Messages page (`MessagesTabCoordinator.show(member:)`);
  - the empty inbox, "No conversations yet" (`ConversationListViewController`);
  - the empty conversation, "No messages yet" (`ConversationThreadViewController.emptyPageCopy`);
  - the suggestions' "Message" action (`SuggestionsViewController`);
  - the map's pill menu, Message (`MapSubFilterMenu`);
  - Settings: "Messages and Mentions" (`FamilyAndTeensViewController`) and the Messages row of Storage (`StorageSettingsViewController`);
  - the lens lab's sample tab bar (DebugTools).
- No site ignores the image: every one of them shows the owner's bubble.
- `OwnedSymbolGuardTests` (RepoGuards) now bans `"message"`, `"message.fill"` and `"bubble.left.and.bubble.right"` at a call site. `"bubble.left"` stays allowed: "Who Can Comment" is a comment's glyph.

## The source (`source/`)
- `message-trait-pli-contour.svg`: the outline, on a 64 grid. One even-odd path: the bubble's outer edge, an ellipse (rx 26.4, ry 20.9, centre (32, 30.114)) with a soft point centred under it (its tip an arc of r 5.186), and the inner edge, a plain ellipse (21.4 × 15.9, a 5-unit ring) with no notch, so the outline's point is solid ink. A second path, the fold: an elliptical arc (rx 10.5, ry 5) from (24.241, 33.483) to (39.759, 33.483), stroked at 5 with round caps.
- `message-trait-pli.svg`: the fill. The same outer edge, the same fold knocked out through a mask.
- `message-trait-pli-1024.png`, `message-trait-pli-contour-1024.png`: the owner's renders.
- `previous/`: the first drawing, with three dots (`message-patte-centree*.svg`, its renders and `message-apercu.png`), which the owner checked on a device before revising it. Kept for the history; nothing reads it.

## How it is drawn (`source/gen-message.swift`)
1. **Nothing to trace.** The paths are read from the two SVGs at run time and taken as they are, as the house's were (#2617). The SVG reader is now the shared one (`owner-trace/OwnerTrace.swift`, `svgPath`), which reads elliptical arcs too; the house regenerates byte for byte with it.
2. **The set's weight.** The ring is 6.4 template units wide for `core.message` (the set's, 2026-12-07, #2777: 3.76 drawing units at this scale) and 7.5 for `core.tab.message`, a main tab bar glyph's (the owner, 2026-12-03, #2693: 4.41 drawing units), against the owner's 5. The recipe picks the weight by `NAME`.
   - At this scale the owner's 5 is 8.5 units, **heavier** than its neighbours at 17 pt, not lighter (the board's § 3 shows both). The ring takes the set's weight, as the house's wall did.
   - **The outer edge stays the owner's.** The inner edge is the owner's inner ellipse with its radii grown by the difference (5 − 3.76): still a plain ellipse (22.64 × 17.14), built as the owner built theirs (the outer radii less the ring). The point stays solid ink.
   - **The fold takes the ring's weight**, as in the drawing (both 5 there): the owner's centre line, stroked at 3.76 drawing units with round caps, where the drawing puts it.
   - At the owner's own weight, the rebuilt faces are the owner's files: the fill 0 units² apart (of 1,670), the outline 0.7 (of 803), the two Bézier approximations of the same inner ellipse.
3. **The fill comes from the outline's geometry**: the outline's outer edge, with the fold knocked out where the outline draws it. Selecting the tab never moves or resizes the bubble.
4. **Size and place.**
   - **1.7 template units per drawing unit**, so the bubble is 89.8 × 77.5 units.
   - It meets the size guards:
     - `AppSymbolSizeTests`: 14 pt against the system's `message` 14 at 12 pt semibold; at 100 pt, −0.8 % against `message` and level with `message.fill`;
     - `TabGlyphTests`: 26 pt tall at the bar's 17 pt, the house 27 (−3.7 %);
     - `TabFacesTests`: the gear 27, within 3 pt.
   - The template is the set's (the shared `owner-trace` writer): three masters with one outline, a 4-unit side margin (#1566), and the box's middle on the cap height's middle. Every variant is placed by the plain bubble's box.
   - ⚠️ **Every curve is split at its extremes** (`splitAtExtremes`, `owner-trace`) before it is written. The symbol compiler sizes a glyph's image by its control points, and the ellipse's arcs, cut anywhere by the booleans, reached past its edge: the plain bubble's image was 126 × 120 at 100 pt against its badged variant's 124 × 115, which broke "one box for both states". Split, all four are the ink's size (28 × 26 at the bar's 17 pt).

## The badge
- It has the set's size and gap: r 11.6, gap 4.27 units. Layer 1 is `hierarchical-1:secondary`, drawn in `TabGlyph.badgeTint`. The cut ends are round.
- It sits on the bubble's 45° point: where the outer ellipse's normal points up and to the right, (52.70, 17.14) in the drawing.
- ⚠️ **Shipped: `set`**, the badge on the ring's centre line at that point, as the other tabs put theirs on their corner (and as `core.chats.badge` sat). Its clearance cuts the ring's top right; it stays 7.8 drawing units clear of the fold (the generator stops if it ever touches it).
  - At 17 pt the bubble still reads: the ring keeps its left, its bottom and the point, and the fold is whole.
  - The badge stays **inside the plain bubble's box**, so the badged image is the plain one's size (`TabGlyphTests.aTabsBadgeStaysInItsGlyphsBox`). The plain glyph is drawn centred over its label in every state.
  - The other placement, **`clear`**, pushes the badge out along the same normal until its gap only touches the outer edge. The ring stays whole, but the badged glyph grows to 102.9 × 86.8 units (31 × 29 pt at the bar's size, against 28 × 26). The plain bubble is drawn in that box on its leading edge, so in the bar it would sit about 1.5 pt left of its label, as the house does.
- The clearance and its rounding are cut from the bubble alone, and the fold put back (or knocked out) after, so the rounding never reaches it.
- Each placement is one argument away: `gen-message.swift … set` (the default) or `… clear`.

## Previews (`previews/`)
- `board.png`: the PR's board:
  1. the owner's renders beside the four symbols;
  2. the two badge placements, large and at 17 pt, light and dark;
  3. the ring and the fold at the owner's 5 and at the set's 6.4, at 17 pt beside the house and the gear;
  4. the bar row `[ Home · Messages · Profile ]` at 17 pt, light and dark, Messages selected and not, read and unread, each tab's plain glyph drawn in its badge variant's box as `TabGlyph` draws it;
  5. the new glyph beside the comment glyph, in the bar (17 pt, large) and at the action row's size (17 pt, medium).
- `core.message*.png`, `core.tab.message*.png`: the generator's own thumbnails. `board.png` predates the two weights (#2777): its four symbols are today's `core.tab.message`.
- The simulator (iPhone 18 Pro, iOS 27.2, mock app, member):
  - `sim-bars.jpg`: the bar, light and dark, Home selected and Messages selected, unread;
  - `sim-member-<light|dark>-<home|messages>.jpg`: the same four captures, whole screen;
  - `sim-profile-<light|dark>.jpg`: Profile's Message button beside Follow (`-open-profile prof-13`);
  - `sim-conversation-empty-<light|dark>.jpg`: an empty conversation, "No messages yet" (`-message-user prof-40`).
- ⚠️ Not captured, because the app cannot show them today:
  - **the bar with Messages read**: the mock seeds unread conversations (22 at launch), and no launch argument reads them. The board's § 4 shows the read faces, drawn as `TabGlyph` draws them;
  - **the empty inbox**: the mock seeds sixteen conversations, and no launch argument empties it;
  - **the guest's Messages page**: a guest's bar has no Messages tab (#626, #2489), and a route to Messages asks a guest to sign up. The page is still installed in the Messages stack for a guest, and its glyph changed with the rest.

## Regenerate
```bash
cd source
X=../../../../../Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets
../../../owner-trace/run.sh gen-message.swift ../../../template-head.svg $X ../previews set
NAME=core.tab.message ../../../owner-trace/run.sh gen-message.swift ../../../template-head.svg $X ../previews set
# The board: the shipped catalogue plus the `clear` badges and the owner's ring weight under other names, compiled as one bundle.
rm -rf /tmp/message && mkdir -p /tmp/message/x && cp -R $X /tmp/message/Symbols.xcassets
NAME=core.message.clear ../../../owner-trace/run.sh gen-message.swift ../../../template-head.svg /tmp/message/Symbols.xcassets /tmp/message/x clear
NAME=core.message.owner RING=5 ../../../owner-trace/run.sh gen-message.swift ../../../template-head.svg /tmp/message/Symbols.xcassets /tmp/message/x set
../../../owner-trace/compile.sh /tmp/message/Symbols.xcassets /tmp/message
swift render-board.swift /tmp/message message-trait-pli-1024.png message-trait-pli-contour-1024.png ../previews/board.png
swift ../../../owner-trace/size-check.swift /tmp/message core.message=message core.message.fill=message.fill
```

## Known limits
- **One outline, three masters**, as the rest of the set: the stroke does not thicken with `.bold`.
- No Draw-On annotations.
- The owner judges it on a device: whether the bubble reads at the bar's size, whether the badge reads on it, and whether selecting the tab jumps.
