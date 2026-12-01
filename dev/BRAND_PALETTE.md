# Brand palette

The app's colours are one **theme**: **pink** — the primary `FF4A8D`, used almost everywhere, a cyan `00E5F5` as the brand's second colour, a gold crown for the gems (#2071) and a violet → cyan signature gradient (#2592, the owner, 2026-11-28). Code reads **roles** (`Palette`), never hex values or system hues picked on the spot.

- The raw colours live in **one file**: `Packages/Core/DesignSystem/Sources/DesignSystem/Tokens/BrandTheme.swift`.
- The roles live in `Palette.swift` beside it, and every role derives from `BrandTheme.current`.
- The decisions are recorded on #1124, #1169, #1178, #1190, #2062, #2282 and #2592. What came before is history: #2282's coral (the primary `FF1358`, the mint `16FFCB`, a violet → mint signature), which **the icon and the launch picture still wear until the logo issue** (§ The assets); the raspberry `EC1C75` and its raspberry → violet `9B5CFF` → mint `2EF0A8` signature (#2062), and before it the pink and violet palette (#1169–#1190: `F37AB4`, the violet `7C5CF0` / `6852C6` / `A78BFA`).

## Rules
- **Neutrals stay the system's.** Labels, backgrounds, fills, separators and `Surface` already adapt to dark mode, Increased Contrast and glass. `Palette` holds only the hues.
- **The post lists lie on the plain page** (#2243; the only style since #2290, Release included). The profile, the place page, For You's pages and the post sets lie on `Surface.plainPage` (white / black); their text posts are flat rows parted by `separator` hairlines, one device pixel and full width at every boundary, and the profile's and the place's header closes with the same line (#2289). A row's ink stands on one 16 pt column on both sides. A tile of words and a shelf's media card wear `Surface.cardOnPlainPage` there. Every other screen keeps the grouped grey (`Surface.page`) and its cards (`Surface.card`): Settings, the grouped lists, the sheets.
- **The UI is neutral** (#1169). The selected tab, secondary buttons, chips, the segmented selection and in-text mentions stay neutral.
- **The primary marks what matters**:
  - a screen's one primary action;
  - the system controls, through the app's tint (`AccentColor` and the main window's `tintColor`);
  - the unseen-story ring, the hearts, and every unread mark.
- **Every pill and badge is the solid primary** (`counter`), never a gradient, under a white count: the tab bar's badges, the bell's dot, the Messages selector's badges, the inbox's unread pills, the profile switcher's counts.
- **The cyan is the brand's second colour, not a UI colour** (#2282 § 3, the owner's pick; the cyan `00E5F5` since #2592, the mint `16FFCB` before). It is the signature's end. The theme holds it (`accent`, `accentText`, with a deep cyan for light grounds, where the cyan itself is 1.39:1 on the page), and one role reads it: the owner's two people after a friend's name (`friendsMark`, the deep cyan on light grounds and the cyan on dark ones; `friendsMarkOnMedia`, the cyan itself over a picture or a video; #2603), a passive mark. A place that wants the cyan is a follow-up the owner names, with the deep cyan on light grounds. The icon and the launch picture keep the mint until the logo issue.
- **The violet appears only inside the signature gradient**, never as a UI colour on its own.
- **Links, `@mentions` and `#hashtags` are a neutral grey** (`entityInk`), set apart by the semibold.
- **A filled button wears white** (`onPrimary`) in both appearances.
- **The loader wears the primary** (#2340, the owner 2026-11-12): its three pills `FF4A8D`, `FF80AF`, `FFA3C5` (#2592), one colour each, less saturated at each step (on the light page `F2F2F7` they measure 2.84, 2.10 and 1.67:1, on `1C1C1E` 5.36, 7.26 and 9.15:1). It left the signature, which #2147 masked through the pills.
- **The signature gradient** (`brandGradient`, #2282; its end the cyan since #2592) runs violet `7235FF` → cyan `00E5F5`, without the primary: a gradient from the primary to the cyan goes grey in the middle (`7F97C1`), where violet → cyan stays coloured through a clear blue (`398DFA`). **The unseen-story ring** (`storyRingGradient`, #2089) wears it; the loader left it (#2340). Under Increased Contrast the ring wears `signatureContrastStops`: opaque, the cyan end deepened to `009BA7` (3.01:1 on the light page). **White text never sits over its cyan half** (1.55:1), so no button wears it; it holds on the violet end (5.72:1).
- **The system red is for errors and destruction only.**
- **A warning is a yellow glyph with neutral words** (`Warning`).
- **Dark mode is not an inversion.** Roles near the contrast line have Increased Contrast values.
- **One theme only** (the owner, 2026-11-02). The Shop's paid accent themes (#1379) are retired.
- **The gems wear the crown's yellow** (#2071): `FFE600` wherever it reads (dark grounds, the washes), a bright gold `F5C000` on light grounds (the owner's pick, 2026-11-03), where the yellow is 1.27:1. The bright gold is under a glyph's 3:1 there, so the crown always stands beside its amount; Increased Contrast takes it to `A87C00`. The violet now lives only in the signature gradient. The saved star keeps its own gold (`FFC53D`), apart from the crowns.

## Roles

| Role (`BrandTheme`) | Used for | Light | Dark | IC light / dark |
|---|---|---|---|---|
| `primary` → `tint` | interactive glyphs, switches, selection, the tint | `FF4A8D` | `FF4A8D` | `C4084E` / `FF5795` |
| `primaryText` → `brandText` | text in the primary: a "See all", a text button | `E80E5F` | `FF4A8D` | `C4084E` / `FF5795` |
| `primaryFill` | a filled button's ground | `FF4A8D` | `FF4A8D` | `C4084E` / `C4084E` |
| `primarySolid` → `prominentFill`, `prominentGlassTint` | the prominent fill and the prominent glass's tint | `FF4A8D` | `FF4A8D` | — |
| `onPrimary` | the label on the fill | `FFFFFF` | `FFFFFF` | — |
| `primaryPressed` | the pressed fill | `D63772` | `D63772` | `B20444` / `D63772` |
| `primaryContainer` / `onPrimaryContainer` | soft selected grounds, the streak chip, tinted row actions | `FFE3ED` / `B20444` | `3D091C` / `FF80AF` | — |
| `counter` | every unread mark, pill and badge | `FF4A8D` | `FF4A8D` | `C4084E` / `C4084E` |
| `accent` | the cyan as a glyph; `friendsMarkOnMedia` reads its dark value in both appearances (§ 3) | `009BA7` | `00E5F5` | `00838C` / `00E5F5` |
| `accentText` → `friendsMark` | the cyan as text: the friends mark after a name (#2603) | `00838C` | `00E5F5` | `006F77` / `00E5F5` |
| `entityInk` | `@mentions`, `#hashtags`, links | `5E5E66` | `AEAEB4` | `48484F` / `C8C8CD` |
| `likes` | the likes' heart, glyph and coin | `FF4A8D` | `FF4A8D` | `C4084E` / `FF5795` |
| `gem` → `Palette.gem`, `GemSymbol.tint` | the gems' glyph, the crown | `F5C000` | `FFE600` | `A87C00` / `FFE600` |
| `gemText` → `GemSymbol.textColor` | a gem amount or price as text | `8A6400` | `FFE600` | `7A5800` / `FFE600` |
| `gemGround` → `GemSymbol.ground` | the wash under a price or a claim, at the reader's alpha | `FFE600` | `FFE600` | — |
| `saveGold` | the saved star | `FFC53D` | `FFC53D` | — |
| `signatureGradient` → `brandGradient`, `storyRingGradient` | the unseen-story ring (#2089); sRGB interpolation | `7235FF` 0 · `00E5F5` 1 | same | `signatureContrastStops`: `7235FF` · `009BA7`, opaque |
| `loaderSteps` → `loaderPillColors` | the loader's three pills, left to right, one opaque colour each (#2340): the primary, then its hue less saturated (HSB S 0.71 · 0.50 · 0.36, B 1), so they read as one gradient. Each lead wears its pill's colour at `loaderLeadOpacity` (0.45). Reduce Motion's dots are the same pills | `FF4A8D` · `FF80AF` · `FFA3C5` | same | the primary's IC value on all three, opaque: `C4084E` / `FF5795` |

### Measured contrast (WCAG 2.x)
The raised ground is `F2F2F7` in the light and `1C1C1E` in the dark in every column.

| Pair | Light | Dark | IC light | IC dark |
|---|---|---|---|---|
| `tint` on the page (white / black) | 3.17 | 6.62 | 6.01 | 7.05 |
| `tint` on the raised ground | 2.84 | 5.36 | 5.39 | 5.71 |
| `brandText` on the page (white / black) | 4.51 | 6.62 | 6.01 | 7.05 |
| `brandText` on the raised ground | 4.04 | 5.36 | 5.39 | 5.71 |
| white on `primaryFill` | 3.17 | 3.17 | 6.01 | 6.01 |
| white on `primaryPressed` | 4.52 | 4.52 | 7.01 | 4.52 |
| white on `counter` | 3.17 | 3.17 | 6.01 | 6.01 |
| `onPrimaryContainer` on `primaryContainer` | 5.83 | 7.14 | — | — |
| `accent` on the page / the raised ground | 3.36 / 3.01 | 13.53 / 10.96 | 4.54 / 4.07 | 13.53 / 10.96 |
| `accentText` on the page / the raised ground | 4.54 / 4.07 | 13.53 / 10.96 | 5.93 / 5.32 | 13.53 / 10.96 |
| the signature's violet `7235FF` on white (white text on it too) / the light page | 5.72 / 5.13 | 3.67 on black | — | — |
| the signature's cyan end on the light page (`F2F2F7`) | 1.39 (`00E5F5`) | — | 3.01 (`009BA7`) | — |
| `entityInk` on the page | 6.42 | 9.51 | 9.07 | 12.60 |
| `gem` (glyph) on the page / the raised ground | 1.69 / 1.51 | 16.57 / 13.43 | 3.79 / 3.39 | 16.57 |
| `gemText` on the page / the raised ground | 5.38 / 4.82 | 16.57 / 13.43 | 6.51 / 5.84 | 16.57 |
| `gemText` on a price bubble (`gemGround` at 0.16 / 0.35, on white) | 5.13 / 4.86 | 8.82 (at 0.16, on the card) | — | — |

- **`FF4A8D` is 3.17:1 on white**: past the 3:1 a glyph, the tint, the hearts and the counters need on white and on black. **On the light grouped grey (`F2F2F7`) it is 2.84:1**, under 3:1: the owner keeps it (#2592, choice 3), since glyphs sit mostly on white or on media, and Increased Contrast takes it to 5.39:1 there. A filled button's white label is semibold at the button's size, and a count on the mark is bold, so 3:1 holds for them, at 3.17 (the owner's choice 1: `FF4A8D` exactly, not a deeper fill).
- **Text in the primary wears `brandText`**: a deeper shade of the same hue in the light only (`E80E5F`, 4.51:1 on white and on the card, which is white in the light). In the dark it is the primary itself, 6.62:1 on black and 5.36:1 on the dark card. Increased Contrast takes it to `C4084E` in the light (6.01:1, the white label on the IC fill too) and lifts it to `FF5795` in the dark (7.05:1 on black).
- **The cyan is 1.55:1 on white and 1.39:1 on the light page**: invisible as a glyph or text there, so a light ground wears the deep cyan (`009BA7` for a glyph, `00838C` for text). Never white text on the cyan (1.55:1); black on it is 13.5:1.
- **Values moved from the issue's proposal** (#2592: a value that missed its target moved to the nearest one at the same hue that meets it): `primaryPressed` `DB3874` → `D63772` (a white label at 4.5:1; it read 4.35), `accent`'s light `00A4B0` → `009BA7` (3:1 on the light page, where the deep cyan glyph and the ring's IC end sit; it read 2.71), the loader's last step `FFAECC` → `FFA3C5` (S 0.36, clear of a grey; it was S 0.32).

Status colours stay the system's:
- success: `systemGreen`;
- error and destructive: `systemRed`;
- warning: `systemYellow`, as a glyph only.

### Not the theme
These sit in `BrandTheme.swift` only because they are hex. A theme change leaves them alone:
- `BrandNeutrals`: the grouped page's light grey, where the brand's contrast is measured;
- `BrandCosmetics`: the avatar frames' sweeps (gold, neon, aurora). A frame is a cosmetic item, the same object for everyone.

## The assets
Three assets hold the brand outside the code. `BrandAssetsGuardTests` (DesignSystem) reads each one:

| Asset | Holds | Checked against |
|---|---|---|
| `App/Resources/Assets.xcassets/AccentColor.colorset` | the app's tint: light, dark and the Increased Contrast pair (Xcode's "accent" is the **tint**: it carries the primary, not the cyan) | `BrandTheme.primary` |
| `App/Resources/Assets.xcassets/LaunchIcon.imageset` | the launch picture (#2340): the icon itself, the owner's renders copied byte for byte from their Desktop: `AppIcon-test-iOS-Default-1024@1x.png` (light) and `AppIcon-test-iOS-Dark-1024@1x.png` (dark), 1024 px with the icon's rounded corners as transparency. `Launch.storyboard` and its twin `LaunchViewController` show it at 120 pt on the page | the two files by appearance and their SHA-256; the storyboard names `LaunchIcon`; no `LaunchLogo` and no `LaunchScreen.storyboard` remain |
| `App/Resources/AppIcon.icon/icon.json` | the icon's solid ground, and the fill of its mint glass layer (the mark's echo). Both layers draw the one mark, `Assets/mark.svg` | **pinned on their own until the logo issue** (#2592): the ground `FF1358`, the mint layer `16FFCB`, each within one unit per sRGB channel once converted from `srgb:` or `display-p3:`. The logo issue re-ties them to `primary` and `accent` |

⚠️ **For now the icon and the app's primary differ** (`FF1358` against `FF4A8D`, the owner accepted it, #2592): the logo, the icon and the launch picture are redone in their own issue, and the launch renders keep their hashes until then.

The icon's mint layer is written in display-p3 (`0.46658, 0.98557, 0.80754`), the mint `16FFCB` within 0.4 of a unit. Its strength (0.4 fill alpha, 0.6 opacity) is the owner's: over the white mark it renders a pale grey (#2282, problem 1).

## Changing the theme
1. **Write the new values** in `BrandTheme.swift`: a new `BrandTheme` value, then point `current` at it. Call sites do not change, because they read `Palette`'s roles.
2. **Update the assets** until `BrandAssetsGuardTests` passes:
   - `AccentColor`'s four values (the primary's);
   - the launch picture: re-render the icon (light and dark, 1024 px) and replace `LaunchIcon.imageset`'s two files **under a new asset name** (and update the guard's hashes). iOS replays a cached snapshot of the launch screen in its zoom: a picture swapped inside the same asset kept the old one on screen (#2340);
   - the icon, in Icon Composer: copy the `.icon` byte for byte, and render it with `ictool` (light, dark, tinted, clear).
3. **Check the contrast.** `PaletteTests` and `PaletteThemeTests` measure every role where it is used, and `PaletteTests.everyRoleIsTheThemes` checks each role against `BrandTheme.current`. Update the table above.
4. **Update this document's tables.**
5. **Run the full suite and a Release build.** `Palette` is read everywhere.

If paid themes come back one day, a theme is a second `BrandTheme` value plus a trait that picks one.

## Contrast
`PaletteTests` checks every role where it is used, in both appearances (WCAG 2.x):
- glyph roles: 3:1 on `systemBackground` and `secondarySystemBackground`;
- text roles: 4.5:1 on `systemBackground` and the card;
- labels on brand grounds: 4.5:1, except a white label on the filled button and a count on the mark, 3:1 (the owner's floor, #2592);
- the primary on the light grouped grey: 2.8:1 (the owner's exception, #2592), 3:1 everywhere else;
- Increased Contrast: the tint 6:1 on white and 7:1 on black.

## Out of the palette, on purpose
- User content inks (`MediaTextPalette`, the text style bar).
- Flag colours (`FlagPalette`).
- Measured inks over pictures (`HeroInk`).
- Surfaces pinned dark or light (editor, capture, QR card).
- Debug art.
- Verified seals, which stay blue (the convention).
- White-labelled swipe actions, which keep their system grounds.

## Guards
- **`RawHueGuardTests`** (`Packages/Tools/RepoGuards`, #2371) has two scans over `App/` and `Packages/` (sources, not tests):
  - raw colours (`UIColor(red:`, `UIColor(hue:`) and the system hues the palette replaces. A file may keep one only with a reason on its list;
  - hex colour literals (`0xF37AB4`), which are allowed only in `BrandTheme.swift`.
- **`BrandAssetsGuardTests`** (DesignSystem) checks the three assets above.

Every pull request runs `RawHueGuardTests` (the RepoGuards lane). `BrandAssetsGuardTests` reads DesignSystem's own assets and runs in DesignSystem's lane.
