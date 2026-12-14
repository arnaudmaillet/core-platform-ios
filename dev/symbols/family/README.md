# The owner's icon family (#2693)

The owner's Desktop folder `icones-famille` holds the app's icon family. Each icon has an outline and a fill (`-plein`), drawn as SVG strokes, fills and masks on a 64 grid. This folder holds the recipe that turns those files into the set's symbols, and the family's board.

## Part 1: the redrawn glyphs (same names, new drawing)
Every site keeps its symbol and state; only the drawing changes.

| Folder | The owner's file | Symbols |
|---|---|---|
| `bell/` | `cloche` (redrawn 2026-12-07, #2777; was `cloche-c-fisheye`) | `core.bell`, `.fill`, and the derived `.slash`, `.slash.fill`, `.badge` |
| `gallery/` | `galerie-c-fisheye` | `core.gallery`, `.fill` |
| `bookmark/` | `punaise-c-fisheye` | `core.bookmark`, `.fill`, and the derived `.slash` (the conversations' pin; the map's pins stay `pin`) |
| `star/` | `etoile` | `core.star`, `.fill` (the save star) |
| `send/` | `partage-avion` | `core.send`, `.fill` (share and forward) |
| `settings/` | `parametres` | `core.settings`, `.fill` |
| `trash/` | `poubelle` | `core.trash`, `.fill` |
| `search/` | `recherche-loupe` | `core.search`, and a new `core.search.fill` |
| `repost/` | `repost` | `core.repost`, and a new `core.repost.fill` |

Each folder's `source/` holds the owner's two files, copied from the Desktop.

**Redrawn by the owner on 2026-12-07 (#2777):** the bell (`cloche`, renamed from `cloche-c-fisheye`), edit (`edition`), compose (`nouveau-message-b-crayon`), the timer (`temps-chronometre`), the bin (`poubelle`), the emote (`emote-sticker`) and the pin (`punaise-c-fisheye`). Their copies were replaced and the recipe re-run; every other file of the folder was byte-identical to its copy. Its `previews/` holds the symbols' thumbnails.

**Redrawn by the owner on 2026-12-13 (#2894):** compose (`nouveau-message-b-crayon`, the pencil of the edit at 48° in the fish-eye frame), the emote (`emote-sticker`, no smile, the eyes lower) and edit (`edition`: a pencil stroke, its tip and a dot, over the line). Their copies were replaced and the recipe re-run; every other glyph comes out byte-identical. The edit's fill is drawn larger than its outline (its pencil at 9, its tip at Ø 11.7), so the recipe fits it into the outline's box (× 0.938, see step 4 below). Board: `previews/redrawn-2026-12-13.png`. The house, the Messages bubble and the comment (`tabs/home`, `tabs/message`, `comment`) come from the same family. Their files in the Desktop folder are byte-identical to the copies in their `source/`, so they are not redrawn.

## Part 2: new symbols for the system glyphs they replace
Each is as tall as the system glyph it replaces at 100 pt semibold (0.6647 template units per point, calibrated on part 1). Every site that drew the system's glyph draws the owner's, outline where it drew the outline and fill where it drew `.fill`.

| Folder | The owner's file | Symbols | Replaces |
|---|---|---|---|
| `lock/`, `lock-open/` | `cadenas`, `cadenas-ouvert` | `core.lock`, `core.lock.open` (+ `.fill`) | `lock`, `lock.open` |
| `copy/`, `paste/` | `copier`, `coller` | `core.copy`, `core.paste` | `doc.on.doc`; Paste is new, beside the code fields (two-step verification, a staff passkey), the owner's choice |
| `link/` | `copier-lien` | `core.link` | `link` |
| `edit/`, `compose/` | `edition`, `nouveau-message-b-crayon` | `core.edit`, `core.compose` | `pencil`, `square.and.pencil` |
| `send-message/` | `envoi` | `core.send.message` | `arrow.up.circle.fill` |
| `emote/` | `emote-sticker` | `core.emote` | `face.smiling` |
| `plus/` | `nouveau-post` | `core.plus` | `plus` |
| `qrcode/` | `qrcode` | `core.qrcode` | `qrcode` |
| `select-text/` | `selection-texte` | `core.select.text` | `selection.pin.in.out`, `text.magnifyingglass` |
| `timer/` | `temps-chronometre` | `core.timer` | `timer` |
| `history-clear/` | `effacer-historique` | `core.history.clear` | `clock.badge.xmark` |
| `unfollow/` | `unfollow` | `core.unfollow` | `person.badge.minus` (Restrict keeps the system's) |
| `world/`, `country/`, `city/`, `street/` | `planete-a-anneau`, `pays-a-drapeau`, `ville-c-immeuble-l`, `rue-a-route` | `core.world`, `core.country`, `core.city`, `core.street` | new: the edge zoom ruler's label (World, Country, City, Street; Region and Neighbourhood show the name alone) |
| `chevron-right/`, `chevron-left/`, `chevron-up/`, `chevron-down/` | `chevron`, `chevron-gauche`, `chevron-haut`, `chevron-bas` | `core.chevron.right`, `.left`, `.up`, `.down` (+ `.fill`) | `chevron.right` / `.forward`, `chevron.left` / `.backward`, `chevron.up`, `chevron.down`; `.forward` and `.backward` sites flip for a right-to-left layout. The pickers' `chevron.up.chevron.down` is not the family's and stays |

The faces' country and city badges are not part of this: no marker wears them since #2689.

## Part 4: drawn glyphs for the traced ones, and three new (#2894)
The owner drew, in the family, the glyphs that were traced from their PNGs or taken from Phosphor, and three new ones. Each folder's old recipe and tracings are retired; its `source/` holds the owner's two files. All six of the newer files are filled outlines of 5-unit strokes (the owner's `lisse.py`), so the recipe thins their ink as it does the pencils' (`filledOutlines`). Heights: the glyph each replaces, or the system glyph a new one stands for.

| Folder | The owner's file | Symbols | Replaces | Height |
|---|---|---|---|---|
| `heart/` | `coeur` | `core.heart`, `.fill` | Phosphor's heart (#1128): the set's last Phosphor drawing, its licence gone | 71.83 |
| `friends/` | `amis` | `core.friends`, `.fill` | the two people traced from a PNG (#2603) | 73.63 |
| `megaphone/` | `channel` | `core.megaphone`, `.fill` | the megaphone traced from a PNG (#2415) | 81.37 |
| `login/` | `connexion` | `core.login`, and a new `.fill` | the door rebuilt from a PNG (#2434) | 83.24 |
| `logout/` | `deconnexion` | `core.logout`, `.fill` | new; its places, the owner's choice of 2026-12-13: a session's Log Out swipe and Log Out of All Devices (Security), Leave Group and Leave Channel (the info pages' menus, the conversation list's). The Settings page's Log Out row stays words only, as Switch Profile beside it (iOS) | 83.09 (`rectangle.portrait.and.arrow.right`) |
| `signup/` | `inscription` | `core.signup`, `.fill` | `person.crop.circle.badge.plus` on the "Create Account" page | 84.42 |
| `empty/` | `vide` | `core.empty`, `.fill` (`AppSymbol.emptyFrame`) | new: "nothing here / unavailable"; its places, the owner's choice of 2026-12-13, filled (a mark): "This post isn't available" (`eye.slash` in four places: the text page, the reader's block, the empty reader, the toast), the blocked channel card (`nosign`, `ThreadSharedPostView` and `PostEmbeds`) and "Couldn't load this photo" (`photo`, the reader's card). The editor's "none" options keep `circle.slash` | 81.653 (the gallery's frame) |

`manifest.json`'s `awaitingPlaces` lists the built glyphs no site draws yet, each with the reason (empty since the owner placed the Log Out and the empty frame); `IconFamilyGuardTests` lets them be unused and asks that one leave the list once drawn. The guest's Sign in bubble draws the door filled, role 4 (the owner's choice of 2026-12-13). Boards: `previews/part4-replaced.png` (`develop`'s then the owner's, at 17 and 28 pt, light and dark) and `previews/part4-new.png` (the three new beside the system glyphs they stand for).

## Part 5: Settings (#2894)
The owner drew one glyph per Settings root row (their `reglages.py`); the page draws them in **outline**, the owner's choice of 2026-12-13 (the mockup's left column, `previews/settings-outline.png`; the fills, no site yet, `previews/settings-fill.png`). Privacy, Notifications and Emojis take the family's lock, bell (no badge in a row) and emote (outline: the page is one family; the emote buttons elsewhere fill). Every file is a filled outline of 5-unit strokes (`filledOutlines`). Each takes the family's **optical size** (step 3 below), not the height of the system glyph its row drew.

| Folder | The owner's file | Symbol (+ `.fill`) | Replaces | Height until the optical size (units) |
|---|---|---|---|---|
| `account/` | `compte` | `core.account` | `person.crop.circle` | 79.77 |
| `key/` | `securite-connexion` | `core.key` | `lock.shield` | 78.43 |
| `family-and-teens/` | `famille` | `core.family` | `figure.2.and.child.holdinghands` | 89.07 |
| `wallet/` | `portefeuille` | `core.wallet` | `creditcard` | 69.13 |
| `target/` | `publicites-donnees` | `core.target` | `chart.bar.doc.horizontal` | 83.09 |
| `shield-check/` | `securite-interactions` | `core.shield.check` | `exclamationmark.shield`, `checkmark.shield` | 78.43 |
| `eye/` | `ce-que-vous-voyez` | `core.eye` | `eye` | 69.13 |
| `activity/` | `activite` | `core.activity` | `clock.arrow.circlepath` | 79.77 |
| `playback/` | `lecture-son` | `core.playback` | `play.rectangle` | 73.79 |
| `display/` | `affichage` | `core.display` | `circle.lefthalf.filled` | 79.77 |
| `photo-comment/` | `commentaires-medias` | `core.photo.comment` | `core.comment` in the row | 76.16 (the comment's) |
| `globe/` | `langue` | `core.globe` | `globe` (a language) | 79.77 |
| `storage/` | `stockage` | `core.storage` | `internaldrive` | 69.79 |
| `battery/` | `batterie` | `core.battery` | `battery.50` | 58.49 |
| `help/` | `aide` | `core.help` | `questionmark.circle` (help) | 79.77 |
| `legal/` | `mentions-legales` | `core.legal` | `doc.text` in the row, the Legal Notice's `building.columns` | 83.09 |

Beyond the root rows, a glyph swaps where it means the same: Security Checkup, Account Status and its "No restrictions" status (shield and tick), Privacy's Activity and Discovery (the eye), the profile's empty History (activity), a supervision notification (family), App Language (globe), Storage's In Use, Help Center, Legal Notice. The owner's choices of 2026-12-13 swap the debatable ones too: the audience's "Public" (comments, the text composer, group and channel info) → `core.globe`; passkeys (Security, a passkey's row, the sign-in method) → `core.key`; Two-Step Sign-In and the Checkup's two-factor item (`lock.shield`) → `core.shield.check`; Legal's Privacy Policy → `core.lock` and Terms of Service → `core.legal`; Appearance's System → `core.display` and Light → its fill (Dark keeps the system's moon), the media editor's brightness → `core.display`; the `?` help buttons (the sign-in form, the wallet sheet) → `core.help`. `OwnedSymbolGuardTests` bans the system names replaced everywhere: `creditcard`, `figure.2.and.child.holdinghands`, `battery.50`, `checkmark.shield`, `exclamationmark.shield`, and since then `globe`, `lock.shield`, `person.badge.key`, `questionmark`.

## Part 3: the chevrons and the back button
- **The chevrons** are sized like the others: right and left as tall as the system's `chevron.right` (70.46 units); up and down to the system's `chevron.up` image (41.2 units, the owner's chevron being wider than the system's at the same height). Every site that drew `chevron.right`, `.left`, `.up`, `.down`, `.forward` or `.backward` draws the owner's; `.forward` and `.backward` take right and left flipped for a right-to-left layout.
- **The back button** (`BackIndicatorStyle`, DesignSystem): UIKit's button, with the owner's chevron as its indicator. A launch rule (`chevronAppWide()`) reaches every bar whose screen sets no appearance; a screen that sets its own makes it with `BackIndicatorStyle.barAppearance()`, since a bare `UINavigationBarAppearance()` brings the system's chevron back (`IconFamilyGuardTests` keeps bare ones out). Drawn at 16 pt regular, its alignment rect shifted 1.8 pt, its ink lands on the system's: same left edge, same height, centres 0.33 pt apart (`BackIndicatorStyleTests`). The swipe back, the long-press history and the glass are UIKit's.
- **Not swapped:** the table rows' disclosure arrows (`accessoryType = .disclosureIndicator`, 38 sites). UIKit offers no shared place to change that image, and drawing an accessory per row is what the issue rules out, so they stay the system's. The pickers' `chevron.up.chevron.down` has no file in the folder and stays too.

## One list, one way in (the owner's "logique commune")
- **`manifest.json`** names every file of the owner's folder and the symbol it is: the glyphs this recipe builds, the three built by their own recipe (the house, the Messages bubble, the comment), and the variants the owner set aside (no file is pending since part 3). The recipe reads its glyphs from it.
- **`IconFamilyGuardTests`** (RepoGuards) holds the set and the app to it: every listed icon is an asset and an `AppSymbol` case with its drawings copied; every one is drawn somewhere in the app; and no call site loads a symbol with `UIImage(systemName:)`. Every glyph comes through `AppSymbol` or `UIImage.symbol(named:)`, which finds the app's own and the system's alike, so a name handed to a component always draws.
- **`OwnedSymbolGuardTests`** keeps the replaced system names out of call sites.

## How (`source/gen-family.swift`)
1. **Taken as drawn.** `ink(of:weight:)` (`owner-trace/OwnerTrace.swift`) paints each file as a browser would, with CoreGraphics' booleans: elements in order, black ink added and white painted over, a mask keeping its element where the mask is white, a group's transform applied. Nothing is traced.
2. **The set's weight: 6.4 template units**, the weight of `core.heart`, `core.star` and `core.comment`, after the owner's choices of 2026-12-03:
   - first, on a board of today's glyph, the drawing at the set's weight and the drawing at its own (7.8 to 9.5 units at this size): the set's weight;
   - then, on the device, a heavier 7.5 for the whole set, tried and set aside the same day ("on va repasser au stroke d'avant, sauf pour les icônes dans la tabbar principale"): **the main tab bar's two glyphs keep 7.5**, the house and the Messages bubble (`tabs/home`, `tabs/message`, their own recipes). Everything else is 6.4.
   - **the Messages bubble outside the tab bar takes 6.4** (the owner, 2026-12-07, #2777: it read heavier than its neighbours, Profile's Message button, the empty pages). The tab bar draws its own copy at 7.5, `core.tab.message` (four states); `core.message` and `.fill` are the set's weight.
   - **The corner fillets**: the owner's small solid patches rounding an inner corner (the bin's handle on its lid). They were drawn for the 5 stroke and would stick out of a thinner one, so at another weight they are rebuilt: the strokes' inner corners closed (grown, then shrunk) at twice the weight's radius, only where the patches were.
   - **The pencils, the emote and the timer** (Edit, Compose, Emotes, Timer) are not plain strokes: a solid shape with a groove cut through it by a stroke, a ring drawn as one filled band, a stroke beside solids. Scaling their strokes would thin the grooves and fatten the glyph (the owner on the device, 2026-12-03: the pencils read heavier than the rest). The owner's ink, as drawn at their 5, is thinned instead, all round, by the gap between that 5 and the set's stroke; the fill by the same amount.
   - **The bell** is drawn as filled shapes, a band and a hairline, not a stroke. Its weight is measured (twice its area over its perimeter, on the bell without the clapper) and brought to the set's all round. The fill shrinks by the same amount, so it keeps the outline's box.
3. **The size**: each glyph stands as tall as the glyph it replaces. That height is today's, sized to the system glyph in `AppSymbolTests`, and is kept in the recipe (`height`), so a run never reads its own output. The scale and the weight settle each other in a few rounds. `owner-trace/size-check.swift` passes every pair at 12 pt semibold.
   - **The optical size (#2894, Settings).** The owner on the device, 2026-12-13: Family and Teens and Playback and Sound read larger than Account, the key, the wallet, the target; "le poids visuel doit être identique sur toutes les icônes". The rows draw every glyph alike (`UIListContentConfiguration.cell()`, the body's 17 pt, no per-row scale), so the cause was the glyphs: as tall as `figure.2.and.child.holdinghands` and `play.rectangle`, the two wide ones carried 28 % and 18 % more than the page's mean, the wallet (as tall as `creditcard`) 13 % less. A glyph marked `"size": "optical"` in the manifest is scaled instead so that its **optical size**, ⁴√(ink width × ink height × convex hull area) (`opticalSize` in `owner-trace/OwnerTrace.swift`), equals the mean of the anchors named in `opticalSize.anchors`: the lock, the bell and the emote, which Settings draws beside them and the owner had validated (73.765 template units, 15.84 pt at 17 pt). A wide glyph stands shorter, a compact one taller. The measure is the geometric mean of the ink box's mean side and the hull's side: the box alone makes a circle read smaller than a square of the same box, the hull alone blows up a sparse diagonal (the key); their mean varies least across the system's own base shapes at 17 pt (circle, square, app, octagon, hexagon, seal, shield, triangle, diamond, heart, star, capsule, oval, rectangles: 6.3 % against 7.1 % for the hull and 7.4 % for the box). The stroke stays the set's: the ink is thinned at the glyph's own scale (`filledOutlines`), so a glyph scaled down is not lighter, nor one scaled up heavier. `SettingsGlyphWeightTests` (Settings) draws every row's glyph as the row does and holds the sixteen within 2 % of the anchors' mean (they stand within 0.6 % on the simulator), the anchors within 8 % (the bell at −5.3 %, the emote at +6 %); before the rule, 14 of the 16 fell outside (the two people +28 %, the play and waves +17 %, the account +15 %, the wallet −12 %). Board: `previews/settings-optical.png`. **One trim, the key** (`opticalTrim` 0.9 in the manifest): a sparse diagonal, it still read larger than the others at the full size on the owner's device (2026-12-13: "réduis un peu la taille de la clé"), so it stands 10 % under the target; the guard holds it to that share.
4. **The template**: three masters with one outline, a 4-unit side margin (#1566), and the box's middle on the cap height's middle (`TemplateWriter`). A fill is placed by its outline's box, so a swap never moves the glyph. Where the owner's fill is a hair larger than the outline (the send glyph, the magnifier and the repost: 0.5 to 1.2 drawing units), it keeps its own size in that box; a fill larger than that (by more than 1.5 units, `fillTolerance`: the edit since #2894) is scaled about its middle into the outline's box, so an off/on swap never grows the image.
5. **The derived glyphs**:
   - the bell's and the bookmark's slash is #2457's: at 45°, the set's stroke, round caps, across the box and inside it, caps included; the filled slash keeps the system's clear band (5.6 units);
   - the bell's badge is #2457's: r 11.6 and gap 4.27 units, in the box's top-right corner, so it bites the dome's shoulder as the system's `bell.badge` does; the cut ends rounded by an opening at 0.3 of the stroke; badge on layer 0;
   - both stay inside the bell's box, so outline, fill, slashes and badge share one image size and a swap never moves the bell (`AppSymbolTests.aFamilySharesOneBox`).

## The board (`previews/`)
- `before-after-a.png`, `before-after-b.png`: today's glyph, then the family's, at 17, 22 and 34 pt, light and dark.
- `before-after-c.png`: the main tab bar's house and Messages bubble, today and at 7.5, beside the heart and the comment.
- `family-outline.png`, `family-fill.png`: part 1 beside the heart, the comment and the tab bar's two glyphs at 12 to 34 pt, then the fills and the derived glyphs.
- `part2-outline.png`, `part2-fill-ruler.png`: part 2's outlines, then its fills and the edge zoom ruler's four.
- `part3-chevrons.png`: the four chevrons, outline and fill, beside the system's and the heart and star, at 12 to 34 pt.
- `redrawn-2026-12-07-a.png`, `-b.png`, `-c.png` (#2777): the owner's seven redrawn glyphs, `develop`'s then the new, at 17 and 28 pt, light and dark, beside the heart and the star: the bell, edit, compose and the timer; the bin, the emote and the pin; then the derived bell slashed, slashed filled and badged, and the unpin. The older boards above show the drawings of #2693.
- `redrawn-2026-12-13.png` (#2894): the owner's three redrawn glyphs, compose, edit and the emote, `develop`'s then the new, outline and fill, at 17 and 28 pt, light and dark, beside the heart and the star.
- `part3-back-overlay.png`: the back button's chevron as the bar lays it, the system's in red under the owner's, light and dark. `BackIndicatorStyleTests` writes it when run with `TEST_RUNNER_BOARD_DIR=<this folder>`.

## Regenerate
```bash
cd dev/symbols/family/source
../../owner-trace/run.sh gen-family.swift ../../template-head.svg \
  ../../../../Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets ../..
```
