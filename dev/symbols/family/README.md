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

**Redrawn by the owner on 2026-12-19 (#3034):** the emote (`emote-sticker`). The old outline's two round dots recalled a snout, so the face changed: v8's fill silhouette and folded corner (superellipse 2.6, 21.5 × 19.5, fold 5), the notch's points rounded (opening 5), the outline a uniform band of 5 following the notch (inner edge rounded 3), the folded corner filled in the outline too, oval eyes 2.7 × 4.2 at (22.5, 27.5) and (36.5, 27.5), no smile. The owner's generator, `emote.py` (→ `v8.py` → `v7.py` → `v3.py`, `stk.py`, `lisse.py`), joins `lots/source/sources`, and `regenerer.py` rebuilds all 188 icons byte-identical, the emote included. **Its size:** at #2894's height (79.77 units) the filled corner would carry 2.6 % more optical size (80.01 against 77.948), and the emote is one of the optical size's anchors (How, step 3), so every Settings glyph would have moved. It is held to #2894's optical size instead (`"optical": 77.9479004`, `opticalWhy` in the manifest): 77.72 units tall, the anchors' mean stays 73.765, and a full run of the recipe rebuilds every other symbolset byte-identical. At 13 pt the eyes stay two ovals and the folded corner stays apart from the band (four pieces of ink at 2× and 3×). Board: `previews/redrawn-2026-12-19.png`. The emote buttons draw this outline again (`ROLES.md`).

**Redrawn by the owner on 2026-12-20 (#3057):** friends (`amis`) takes the drawing of `personnes`, and the seven profiles with a sign (`inscription`, `unfollow`, `profil-valide`, `profil-question`, `profil-retire`, `profil-horloge`, `profil-bouclier`) are rebalanced: their weight leaned left (centre of mass 26.4 to 30.1 instead of 32), so the profile moves 5 units right and the sign becomes a badge (r 10 at (46, 45), cut 3 from the body, a white symbol in a 3.2 stroke; the shield is its own badge), centre of mass 31.7 to 33.5. The owner's new `profils.py` builds the seven; `regenerer.py` rebuilds all 18 files byte-identical. Same names and sizes (the lots by optical size, `core.signup` and `core.unfollow` by height); `core.unfollow` joins `filledOutlines`, its new files being filled outlines. Board: `previews/redrawn-2026-12-20.png` (before, after).

**Centred on the owner's balance, not the ink box (#3057).** The owner balanced the seven badge profiles' weight on the canvas's middle (x = 32), but the badge reaches further right than the head, so their ink box's middle stands 2.6 to 3.1 units right of it. Centred by their box, as every glyph was, the profile sat visibly left in the media page's folded Follow bubble (the owner on the simulator, 2026-12-20). Marked `"centreX": 32` in the manifest, they are centred on the drawing's middle instead (`TemplateWriter.centreX`): the ink is unchanged, the left side margin grows (by 8.7 to 9.8 template units), so a bubble, a button or a menu's image column centres the glyph by its balance.

**Redrawn by the owner on 2026-12-24 (#3165):** 36 glyphs, 70 files, compared file by file with the Desktop's folder: no other file differed, none was added or removed. Same names, sizes (`height`, `optical`) and sites.
- **Sharp inner corners** where an arrow's shaft meets its head and inside a chevron (the smoothing used to round them, most in the fills): `chevron`, `chevron-gauche`, `chevron-haut`, `chevron-bas`, `activite`, `actualiser`, `agrandir`, `annuler`, `brouillon-programme`, `compresser`, `connexion`, `continuer`, `deconnexion`, `deplacer`, `erreur-synchro`, `exporter`, `lien-externe`, `miroir`, `pivoter`, `reduire`, `remplir-recherche`, `repondre`, `retour-ligne`, `selecteur`, `telecharger`, `telecharger-document`; the fills only of `commentaire-lien` and `commentaire-ouvrir`. The owner's new `aisselles.py` lists the zones.
- **Redrawn arrows**: `retourner-camera` (they touched the camera's body).
- **A new drawing**: `filtres`, three turning circles, each passing under the next (the old one's centre filled up at small sizes).
- **Rounder letters** (the new `lettres.py`): `texte`, `abc`, `lettre`, `lettre-surlignee`, `taille-texte`, and the badge of `eclair-auto`. Their fills are no longer larger than their outlines, so none is fitted into the outline's box any more.

The recipe, run on the whole family, changed those 70 symbols and their previews and nothing else. (`core.gallery` alone came out with a margin guide 0.001 unit away on macOS 27.2, unchanged drawing or not: its committed files are kept.) Board: `previews/redrawn-2026-12-24.png` (before | after).

## Part 2: new symbols for the system glyphs they replace
Each is as tall as the system glyph it replaces at 100 pt semibold (0.6647 template units per point, calibrated on part 1). Every site that drew the system's glyph draws the owner's, outline where it drew the outline and fill where it drew `.fill`.

| Folder | The owner's file | Symbols | Replaces |
|---|---|---|---|
| `lock/`, `lock-open/` | `cadenas`, `cadenas-ouvert` | `core.lock`, `core.lock.open` (+ `.fill`) | `lock`, `lock.open` |
| `copy/`, `paste/` | `copier`, `coller` | `core.copy`, `core.paste` | `doc.on.doc`; Paste is new, beside the code fields (two-step verification, a staff passkey), the owner's choice |
| `link/` | `copier-lien` | `core.link` | `link` |
| `edit/`, `compose/` | `edition`, `nouveau-message-b-crayon` | `core.edit`, `core.compose` | `pencil`, `square.and.pencil` |
| `send-message/` | `envoi` | `core.send.message` | `arrow.up.circle.fill` |
| `send-message/` | `envoi-fleche` (the arrow of `envoi`, its path unchanged, #3160) | `core.send.arrow` | the arrow in a disc, where the button itself is the disc (the composer's last bubble) |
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
The owner drew, in the family, the glyphs that were traced from their PNGs or taken from an icon set, and three new ones. Each folder's old recipe and tracings are retired; its `source/` holds the owner's two files. All six of the newer files are filled outlines of 5-unit strokes (the owner's `lisse.py`), so the recipe thins their ink as it does the pencils' (`filledOutlines`). Heights: the glyph each replaces, or the system glyph a new one stands for.

| Folder | The owner's file | Symbols | Replaces | Height |
|---|---|---|---|---|
| `heart/` | `coeur` | `core.heart`, `.fill` | the heart of #1128: the last drawing of an icon set, its licence gone | 71.83 |
| `friends/` | `amis` | `core.friends`, `.fill` | the two people traced from a PNG (#2603) | 73.63 |
| `megaphone/` | `channel` | `core.megaphone`, `.fill` | the megaphone traced from a PNG (#2415) | 81.37 |
| `login/` | `connexion` | `core.login`, and a new `.fill` | the door rebuilt from a PNG (#2434) | 83.24 |
| `logout/` | `deconnexion` | `core.logout`, `.fill` | new; its places, the owner's choice of 2026-12-13: a session's Log Out swipe and Log Out of All Devices (Security), Leave Group and Leave Channel (the info pages' menus, the conversation list's). The Settings page's Log Out row stays words only, as Switch Profile beside it (iOS) | 83.09 (`rectangle.portrait.and.arrow.right`) |
| `signup/` | `inscription` | `core.signup`, `.fill` | `person.crop.circle.badge.plus` on the "Create Account" page | 84.42 |
| `empty/` | `vide` | `core.empty`, `.fill` (`AppSymbol.emptyFrame`) | new: "nothing here / unavailable"; its places, the owner's choice of 2026-12-13, filled (a mark): "This post isn't available" (`eye.slash` in four places: the text page, the reader's block, the empty reader, the toast), the blocked channel card (`nosign`, `ThreadSharedPostView` and `PostEmbeds`) and "Couldn't load this photo" (`photo`, the reader's card). The editor's "none" options keep `circle.slash` | 81.653 (the gallery's frame) |

`manifest.json`'s `awaitingPlaces` lists the built glyphs no site draws yet, each with the reason (the Log Out and the empty frame left it once the owner placed them; the lots of part 6 wait there for their call sites); `IconFamilyGuardTests` lets them be unused and asks that one leave the list once drawn. The guest's Sign in bubble drew the door filled, role 4 (the owner's choice of 2026-12-13); it draws the outline since the owner's choice of 2026-12-18 (#3013, `ROLES.md`). Boards: `previews/part4-replaced.png` (`develop`'s then the owner's, at 17 and 28 pt, light and dark) and `previews/part4-new.png` (the three new beside the system glyphs they stand for).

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
- **The back button** (`BackIndicatorStyle`, DesignSystem): UIKit's button, with the owner's chevron as its indicator. A launch rule (`chevronAppWide()`) reaches every bar whose screen sets no appearance; a screen that sets its own makes it with `BackIndicatorStyle.barAppearance()`, since a bare `UINavigationBarAppearance()` brings the system's chevron back (`IconFamilyGuardTests` keeps bare ones out). Drawn at 16 pt regular, it is as tall as the system's, and since #3165 it is centred for the eye in its bubble by the one table every glyph alone reads (`OpticalCentre`): its outline 1 pt before the middle, where the feed's own back item stands too (`BackIndicatorStyleTests`). It stood on the system's left edge until then, 2 pt before the middle. The swipe back, the long-press history and the glass are UIKit's.
- **Not swapped:** the table rows' disclosure arrows (`accessoryType = .disclosureIndicator`, 38 sites). UIKit offers no shared place to change that image, and drawing an accessory per row is what the issue rules out, so they stay the system's. The pickers' `chevron.up.chevron.down` has no file in the folder and stays too.

## Part 6: the lots, every SF Symbol the app still drew (#2954)
On 2026-12-14 and 15 the owner redrew, in the family, every glyph the app still took from SF Symbols (the inventory of 2026-12-13, `docs/design/icon-inventory-2026-12-13.md`, section 4): **158 drawings in 11 lots**, plus **lot 12, `identification`** (a tag, for the posts a person is tagged in: #2953's Tagged tab), and on 2026-12-17 **`commentaire-ouvrir` and `commentaire-lien`** (#3008, below). Each is imported here as one `core.*` symbolset per face, the outline and its `.fill`: **161 drawings, 322 symbolsets**. Where a system glyph means what an existing glyph of the family already means, the owner's table reuses it (**16 reuses**, no duplicate).

**Their call sites, issue by issue** (#2955, #2956, #2957, #2958, and #2953 for `core.posts` and `core.tag`), from the table below. A glyph waits in the manifest's `awaitingPlaces` until its first site draws it, then leaves the list. Then #2959 keeps SF Symbols out with a guard.
- **#2955** (sites 1/4): the shared components, the toasts' default glyphs (`Feedback.Kind.defaultSymbol`, filled: a toast's glyph is a mark), the "Taking longer than usual" status (`TakingLongerCopy.symbol`), the connectivity toasts, the warning note (`Palette.Warning`), the person rows' ✕ and ↖, the selection mark, the verified seal, the screen-time cover, the Profile tab before its avatar loads (`TabFaces.app`) and the Create menu's Text. The toast sheet's ✕ is an image item now, not the system's `.close`.
- **#2956** (sites 2/4): the feed reader, the post cards, grid and their menus, the post detail and text posts, the comments and thread pieces, Messages, Notifications, Search and Profile. Menus hand the outline (controls), status and empty pages, toasts, a row's face and the notification kinds' discs the fill (marks), a mark over a picture (the history's carousel stack, the banner picker's tick, the floating media's expand, the photo viewer's ✕) the fill. The member picker's and the new channel's Cancel are the owner's ✕ as image items, not the system's `.cancel`. The profile's empty tabs take theirs here; the tabs' own icons are #2953's.
- **#2957** (sites 3/4): Create. Over the camera's picture every glyph is filled (the flip, the flash's three bolts, the ✕, the undo's backspace, the strip's ratio, filters, grid and timer, which leaves its outline exception). The editor's tools are controls: outline at rest, and the selector bars fill the chosen one (`IconSelectorBar` asks for the name's `.fill`). The transitions the system drew filled keep the fill, as the kind's own picture (the black moon, the white sun, the flash, the curl's shadow beside the plain page). Redo is the owner's undo turned to face forward. The sound sheet's ✕ and share are image items (the owner's ✕ and the family's share glyph, #2416), not the system's `.close` and `.action`; its "Original" badges are filled over the tiles. The emote picker's tabs are the owner's outlines.
- **#2958** (sites 4/4, part 1): the place page, the shop and countries, the wallet, sign in and sign up, the share sheet and Settings (lots 9, 10 and 11 among them). Settings' rows, the wallet history's rows, the share sheet's ✕ and the sign-in buttons are controls, the outline (Find Contacts, sessions' devices, the links, the storage kinds…); status and empty pages, toasts, consent and consequence lines, a tile's or thumbnail's picture, the verified seals, the How it works steps and the shop's trophies the fill (marks). Two state glyphs read their state as a control's on: the wallet's streak flame (outline before a streak, filled once fed) and Two-Step Sign-In's shield (the plain shield's outline off, the shield and tick filled on); a selection mark (Appearance, the place's pin) fills when chosen. The likes coin is the owner's disc with the heart cut out, baked over a white disc so the heart stays white on the bar's glass. The share sheet's Send is the owner's `envoi`, filled (primary) in the pink capsule. The wallet's, the country sheet's and the sign-in forms' ✕, the account decision's Cancel and Two-Step's Done are image items (`.close`, `.cancel` and `.done` drew the SF Symbols); Done stays prominent. Kept: `apple.logo` and `g.circle` (their guidelines). **Part 2, the map's own sites** (the map screen's location controls, filter bar menu, row chips and fold, free-mode badge, faces' badges, pin card, the Home bar's Allow location), waits for the map's rewrite.
- **#2958** (part 2): the map. The face's menu (hide, show less, fewer from, report, block), the row's menus and the guest's Allow location, the location arrow (the outline, filled when on), the places' stand-ins, the heard face's speaker and the Metal faces' stand-ins (over media: filled).
- **#2959**: `SystemSymbolGuardTests` reads every string the app ships against `sf-symbol-names.txt` (written by `list-sf-symbols.py`). Kept: `apple.logo`, `g.circle`, and `circle`, which `AppButton` measures and never draws.

### Where it is
- **`lots/source/`**: the owner's folder `icones-famille` as exported on 2026-12-15, whole, so the repository rebuilds every drawing without the Desktop:
  - every drawing, `<name>.svg` (outline) and `<name>-plein.svg` (fill): 438 files. The earlier glyphs' files are there too, byte-identical to the copies in their own folders, which their recipes keep reading;
  - `correspondance-sf.md`: the owner's table, in French (each drawing, the SF Symbols it replaces, its status, `reprise de …` for a reuse);
  - `sources/`: the owner's Python generators (numpy, `rsvg-convert`, ImageMagick's `magick`), with their README in French. One change from the Desktop: the ten older scripts that named the Desktop folder (`D='/Users/…/icones-famille/'`) name it `D='../'`, the folder above `sources/`. `cd lots/source/sources && python3 regenerer.py` writes every icon it can rebuild to `sources/sortie/` (not committed) and compares it with the folder's: on 2026-12-15, all 187 came out identical (the lots, Settings' sixteen and the older twelve).
  - Brought up to the Desktop's on 2026-12-24 (#3165): the 70 redrawn drawings, `correspondance-sf.md`, `regenerer.py`, `lot4.py`, `lot5.py`, and the new `aisselles.py` and `lettres.py`. All 195 icons `regenerer.py` rebuilds came out identical.
  - Not copied: `apercus/` (the owner's boards) and `explorations/` (set aside, as before); nor `animations/`, with its generators `animer.py`, `mouvements/` and `rendu_lottie.swift` and their section of the owner's README (the animated icons are #3179's).
- **`lots/previews/`**: each symbol's preview, written by the recipe (`SymbolSourceTests` compares the glyph with it).
- **`previews/lots-overview.png`**: the board, every new glyph at 22 pt, outline and fill, light and dark, from the compiled catalogue (`owner-trace/render-lots.swift`).

### Weight and size
- **The set's stroke.** Every file of the lots is a filled outline of 5-unit strokes (the owner's `lisse.py`, through `fin()`), as Settings' sixteen: `gen-family.swift` thins the ink all round to the set's 6.4 units (every glyph with a `lot` in the manifest).
- **As large to the eye as the system glyph it replaces.** Each glyph's optical size, ⁴√(ink width × ink height × convex hull area) (`opticalSize`, part 5), equals the optical size of the system glyph it replaces (the first the owner's table names, `sizedTo` in the manifest; `optical` is the target in template units), read at 100 pt semibold and converted at 0.785 template units per point of ink (read on the set's compiled glyphs: the lock, copy, link, log out, chevron, empty frame and sign-up all give 0.783 to 0.786). Matching heights, as part 2 did, gave the right size only to glyphs drawn in the system's proportions: the ⋯ came out 1.65 times as wide as the system's, the phone with waves 1.7 times. The set's earlier glyphs, sized by height, stand at 0.88 to 1.18 times their system glyph's optical size, about 1 in the middle: the rule keeps the set's scale.
- **Three held to the set's tallest**, `core.copy`'s 95.72 units (`height` and `why` in the manifest): `core.crop`, `core.party` and `core.motion` would stand 97 to 105 units tall at their system glyph's optical size, past the family's band (`SymbolExtentGuardTests`).
- **The ⋯ is solid** (`"solid": true`): three discs, no stroke. A thinning would only shrink and spread them; they keep their drawn ink.
- **A fill drawn with heavier strokes** (the owner's 6.5 to 7.5 for the line glyphs: the tick, the cross, the arrows, the letters) is larger than its outline's box, so it is fitted into it (step 4 below): × 0.906 to 0.968 for 42 glyphs, × 0.727 for the ⋯'s larger discs. An off/on swap never grows the image.
- **The family's band moved**: with 318 more glyphs, the fence of `SymbolExtentGuardTests` is 15.39 units below the baseline (13.67 before). The copy and paste glyphs, listed as taller than the band until now, are inside it, and the list is empty.
- Every glyph was checked on the Mac before the suites: ink inside its image at 12, 17 and 34 pt, regular and bold; between 5 % and 90 % of a stretched square, as `AppSymbolTests` asks; every fill fuller than its outline; every margin at 3.9 units or more; nothing past the band.

### Names
English, in the set's convention (`core.alert`, `core.close`, `core.clock`, `core.people`…); French stays in the sources. Each name has an `AppSymbol` case and its fill (`case closeMark = "core.close"`, `case closeMarkFill = "core.close.fill"`), with its VoiceOver label in `AppSymbol+Lots.swift`. Where the plain word is a common Swift shorthand (`.close`, `.info`, `.filter`, `.video`, `.profile`…), the case takes a longer name, as `emptyFrame` did: `IconFamilyGuardTests` would read `.close` in a file that names `AppSymbol` as the glyph drawn. Names cannot hold digits (the guard reads `core.[a-z.]+`): the camera's timers are `core.countdown.three` and `core.countdown.ten`. `IconFamilyLotsTests` (DesignSystem) lists every new name and loads both faces.

### The name table: French source → `core.*` → the SF Symbols it replaces
A site that drew the system glyph's outline takes the `core.*` outline, one that drew its `.fill` takes the `.fill`, then #2777's roles apply. A half-filled system face (`circle.lefthalf.filled`, `drop.halffull`, `square.3.layers.3d.top.filled`) takes the owner's outline, which draws the half itself. A reuse maps to the existing glyph.

#### Lot 1: Alerts and statuses

| The owner's file | Symbol (+ `.fill`) | Replaces |
|---|---|---|
| `alerte` | `core.alert` | `exclamationmark.triangle`, `exclamationmark.triangle.fill` |
| `avertissement` | `core.warning` | `exclamationmark.circle`, `exclamationmark.circle.fill` |
| `erreur-synchro` | `core.sync.error` | `exclamationmark.arrow.circlepath` |
| `coche` | `core.check` | `checkmark` |
| `valide` | `core.check.circle` | `checkmark.circle`, `checkmark.circle.fill` |
| `certifie` | `core.verified` | `checkmark.seal`, `checkmark.seal.fill` |
| `info` | `core.info` | `info.circle`, `info.circle.fill` |
| `question` | `core.question` | `questionmark.circle` |
| `fermer` | `core.close` | `xmark` |
| `croix-cercle` | `core.close.circle` | `xmark.circle`, `xmark.circle.fill` |
| `ajouter-cercle` | `core.plus.circle` | `plus.circle.fill` |
| `retirer-cercle` | `core.minus.circle` | `minus.circle`, `minus.circle.fill` |
| `rond` | `core.circle` | `circle`, `circle.fill` |
| `rond-pointille` | `core.circle.dashed` | `circle.dashed`, `circle.dotted`, `circle.dashed.inset.filled` |
| `interdit` | `core.prohibited` | `nosign`, `circle.slash` |
| `horloge` | `core.clock` | `clock`, `clock.fill` |
| `sablier` | `core.hourglass` | `hourglass` |
| `wifi` | `core.wifi` | `wifi` |
| `wifi-barre` | `core.wifi.slash` | `wifi.slash` |
| `wifi-alerte` | `core.wifi.alert` | `wifi.exclamationmark` |
| `options` | `core.more` (solid: not thinned) | `ellipsis` |
| `masquer` | `core.eye.slash` | `eye.slash` |
| `activite` (reuse) | `core.activity`, existing | `clock.arrow.circlepath` |

#### Lot 2: People and contacts

| The owner's file | Symbol (+ `.fill`) | Replaces |
|---|---|---|
| `profil-cercle` | `core.profile` | `person.crop.circle`, `person.crop.circle.fill` |
| `inscription` (reuse) | `core.signup`, existing | `person.badge.plus`, `person.crop.circle.badge.plus` |
| `unfollow` (reuse) | `core.unfollow`, existing | `person.crop.circle.badge.minus` |
| `profil-valide` | `core.profile.check` | `person.crop.circle.badge.checkmark` |
| `profil-question` | `core.profile.question` | `person.crop.circle.badge.questionmark` |
| `profil-retire` | `core.profile.remove` | `person.crop.circle.badge.xmark` |
| `profil-horloge` | `core.profile.clock` | `person.badge.clock` |
| `profil-bouclier` | `core.profile.shield` | `person.badge.shield.checkmark` |
| `compte` (reuse) | `core.account`, existing | `person.crop.rectangle` |
| `personnes` | `core.people` | `person.2`, `person.2.fill`, `person.2.circle`, `person.3` |
| `main-levee` | `core.hand.raised` | `hand.raised`, `hand.raised.fill` |
| `main-barree` | `core.hand.raised.slash` | `hand.raised.slash`, `hand.raised.slash.fill` |
| `pouce-bas` | `core.thumbs.down` | `hand.thumbsdown` |
| `arobase` | `core.mention` | `at` |
| `enveloppe` | `core.envelope` | `envelope` |
| `telephone` | `core.phone` | `phone` |
| `commentaire-a-lignes` (reuse) | `core.comment`, existing | `text.bubble` |
| `sous-titres` | `core.captions` | `captions.bubble` |
| `message-valide` | `core.message.check` | `checkmark.message` |
| `repondre` | `core.reply` | `arrowshape.turn.up.left`, `arrowshape.turn.up.left.fill` |
| `boite-reception` | `core.inbox` | `tray` |
| `signaler` | `core.report` | `flag`, `flag.fill` |

#### Lot 3: Media and sound

| The owner's file | Symbol (+ `.fill`) | Replaces |
|---|---|---|
| `note` | `core.music.note` | `music.note` |
| `note-barree` | `core.music.note.slash` | `music.note.slash` |
| `haut-parleur` | `core.speaker` | `speaker.wave.2`, `speaker.wave.2.fill` |
| `haut-parleur-faible` | `core.speaker.low` | `speaker.wave.1` |
| `haut-parleur-muet` | `core.speaker.slash` | `speaker.slash`, `speaker.slash.fill` |
| `onde-audio` | `core.waveform` | `waveform` |
| `video-lecture` | `core.video.play` | `play.rectangle`, `play.rectangle.fill`, `rectangle.on.rectangle.angled` |
| `camera-video` | `core.video` | `video.fill` |
| `camera-video-barree` | `core.video.slash` | `video.slash.fill` |
| `pellicule` | `core.film` | `film` |
| `galerie-c-fisheye` (reuse) | `core.gallery`, existing | `photo` |
| `pip` | `core.pip` | `pip` |
| `publications` | `core.posts` | `rectangle.stack` |
| `stockage` (reuse) | `core.storage`, existing | `square.stack.3d.up` |
| `copier` (reuse) | `core.copy`, existing | `square.on.square` |
| `carrousel` | `core.carousel` | `square.fill.on.square.fill` |
| `compte` (reuse) | `core.account`, existing | `rectangle.portrait.on.rectangle.portrait` |
| `agrandir` | `core.expand` | `arrow.up.left.and.arrow.down.right` |
| `reduire` | `core.collapse` | `arrow.down.right.and.arrow.up.left` |
| `page-cornee` | `core.book` | `book.pages`, `book.closed.fill` |
| `dossier` | `core.folder` | `folder` |
| `clavier` | `core.keyboard` | `keyboard` |

#### Lot 4: Camera

| The owner's file | Symbol (+ `.fill`) | Replaces |
|---|---|---|
| `filtres` | `core.filters` | `camera.filters` |
| `eclair` | `core.bolt` | `bolt`, `bolt.fill` |
| `eclair-barre` | `core.bolt.slash` | `bolt.slash` |
| `eclair-auto` | `core.bolt.auto` | `bolt.badge.automatic` |
| `retourner-camera` | `core.camera.flip` | `arrow.triangle.2.circlepath.camera` |
| `format` | `core.aspect.ratio` | `aspectratio` |
| `grille` | `core.grid` | `squareshape.split.3x3` |
| `grille-desactivee` | `core.grid.off` | `square.dashed` |
| `grain` | `core.grain` | `circle.grid.3x3` |
| `minuteur-3` | `core.countdown.three` | `3.circle` |
| `minuteur-10` | `core.countdown.ten` | `10.circle` |
| `effacer-gauche` | `core.backspace` | `delete.left`, `delete.left.fill` |

#### Lot 5: Text and lists

| The owner's file | Symbol (+ `.fill`) | Replaces |
|---|---|---|
| `aligner-gauche` | `core.align.left` | `text.alignleft` |
| `aligner-centre` | `core.align.center` | `text.aligncenter` |
| `aligner-droite` | `core.align.right` | `text.alignright` |
| `texte` | `core.text.format` | `textformat` |
| `abc` | `core.text.abc` | `textformat.abc` |
| `lettre` | `core.letter` | `character` |
| `lettre-surlignee` | `core.letter.box` | `character.textbox` |
| `taille-texte` | `core.text.size` | `textformat.size` |
| `citation` | `core.quote` | `text.quote` |
| `texte-barre` | `core.text.slash` | `text.badge.xmark` |
| `liste` | `core.list.bullet` | `list.bullet`, `list.bullet.rectangle` |
| `diese` | `core.hashtag` | `number` |
| `retour-ligne` | `core.return` | `return` |
| `filtrer` | `core.filter` | `line.3.horizontal.decrease` |
| `curseurs` | `core.sliders` | `slider.horizontal.3` |
| `remplir-recherche` | `core.arrow.up.left` | `arrow.up.left` |

#### Lot 6: Editor: tools

| The owner's file | Symbol (+ `.fill`) | Replaces |
|---|---|---|
| `ciseaux` | `core.scissors` | `scissors` |
| `recadrer` | `core.crop` (held to 95.72 units) | `crop.rotate` |
| `pivoter` | `core.rotate` | `rotate.left` |
| `annuler` | `core.undo` | `arrow.uturn.backward`, `arrow.uturn.forward` |
| `actualiser` | `core.refresh` | `arrow.clockwise`, `arrow.counterclockwise` |
| `baguette` | `core.wand` | `wand.and.stars` |
| `etincelles` | `core.sparkles` | `sparkles` |
| `miroir` | `core.mirror` | `arrow.trianglehead.left.and.right.righttriangle.left.righttriangle.right` |
| `calques` | `core.layers` | `square.3.layers.3d.top.filled` |
| `decouper` | `core.split` | `rectangle.split.3x1`, `timeline.selection` |
| `compresser` | `core.compress` | `rectangle.compress.vertical` |
| `vitesse` | `core.speed` | `speedometer` |
| `continuer` | `core.continue` | `arrow.right.square` |
| `brouillon-programme` | `core.draft.scheduled` | `square.and.arrow.down.badge.clock` |
| `carre` | `core.square` | `square.fill`, `rectangle.fill` |
| `selecteur` | `core.chevron.up.down` | `chevron.up.chevron.down` |
| `partage-avion` (reuse) | `core.send`, existing | `paperplane`, `paperplane.fill` |

#### Lot 7: Editor: image adjustments

| The owner's file | Symbol (+ `.fill`) | Replaces |
|---|---|---|
| `affichage` (reuse) | `core.display`, existing | `sun.max.fill` |
| `lune` | `core.moon` | `moon`, `moon.fill` |
| `contraste` | `core.contrast` | `circle.lefthalf.filled`, `circle.tophalf.filled`, `circle.bottomhalf.filled`, `triangle.lefthalf.filled` |
| `saturation` | `core.saturation` | `drop.halffull` |
| `temperature` | `core.temperature` | `thermometer.medium` |
| `tourbillon` | `core.swirl` | `hurricane` |
| `vagues` | `core.waves` | `water.waves` |

#### Lot 8: Map and places

| The owner's file | Symbol (+ `.fill`) | Replaces |
|---|---|---|
| `localisation` | `core.location` | `location`, `location.fill` |
| `localisation-barree` | `core.location.slash` | `location.slash` |
| `repere` | `core.mappin` | `mappin` |
| `repere-barre` | `core.mappin.slash` | `mappin.slash` |
| `repere-cercle` | `core.mappin.circle` | `mappin.circle`, `mappin.circle.fill` |
| `repere-cercle-barre` | `core.mappin.circle.slash` | `mappin.slash.circle` |
| `repere-sol` | `core.mappin.ground` | `mappin.and.ellipse` |
| `langue` (reuse) | `core.globe`, existing | `globe.europe.africa`, `globe.europe.africa.fill` |
| `ville-c-immeuble-l` (reuse) | `core.city`, existing | `building.2.fill` |
| `deplacer` | `core.move` | `arrow.up.and.down.and.arrow.left.and.right` |
| `trophee` | `core.trophy` | `trophy.fill` |
| `boutique` | `core.shop` | `storefront.fill` |
| `avion` | `core.airplane` | `airplane` |
| `calendrier` | `core.calendar` | `calendar` |
| `mallette` | `core.briefcase` | `briefcase` |

#### Lot 9: Wallet, emotes and celebrations

| The owner's file | Symbol (+ `.fill`) | Replaces |
|---|---|---|
| `coeur-cercle` | `core.heart.circle` | `heart.circle.fill` |
| `flamme` | `core.flame` | `flame`, `flame.fill` |
| `cadeau` | `core.gift` | `gift` |
| `palette` | `core.palette` | `paintpalette` |
| `appli-badge` | `core.app.badge` | `app.badge`, `app.badge.checkmark` |
| `lien-externe` | `core.link.external` | `arrow.up.forward.circle` |
| `couverts` | `core.food` | `fork.knife` |
| `feuille` | `core.leaf` | `leaf` |
| `ampoule` | `core.lightbulb` | `lightbulb` |
| `cotillon` | `core.party` (held to 95.72 units) | `party.popper`, `party.popper.fill` |
| `coeur` (reuse) | `core.heart`, existing | `heart` |
| `tasse` | `core.cup` | `cup.and.saucer` |
| `infini` | `core.infinity` | `infinity` |
| `main-salut` | `core.hand.wave` | `hand.wave` |
| `panier-retrait` | `core.cart.minus` | `cart.badge.minus` |
| `copyright` | `core.copyright` | `c.circle` |

#### Lot 10: Devices and connections

| The owner's file | Symbol (+ `.fill`) | Replaces |
|---|---|---|
| `telephone-mobile` | `core.smartphone` | `iphone`, `candybarphone` |
| `tablette` | `core.tablet` | `ipad` |
| `ordinateur` | `core.laptop` | `laptopcomputer`, `pc` |
| `appareils` | `core.devices` | `laptopcomputer.and.iphone` |
| `telephone-ondes` | `core.smartphone.waves` | `iphone.radiowaves.left.and.right` |
| `antenne` | `core.antenna` | `antenna.radiowaves.left.and.right` |
| `telephone-verrouille` | `core.smartphone.lock` | `lock.iphone` |
| `cle-scan` | `core.key.scan` | `key.viewfinder` |
| `serveur` | `core.server` | `server.rack` |
| `bouclier` | `core.shield` | `shield` |
| `securite-interactions` (reuse) | `core.shield.check`, existing | `checkmark.shield.fill` |
| `applis-liees` | `core.apps.linked` | `app.connected.to.app.below.fill` |
| `envoi` (reuse) | `core.send.message`, existing | `arrow.up` |

#### Lot 11: Documents and data

| The owner's file | Symbol (+ `.fill`) | Replaces |
|---|---|---|
| `document` | `core.document` | `doc.text` |
| `document-recherche` | `core.document.search` | `doc.text.magnifyingglass` |
| `archive` | `core.archive` | `doc.zipper` |
| `telecharger-document` | `core.document.download` | `arrow.down.doc` |
| `telecharger` | `core.download` | `arrow.down.circle`, `square.and.arrow.down` |
| `exporter` | `core.export` | `square.and.arrow.up` |
| `graphique` | `core.chart` | `chart.bar`, `chart.bar.doc.horizontal` |
| `sante-coeur` | `core.health` | `heart.text.square` |
| `transparence` | `core.transparency` | `checkerboard.rectangle` |
| `mouvement` | `core.motion` (held to 95.72 units) | `figure.walk.motion` |
| `bug` | `core.bug` | `ant` |

#### Lot 12: Beyond the inventory

| The owner's file | Symbol (+ `.fill`) | Replaces |
|---|---|---|
| `identification` | `core.tag` | `tag` |
| `commentaire-ouvrir` | `core.comment.open` | — (new, #3008: the comment's bubble with → in a disc, the quick composer's View comments; outline at rest, a control) |
| `commentaire-lien` | `core.comment.link` | — (new, #3008: the same with ↗, "opens elsewhere"; no place yet, in `awaitingPlaces`) |

**The two comment glyphs (#3008, drawn 2026-12-17)** replace no system glyph: they take the family's **optical size** (`"size": "optical"`, as Settings' sixteen), the bubble being the comment's (`commentaire-a-lignes`, read from its file by the owner's `lot12.py`). Built with `gen-family.swift … core.comment.open core.comment.link`; every other glyph is unchanged.
| `microphone` | `core.mic` | `mic`, `mic.fill` |

**The microphone (#3030, 2026-12-18)** is a redrawing, not a new glyph: the owner's capsule 18 × 25 on an arc cradle (r 17 about (32, 30)) and a stem, no base, the fill filling the capsule (`microphone()` in `sources/lot12.py`). It replaces #2459's traced drawing (a rounded head with three slits, `dev/symbols/mic/`, retired) under the same names, so `AppSymbol.mic` and `.micFill` and every site's face (#2777) are unchanged. Sized as the lots are, to `mic`'s optical size (68.176 units, read as the lots' were at 100 pt semibold, 2× bitmap; the same reading gives the manifest's `tag`, `number`, `checkmark`, `xmark` to 0.001), it stands 83.4 units tall, 15 pt at 12 pt semibold against `mic`'s 16 (`AppSymbolSizeTests` keeps the pair). At 13 pt, the shared post's and the map badge's size, the capsule's opening (19 px down the middle at 3×) and the gap between the capsule and the cradle (7 px) stay open, and the stem hangs below the cradle.

#### Already replaced (#2897, #2898, on `develop`)
Inventory glyphs the owner's table leaves out because their sites already wear the family's: `heart` (the like) → `core.heart`; `globe` → `core.globe`; `checkmark.shield`, `exclamationmark.shield`, `lock.shield` → `core.shield.check`; `person.badge.key` → `core.key`; `rectangle.portrait.and.arrow.right` → `core.logout`; `eye` → `core.eye`; `figure.2.and.child.holdinghands` → `core.family`; `internaldrive` → `core.storage`; `questionmark` → `core.help`; `battery.50` → `core.battery`; `building.columns` → `core.legal`; `creditcard` → `core.wallet`; `sun.max` → `core.display`.

#### Out of scope, by design
- **`apple.logo`** (Sign in with Apple) and **`g.circle`** (Google's mark): their sign-in guidelines require their own marks.
- **What UIKit draws by itself** (the inventory's section 3): the table rows' disclosure arrows (`chevron.forward`, `.disclosureIndicator`), the list rows' check accessory and the menus' checkmarks (`checkmark`), a search field's clear button (`xmark.circle.fill`) and Cancel, the share sheet's activity icons, the edit menu, the keyboard, the system pickers, sheets and controls, the passkey and Apple sheets, AVPlayer's controls, the Mapbox ornaments. Where the app draws one of those names itself (`checkmark`, `xmark`, `xmark.circle.fill`, `square.and.arrow.up` as images it sets), the site takes the `core.*` glyph above; what UIKit draws stays the system's.

#### Counts
- **The inventory**: 239 distinct glyphs, 238 SF Symbols and the heart of before. **222** of the SF Symbols are in the table above (with `tag`, not in the inventory, 223 names), **14** and the heart were replaced by #2897 and #2898, and **2** are out of scope: every one is mapped, **none left**.
- **The lots**: 161 new drawings (158, the tag and the two comment glyphs), 322 symbolsets, 16 reuse rows (14 existing glyphs: `compte` twice).

### Regenerate
```bash
cd dev/symbols/family/source
../../owner-trace/run.sh gen-family.swift ../../template-head.svg \
  ../../../../Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets ../.. \
  $(python3 -c "import json; print(' '.join(g['symbol'] for g in json.load(open('../manifest.json'))['glyphs'] if 'lot' in g))")
# the board
cd ../../owner-trace && ./compile.sh ../../../Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets /tmp/symbols
swift render-lots.swift /tmp/symbols ../family/previews/lots-overview.png ../family/manifest.json
```
Run without names, the recipe rebuilds the whole family: on 2026-12-15 all 432 symbolsets and their previews came out byte-identical to the committed ones.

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
- `redrawn-2026-12-19.png` (#3034): the emote, `develop`'s then the owner's redraw, outline and fill, at 13, 17, 22 and 28 pt, light and dark, beside the gallery, the heart and the star.
- `redrawn-2026-12-24.png` (#3165): the 36 redrawn glyphs, before and after, outline and fill, at 17 and 34 pt, light and dark.
- `part3-back-overlay.png`: the back button's chevron as the bar laid it from #2693 to #3165, the system's in red under the owner's, light and dark.
- `optical-centre-moved.png`, `optical-centre-settled.png` (#3165): the glyphs alone in a bubble that move to their visual centre, before and after, outline and fill, with the move in a bar; then the ones that lean and stay, with the reason. `OpticalCentreSheetTests` writes both when run with `TEST_RUNNER_BOARD_DIR=<this folder>`.

## Regenerate
```bash
cd dev/symbols/family/source
../../owner-trace/run.sh gen-family.swift ../../template-head.svg \
  ../../../../Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets ../..
```
