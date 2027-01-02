# Bar contract

The rules for every toolbar and navigation bar in the app. The owner settled them on 2026-10-24, from the profile card's toolbar (#1678 / PR #1680). Issue #1679 tracks applying them to every screen. The code side is `BarItems` (DesignSystem), and `BarContractGuardTests` keeps new screens to it.

## Why

iOS 26+ Liquid Glass bars draw and animate their own items. Every hand-made variant we tried looked wrong on device:
- a `UIButton` restyled inside a spring of ours cross-faded two titles over each other;
- with no item identifiers, UIKit matched Follow with the bell that replaced it and morphed one into the other.

What works is to **let the bar draw every bubble** and **let UIKit animate every change**, telling it which items are the same.

Measured on iOS 27 (iPhone 18 Pro simulator, 2026-10-24):
- A native title item cannot stretch: `width` is ignored for `.prominent` and plain items alike.
- A native item does not animate a change of its own title or style. Changing it in place, even inside `UIView.animate`, swaps in one frame.
- A custom view in an item **without** `hidesSharedBackground` gets the bar's own bubble, press highlight and `.prominent` tint, and it can stretch.
- Without identifiers, UIKit matches items by position across a rebuild.
- Matched by position, a new instance morphs (#2878, measured on the full-screen reader's top bar, 2026-12-13): with no identifier on either item, `setRightBarButtonItems(_:animated: true)` blurs the old value out, morphs the bubble's width and blurs the new value in, about 0.3 s. Under the same identifier the new instance swapped in one frame; under two identifiers the old one went in one frame and the new one blurred in at its own width.
- An identifier is not enough (#2331, filmed on the profile card, 2026-11-11). UIKit runs its content transition (the blur out and back, about 3 frames) on a matched item that is a **new instance**, even when its title or glyph is the same. Requested turning back into Follow made Message and the QR flicker with it.
- That transition is the one to use for a state people must see change (#3164, filmed on the sound sheet's toolbar, 2026-12-25). Save turning into Saved is a new instance under the **same** identifier, handed over with `setToolbarItems(_:animated: true)`: the star and the word blur into the new ones in about 10 frames, a tap in the middle takes over, and neither its bubble nor its neighbours move. Under another identifier, or none, the bubble swells for about 10 frames and touches its neighbours. `setSymbolImage(_:contentTransition: .replace)` fills the star in the bar's ink and turns it gold on its last frame, and a word has no such transition. (A navigation bar swapped the same thing in one frame: #2878, above.)
- In a toolbar the same identifier also animates a change of width (#3263, filmed in a test app on iOS 27, 2027-01-01). The full-screen reader's count, on another post where it reads differently, is a new instance under its identifier: the old count blurs into the new one, its bubble glides to its new width and the stretched field beside it follows, about 0.25 s. The item that leaves must keep its old words: dressed for the new post first, it shows the new count twice. On the same post the count changes in place.

## The rules

| | Rule | How |
|---|---|---|
| R1 | **Icons are native.** An icon-only control is never a `UIButton` (or any view) in a custom view. Two icons side by side are two items sharing the bar's platter, never a `UIStackView` of buttons. | `BarItems.icon(id:image:label:action:)` / `…menu:)`, which centre the glyph for the eye in its bubble (`OpticalCentre`, #3165) |
| R2 | **Every item has an identifier**, stable and named by function (`<screen>.<role>`). An item that appears on several screens keeps one shared identifier. The one exception: a value the bar morphs from one instance to the next (the reader's "1/n" on another post, #2878) has none. | every `BarItems` maker takes `id` but `morphingContainer(view:)`; shared ones in `BarItems.SharedID` (wallet, search, bell) |
| R3 | **UIKit animates, and only what changed (#2331).** An item that stays keeps its instance. A state-only change (a word, a prominence, a glyph, a loader) is made on the item in place, with no `set…Items`, and shows in one frame. When the change must be seen (a toggle whose word or glyph is its answer, #3164; another post's count, #3263), that item alone is made again under its identifier (the store's `variant`), and the bar morphs it. The group is set animated only when its list of items changes (an item comes or goes, or the order changes), and the staying items are the same instances then too. The trailing group goes through `setOwnTrailingBarItems`. Never `UIView.animate` / `UIView.transition` around bar items or a bar. (One exception, the full-screen reader's own `SnapReaderBar`, #3160: the whole bar fades in and out with the screen, its items never.) | `BarItemStore`: `item(_:variant:make:update:)`, `separator(before:)`, `apply(toolbar:/leading:/trailing:…)`; `BarItems.update(stretched:…)`; an icon at work, `BarItems.setBusy(_:on:label:)` (#3162) |
| R4 | **No "•••".** A bar never overflows into UIKit's automatic overflow menu. Every bar fits an iPhone SE (375pt) at the app's largest text size (XXXL, `TextSizeCeiling`). A screen with conditional items states its width budget. | check on the SE simulator at XXXL; `-header-audit` |
| R5 | **Wide items.** A control that takes the free width is a plain view holding its word, in an item whose bubble the bar draws. A field that opens a composer is one too, its placeholder leading (#3090). Two side by side are tied to one width (#3164). | `BarItems.stretched(id:title:prominent:action:)`, `BarItems.field(id:placeholder:on:action:)` (`StretchedBarLabel`), `sharesWidth(with:)` |
| R6 | **Complex containers are the only other custom views.** These are views a stock item cannot draw, each with an identifier. Their content changes are theirs to animate. | `BarItems.container(id:view:)` |
| R7 | **Toggles stay native.** A toggled glyph (save star, bell, flash, bookmark) is the item's `image`, from `SaveStar` / `AppSymbol` / `BarSymbol`. The action carries no image: a `UIAction`'s image is re-applied to its item when it fires. | `BarItems.icon` + `item.image = BarItems.glyph(…)`, or a new item to have the bar morph it (R3) |
| R8 | **A screen is left by a ✕ at the top left, never by the word "Cancel"** (#3271). Its action ("Next", "Save", "Create") is native and prominent at the top right, and there is no title where the right side holds two buttons. Making something new is full screen, rising from the bottom (a post, a channel); changing something that exists is a sheet; both wear this bar. The one exception is Search's Filters, whose "Cancel" puts the old filters back. | `BarItems.icon(id: "<screen>.cancel", image: AppSymbol.closeMark.image(role: .control), label: "Cancel")` |

### Allowed containers (R6)

- **Person pill** (`SnapAuthorIdentityView`, `PersonBarItem`): avatar, name, handle, follow badge. It blurs one author into the next itself; the owner accepted this as an exception (2026-10-24).
- **Wallet badge** (`WalletBadgeButton`): `BarItems.SharedID.walletBalance` everywhere. It is re-minted when its width changes, because the bar freezes an item's width when the item is made.
- **Gems balance** (country shop).
- **Selector strips** (`PagedTabBar` through `SelectorToolbarItem`, or `BarSelectorItem` in a paged tab root's leading group right of the bell — For You, Messages (#2337) — which fits it to the room the bar leaves, 15pt or 13pt, never a `•••`; `IconSelectorBar`, `IconActionBar`).
- **Search fields.** Inbox and relationships move to `UISearchController` (owner, 2026-10-24).
- **Segmented controls** (wallet stakes, activity).
- **Toasts** (`NavigationBarToasts`).
- **Page counter** (`SnapPageCounterItem`): the reader's "1/n", `BarItems.morphingContainer`, a new item per post so the bar morphs it, its words in place for a page turned (#2878).
- **Sound pill** (`SoundPillView`), **day pill** (`SnapBarDayPill`, a custom view only so it can truncate), **comment sort** (`SnapCommentSortButton`, glyph + title + menu).
- ⚠️ **A custom view a bar hosts is placed by the bar, not by you** (#2651, measured on iOS 27.2): the bar hosts it at x 0 and moves it afterwards (25, 27, then 33 pt in through a map present) without re-laying it out, and a zoom present scales the bar with the card. Geometry read off the window during a present is therefore wrong until the bar is done, and an item drawn against it jumps at the landing — held back until the bar is done, it shows late. Layout 1's danmaku left the toolbar for the page for that reason: content that must stand still through a present belongs to the page, not to a bar. "Add a comment…" went with it and came back (#3090, `SnapPageToolbar`): it is a control of the screen, the same on every page, and it comes and goes with the reader's own bar (`SnapReaderBar`, #3160): a `UIToolbar` the screen stands in the stack's view, drawn 40 pt high, the stack's own toolbar hidden.

## Checklist for a new screen with a bar

1. Build every item through `BarItems`, and give each one an identifier by function.
2. Keep the bar's items in a `BarItemStore`, one per group. On a state change, dress the kept items in place (or re-make the one that must be seen changing, by its `variant`), and hand the group over through the store, which sets it animated only when its list changed. Add no animation of your own.
3. Icons are `BarItems.icon`, wide words are `BarItems.stretched`, and anything else is a listed container.
4. Run the screen on the iPhone SE simulator at XXXL and check that nothing collapses into "•••".
5. `BarContractGuardTests` fails on a new `UIBarButtonItem(customView:`, `hidesSharedBackground = true`, `SnapNavControls.make…` or `morphNavigationBar(` outside its baseline, on an item that says "Cancel" (R8), and on a glyph set on an item without `BarItems.glyph(…)`. A change that converts a screen lowers that baseline. A screen whose bars are kept by a `BarItemStore` joins `keptBarHosts`, and the guard then fails on any direct `set…Items(` there.
6. `-header-audit` prints a `CONTRACT` line per surface listing items with no identifier and controls in custom views.
