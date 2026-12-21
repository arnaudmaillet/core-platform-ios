import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import FeedInterface
import LaunchArguments
import MediaCore
import PostGrid
import PostSurfaces
import ThreadKit
import UIKit

/// What the full-screen feed's toolbar asks of its screen (#2387): the page
/// in front and its model, the viewer's saved pile, the sound the footer
/// offers, the author pill its leading item wears, and whether a bar change
/// may animate now.
///
/// A view controller: the toolbar is its navigation controller's, and its
/// items are the screen's `toolbarItems`.
@MainActor
protocol SnapToolbarComposerHost: UIViewController {
    var modelsByID: [PostID: FeedItemDisplayModel] { get }
    /// The settled page's model.
    var activeModel: FeedItemDisplayModel? { get }
    var unavailablePostIDs: Set<PostID> { get }
    var bookmarks: PostBookmarkStore { get }
    var imagePipeline: ImagePipeline { get }
    /// The pill the toolbar's leading item wears.
    var authorIdentityView: SnapAuthorIdentityView { get }
    /// On screen, and no transition or flight owns the bar's items.
    var canAnimateBarItems: Bool { get }
    /// The screen's layout (#2651).
    var layout: SnapPageLayout { get }
    /// #2651's bars: the default layout's footer.
    var layoutBars: SnapLayoutBars { get }
    /// A text page's toolbar items (#2844).
    var textPageToolbar: SnapTextPageToolbar { get }
    func soundFace(for model: FeedItemDisplayModel) -> SnapSoundFace?
    func presentSoundSheet()
    func snapCell(for id: PostID) -> SnapFeedCell?
}

/// The full-screen feed's bottom toolbar (#2387): its one set of items, built
/// once — the author pill's item, save, repost, the post's sound — their
/// faces for the page in front, and the bar's presence across pushes and
/// pops. A text page has its own (#2844, `SnapTextPageToolbar`).
///
/// ⚠️ THE ONLY WRITER OF THE SCREEN'S `toolbarItems`. The item set is built
/// once (`configureToolbarItems`), the author's item is re-minted in its slot
/// (`reinstallAuthorItem`), and a text page swaps in its run
/// (`refreshTextPage`). Every other change is made IN PLACE, on the item
/// that stays (bar contract, #2331).
///
/// ⚠️ SYNCHRONOUS WITH ITS SCREEN: every entry point runs in the caller's
/// turn, where the screen called it before — the settle (`updateBarChrome`),
/// the picture's change of owner (`updateViewportPlayback`), the appearance
/// and disappearance callbacks.
@MainActor
final class SnapToolbarComposer {
    private unowned let host: any SnapToolbarComposerHost

    init(host: any SnapToolbarComposerHost) {
        self.host = host
    }

    /// The navigation controller whose toolbar this feed is showing — held
    /// weakly across its own pop, when `navigationController` is already nil
    /// but the toolbar bookkeeping must still be settled (`viewDidDisappear`).
    private weak var toolbarHost: UINavigationController?
    /// The save star — a stock bar item (`SnapFooterToolbar`, #1679); a
    /// property because its image follows the active page's saved state.
    private(set) lazy var bookmarkItem = SnapFooterToolbar.makeSaveItem { [weak self] in
        guard let self, let model = self.host.activeModel else { return }
        self.toggleBookmark(for: model.id)
    }

    /// The one living toolbar's items (keep-and-stack): built once. The
    /// author pill's content changes inside its item (`showAuthor`), at a fixed
    /// width (`applyBarPillWidths`). The engagement no longer touches the
    /// footer — see `configureToolbarItems` for why the trailing ✕ left it.
    private(set) var defaultToolbarItems: [UIBarButtonItem] = []
    /// The toolbar's leading item: the author pill's, re-minted in its slot
    /// (`reinstallAuthorItem`).
    var authorItem = UIBarButtonItem()
    /// The post whose saved state the glyph draws — the page the bars last
    /// settled on. Nil before the first.
    private(set) var bookmarkGlyphPostID: PostID?
    /// The glyph's symbol as last drawn.
    private(set) var drawnBookmarkSymbol = AppSymbol.save.rawValue

    /// The author item's identifier: the AUTHOR's (#1791).
    ///
    /// iOS 26 treats two items with one identifier as ONE item: a fresh item
    /// under the SAME identifier swaps in a single frame, while a DIFFERENT
    /// identifier gets the bar's own replacement (the glass morphs between the
    /// two platters while the contents blur). So a new author is a different
    /// identifier — UIKit's transition — and the same author's item is
    /// re-minted only invisibly (`reinstallAuthorItem`). The follow badge is
    /// not part of it: a relation change is the badge's symbol replace (#925).
    /// No author yet (the pill before the first page) is the slot's own.
    static func authorItemIdentifier(for author: ProfileID?) -> String {
        guard let author else { return "feed.snap.author-pill" }
        return "feed.snap.author-pill." + author.rawValue
    }

    // MARK: - The author's item

    /// A fresh item wearing THE pill, under the slot's one identifier.
    func makeAuthorItem() -> UIBarButtonItem {
        let author = host.authorIdentityView.shownAuthor?.authorID
        return BarItems.container(id: Self.authorItemIdentifier(for: author), view: host.authorIdentityView)
    }

    /// Mints the author item for the pill shown now and swaps it into the
    /// toolbar. The SAME pill re-minted keeps its identifier, so the bar swaps
    /// it in one unseen frame — the landing install. A NEW author's pill has a
    /// new identifier, and `animated` hands it to UIKit's replacement (#1791).
    ///
    /// A fresh item is a fresh custom-view wrapper, measured at hand-over — the
    /// landing install's second guard, and the cure for a wrapper whose width
    /// drifted from the pill's (memory `bar-item-wrapper-drift`), should one.
    func reinstallAuthorItem(animated: Bool = false) {
        let previousItem = authorItem
        authorItem = makeAuthorItem()
        // The toolbar's leading item (#671).
        defaultToolbarItems = defaultToolbarItems.map { $0 === previousItem ? authorItem : $0 }
        guard var items = host.toolbarItems, let index = items.firstIndex(of: previousItem) else { return }
        items[index] = authorItem
        host.setToolbarItems(items, animated: animated)
    }

    // MARK: - The items

    /// The native bottom toolbar's content, left to right: the attribution
    /// bubble, the system flexible spacer, the actions bubble (bookmark +
    /// repost in ONE capsule), a fixed gap, the more bubble. Three *isolated*
    /// glass bubbles by construction — every item is a custom view, and
    /// custom views never join a shared item background — each on the 36pt
    /// bar-bubble invariant the top bar's controls already follow.
    ///
    /// Items are installed once; the bookmark glyph follows the active page in
    /// place, and a new author is a new pill in a new item, which UIKit
    /// transitions (`showAuthor`, #1791). Every action
    /// resolves the active post at action time, so none can act on a page the
    /// user has scrolled past.
    func configureToolbarItems() {
        // REPOST takes the share's place in the capsule and SHARE moved into
        // ⋯ (#671, `moreMenuActions`). SAVE LEADS, then repost — [🔖 ⇄]
        // (#865), the order VoiceOver reads.
        //
        // ⚠️ Repost has no action yet, and is drawn anyway — the same posture the gallery card's band takes
        // for the same glyph, and for the same reason: `CreatePost` carries
        // `parent_id` on the wire and `GalleryPost.isRepost` already reads it,
        // but `PostComposer` takes no parent, so there is no client path that
        // publishes one. Pressing it does nothing today.
        let repost = SnapFooterToolbar.makeRepostItem()
        repostToolbarItem = repost
        // ⚠️ THE SOUND TAKES SHARE'S PLACE (#1999, the owner 2026-11-01):
        // Share moved to the page's column, on the sound bubble's frame, and
        // the post's sound came here — the active page's cover, turning
        // while it plays; a tap opens the sound sheet. A stock container
        // (#1679) whose CONTENT follows the page, so paging never re-lays
        // out the bar.
        footerSoundButton.onTap = { [weak self] in self?.host.presentSoundSheet() }
        let sound = BarItems.container(id: SnapFooterToolbar.ID.sound, view: footerSoundButton, ownBackground: true)
        footerSoundItem = sound

        // ONE item set, for every state (#671):
        //
        //   [author pill] … [🔖 ⇄] [↪]
        //
        // The author pill leads, in the slot the audio capsule had; the sound
        // lives on the page (`SnapSoundBubbleButton`). Save and repost are
        // STOCK items side by side, so the bar puts them in one platter; the
        // separator gives Share its own (#1679). The toolbar is STATE-INVARIANT:
        // the comments exit is the nav bar's ✕, and the sort selector is the
        // nav bar's too (`setEngagedChrome`).
        defaultToolbarItems = [authorItem, footerFlexibleSpace, bookmarkItem, repost, shareSeparator, sound]
        #if DEBUG
        // `-no-toolbar`: the upper bound on what trimming the footer can buy.
        // Measured (push work, 3 runs): the floating bar's machinery costs ~45
        // ms cold and ~14 ms warm whatever is in it, against ~2 ms for one
        // platter fewer — the lever is architectural, not the item count.
        if LaunchArgument.noToolbar.isPassed() {
            defaultToolbarItems = []
        }
        #endif
        host.toolbarItems = footerToolbarItems()
    }

    /// Optimistic local toggle (no backend seam yet — see the set's comment);
    /// the glyph flips immediately, scoped to the acted-on post — the bar's
    /// star, and the column's (#2651). `then`: once saved or unsaved, for a
    /// second glyph drawing the same fact (a text page's card, #2704).
    func toggleBookmark(for id: PostID, then done: (() -> Void)? = nil) {
        guard !host.unavailablePostIDs.contains(id) else { return }
        MemberGates.perform(.save, from: host) { [weak self] in
            guard let self else { return }
            // The fill says it; the hand feels it, saving only (#803, #1881).
            Feedback.toggled(on: host.bookmarks.toggle(id.rawValue))
            refreshBookmarkGlyph(for: id)
            done?()
        }
    }

    /// Points the bookmark glyph at `id`'s state — called on toggle, when
    /// the active page changes, and when the saved fact of the post it draws
    /// changes anywhere (`savedObservation`).
    func refreshBookmarkGlyph(for id: PostID) {
        bookmarkGlyphPostID = id
        let saved = host.bookmarks.isSaved(id.rawValue)
        drawnBookmarkSymbol = Self.bookmarkSymbol(saved: saved)
        // The label follows the state, like the glyph: "Save" and "Saved" are
        // different offers, and a reader who cannot see the fill has only this.
        bookmarkItem.accessibilityLabel = saved ? "Saved" : "Save"
        bookmarkItem.image = SnapFooterToolbar.saveImage(saved: saved)
        host.snapCell(for: id)?.chrome.actionColumn.setSaved(saved)
    }

    /// The save glyph (#1128): the star, outline at rest; filled in the
    /// save gold once saved (`SaveStar`, the one contract, #1190).
    static func bookmarkSymbol(saved: Bool) -> String {
        SaveStar.symbol(saved: saved)
    }

    // MARK: - Toolbar visibility

    /// The toolbar's push/pop choreography — UIKit's, through UIKit's API.
    ///
    /// ⚠️ NATIVE CHROME IS UIKIT'S (see `TabBarRevealPolicy`). This used to
    /// show the bar unanimated and then fade its `alpha` 0 → 1 on the
    /// transition coordinator, and the grab faded it 1 → 0 with the finger.
    /// Both are gone: `setToolbarHidden(_:animated:)` is the whole of it, and
    /// with a transition in flight UIKit animates the change alongside it, the
    /// way it animates a navigation bar's items.
    ///
    /// ⚠️ THE GEOMETRY QUESTION the unanimated show used to answer: the bottom
    /// safe area has to be final before a zoom present's `layoutIfNeeded`
    /// bakes the flight replica's insets. UIKit's animated form commits the
    /// toolbar's frame (and the safe area it implies) as a model value inside
    /// its own animation block, so it is final before the transition lays
    /// anything out — `-dock-trace` prints the safe area either side of the
    /// call to prove it on a device.
    func presentToolbar() {
        guard let nav = host.navigationController else { return }
        toolbarHost = nav

        // The stack's toolbar is shown by this screen alone, so configuring
        // the shared instance here cannot fight another owner. Transparent
        // for the same reason the navigation bar is: full-bleed media, no
        // scroll-edge darkening, items carry their own legibility.
        let appearance = UIToolbarAppearance()
        appearance.configureWithTransparentBackground()
        nav.toolbar.standardAppearance = appearance
        nav.toolbar.compactAppearance = appearance
        nav.toolbar.scrollEdgeAppearance = appearance
        nav.toolbar.tintColor = Self.tint(onTextPage: textPageID != nil)
        // The 💬's hold, back on the shared bar with the text page (#2844).
        if textPageID != nil { host.textPageToolbar.attachHold() }

        // ⚠️ ONLY A PAGE WITH ITEMS SHOWS THE BAR (#2667): a media page has
        // none (#2651) and leaves it hidden — the profile popped off it hid
        // it alongside the pop, and showing it again here cancelled that hide,
        // so the profile's items stayed over the post to the pop's end. The
        // page keeps the bar's zone itself (`holdToolbarZone`).
        let hidden = (host.toolbarItems ?? []).isEmpty
        holdToolbarZone()
        guard nav.isToolbarHidden != hidden else { return }
        #if DEBUG
        let safeBefore = host.view.safeAreaInsets.bottom
        #endif
        nav.setToolbarHidden(hidden, animated: host.transitionCoordinator != nil)
        #if DEBUG
        if LaunchArgument.dockTrace.isPassed() {
            host.view.layoutIfNeeded()
            print("[dock] feed toolbar hidden=\(hidden) animated=\(host.transitionCoordinator != nil)"
                + " safeB \(safeBefore) -> \(host.view.safeAreaInsets.bottom)"
                + " alpha=\(nav.toolbar.alpha)")
        }
        #endif
    }

    /// The bar's presence for the page in front, once its items changed
    /// (#2667): up over a page with items (a text page's own, #2844; the
    /// classic layout's media page), down over the default layout's media
    /// page — animated by UIKit.
    ///
    /// ⚠️ ALSO WHILE THE SCREEN ARRIVES: a text post opened cold is a media
    /// page until its first settle (`arrivalHasMedia`), which lands inside
    /// the opening — skipped there, the bar kept the media page's state over
    /// the text page. Only while this screen is the stack's top: leaving,
    /// the bar is the next screen's.
    private func showToolbarIfItHasItems(animated: Bool) {
        guard let nav = host.navigationController, nav.topViewController === host else { return }
        let hidden = (host.toolbarItems ?? []).isEmpty
        if nav.isToolbarHidden != hidden {
            if hidden {
                nav.setToolbarHidden(true, animated: animated && host.view.window != nil)
            } else {
                // ⚠️ SHOWN WHERE IT STANDS, NOT ANIMATED IN (#2855, the owner's
                // device check 2026-12-12). A hidden bar spans the whole screen
                // (measured: {0, 0, 402, 874}), and its new run took its first
                // layout inside UIKit's show animation: "All 2 comments" and its
                // glyphs flew in from mid-page or the top-left. Laid out here,
                // unanimated, the run is in place on its first frame.
                UIView.performWithoutAnimation {
                    nav.setToolbarHidden(false, animated: false)
                    nav.view.layoutIfNeeded()
                }
            }
        }
        holdToolbarZone()
    }

    /// Keeps the bar's zone in the page's bottom safe area (`SnapToolbarZone`):
    /// a media page's while the bar is down, and the classic layout's while
    /// its bar is up but UIKit has not given the zone yet (the bar's inset
    /// lands a layout pass after the bar: 86 → 34 → 86 pt, measured), a text
    /// page's too (#2844). The page's own inset is what UIKit's leaves out. Called from
    /// every safe-area change, so a bar shown or hidden by another screen is
    /// matched in the same layout pass.
    func holdToolbarZone() {
        guard let window = host.view.window else { return }
        let own = host.additionalSafeAreaInsets.bottom
        let provided = host.view.safeAreaInsets.bottom - own
        let indicator = window.safeAreaInsets.bottom
        let barUp = host.navigationController.map { !$0.isToolbarHidden } == true
            && !(host.toolbarItems ?? []).isEmpty
        if barUp, host.navigationController?.topViewController === host, host.transitionCoordinator == nil {
            SnapToolbarZone.learn(provided: provided, indicator: indicator)
        }
        let extra = SnapToolbarZone.extraInset(
            // ⚠️ OVER THE PAGE HANDED THE BAR, NOT THE SETTLED ONE (#2855, the
            // owner's device check): handed a media page mid-swipe, the bar went
            // down while the settled page was still the text page left, the zone
            // was let go, and no later change asked again — the media pages'
            // action row sat on the home indicator, over their caption.
            reserving: !defaultToolbarItems.isEmpty && (host.layoutBars.ownsToolbar(over: handedModel) || barUp),
            provided: provided, indicator: indicator, zone: SnapToolbarZone.height
        )
        #if DEBUG
        if LaunchArgument.dockTrace.isPassed() {
            print("[zone] hidden=\(host.navigationController?.isToolbarHidden ?? true)"
                + " items=\(host.toolbarItems?.count ?? 0) safeB=\(host.view.safeAreaInsets.bottom)"
                + " provided=\(provided) extra \(own) -> \(extra) zone=\(SnapToolbarZone.height)")
        }
        #endif
        guard abs(extra - own) > 0.5 else { return }
        host.additionalSafeAreaInsets.bottom = extra
    }

    /// The exit leg: UIKit hides the toolbar, alongside whatever transition is
    /// carrying the feed away (the percent-driven slide scrubs it with the
    /// finger; the zoom pop runs it on the transition clock; the free-floating
    /// grab runs it over the post-release remainder, exactly like the
    /// navigation bar's own item cross-fade on that leg). A cancelled close
    /// re-appears this screen, and `presentToolbar` puts it back the same way.
    func concealToolbar() {
        host.textPageToolbar.detachHold()
        guard let nav = host.navigationController, !nav.isToolbarHidden else { return }
        // Hand the bar over intact when the incoming screen is a toolbar
        // owner too (the profile's filter tray): it adopts the shared
        // instance and reconfigures it in its own viewWillAppear — hiding it
        // here would fight that presentation, the flash this rule replaces.
        if successorUsesToolbar(on: nav) { return }
        // Instant paths (tab switch) have no transition to ride.
        nav.setToolbarHidden(true, animated: host.transitionCoordinator != nil)
    }

    /// Deterministic backstop for the toolbar's hide, in the one callback
    /// that fires only for *completed* disappearances. If the hide above was
    /// undone or never ran, settle it here so the screen underneath can never
    /// inherit a visible empty toolbar. Unanimated: nothing of this screen is
    /// on display any more.
    func settleToolbarAfterDisappearance() {
        guard let nav = toolbarHost, !nav.isToolbarHidden,
              nav.topViewController !== host else { return }
        // Same handover rule as concealToolbar: a successor that shows its
        // own toolbar owns the bar now — settling it hidden would strand
        // that screen's chrome.
        host.textPageToolbar.detachHold()
        if successorUsesToolbar(on: nav) { return }
        nav.setToolbarHidden(true, animated: false)
    }

    /// Whether the navigation stack's current top — the screen this feed is
    /// disappearing underneath or popping back to — presents toolbar items of
    /// its own. `topViewController` is already the successor by the time the
    /// disappearance callbacks run.
    private func successorUsesToolbar(on nav: UINavigationController) -> Bool {
        guard let top = nav.topViewController, top !== host else { return false }
        return top.toolbarItems?.isEmpty == false
    }

    // MARK: - The post actions

    /// The toolbar's post actions — save, repost, ⋯ — for the page in front:
    /// disabled on a post no one may act on (#1409), never removed, so the
    /// bar keeps its shape from page to page.
    func applyToolbarPostActions(for id: PostID) {
        let available = !host.unavailablePostIDs.contains(id)
        bookmarkItem.isEnabled = available
        repostToolbarItem?.isEnabled = available
        footerSoundItem?.isEnabled = available
        footerSoundButton.isUserInteractionEnabled = available
        // The settled page's toolbar: a text page's own (#2844).
        refreshTextPage(for: host.modelsByID[id], animated: true)
    }

    private(set) var repostToolbarItem: UIBarButtonItem?
    /// The footer's trailing item: the active page's sound (#1999).
    private(set) var footerSoundItem: UIBarButtonItem?
    /// What it draws: the record, as the page's bubble drew it, on the bar's
    /// 36 pt bubble.
    let footerSoundButton: SnapSoundBubbleButton = {
        let button = SnapSoundBubbleButton()
        button.isHidden = false
        button.accessibilityIdentifier = SnapFooterToolbar.ID.sound
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: SnapFooterToolbar.bubbleSide),
            button.heightAnchor.constraint(equalToConstant: SnapFooterToolbar.bubbleSide),
        ])
        return button
    }()

    /// The footer's sound for `model`, in place (#1999): its cover, or the
    /// greyed note for a media post with none (#683).
    func refreshFooterSound(for model: FeedItemDisplayModel) {
        footerSoundButton.setFace(host.soundFace(for: model), pipeline: host.imagePipeline)
    }

    // MARK: - A text page's own toolbar (#2844)

    /// The page the bar was last handed to (`refreshTextPage`): ahead of the
    /// settled one through a page change, and the page whose zone is held.
    private(set) var handedModel: FeedItemDisplayModel?

    /// The text page in front, nil on a media page. ⚠️ A TEXT PAGE HAS ITS
    /// OWN TOOLBAR (#2844, the owner 2026-12-11), in place of the composer
    /// bar it had (#2704): `[↑↓] [══ load more comments ══] [💬]`
    /// (`SnapTextPageToolbar`). Its card still holds the like, the star and
    /// the share and names the author.
    private(set) var textPageID: PostID?

    /// Points the toolbar at `model`: a text page's own run, or the media
    /// footer. Only a change of list hands the run over, animated where the
    /// bar can be seen (R3).
    func refreshTextPage(for model: FeedItemDisplayModel?, animated: Bool) {
        if let model { handedModel = model }
        let id = model.flatMap { $0.mediaURL == nil ? $0.id : nil }
        // The zone follows the page handed the bar, run changed or not.
        guard id != textPageID else { return holdToolbarZone() }
        textPageID = id
        let items = footerToolbarItems(over: model)
        if !(host.toolbarItems ?? []).elementsEqual(items, by: ===) {
            host.setToolbarItems(items, animated: animated && host.canAnimateBarItems)
        }
        // Its glyphs in the page's ink: white over a media page's black, the
        // label's over a text page's ground.
        host.navigationController?.toolbar.tintColor = Self.tint(onTextPage: id != nil)
        if id == nil {
            host.textPageToolbar.leave()
            host.textPageToolbar.detachHold()
        } else {
            host.textPageToolbar.attachHold()
        }
        showToolbarIfItHasItems(animated: animated)
    }

    /// The text page's run changed (#3020, the jump came or went): handed
    /// over, animated where the bar can be seen, so UIKit morphs the bar —
    /// the staying items the same instances (R3).
    func refreshTextPageRun() {
        guard textPageID != nil else { return }
        let items = footerToolbarItems()
        guard !(host.toolbarItems ?? []).elementsEqual(items, by: ===) else { return }
        host.setToolbarItems(items, animated: host.canAnimateBarItems)
    }

    /// The footer as it stands: a text page's own run; the default layout's
    /// media footer is the page's (#2651), the classic layout's the items.
    func footerToolbarItems(over model: FeedItemDisplayModel? = nil) -> [UIBarButtonItem] {
        guard !defaultToolbarItems.isEmpty else { return [] }
        if let textPageID { return host.textPageToolbar.items(for: textPageID) }
        return host.layoutBars.toolbarItems(over: model) ?? defaultToolbarItems
    }

    /// The bar's glyphs' ink for the page in front.
    static func tint(onTextPage: Bool) -> UIColor {
        onTextPage ? .label : .white
    }

    /// #2651's bars changed (the page): the footer
    /// handed over again, only when its list changed (R3).
    func refreshLayoutItems(animated: Bool) {
        guard textPageID == nil, !defaultToolbarItems.isEmpty else { return }
        let items = footerToolbarItems()
        guard !(host.toolbarItems ?? []).elementsEqual(items, by: ===) else { return }
        host.setToolbarItems(items, animated: animated)
        showToolbarIfItHasItems(animated: animated)
    }

    /// The footer's spacer and Share's own bubble.
    private let footerFlexibleSpace = UIBarButtonItem.flexibleSpace()
    private let shareSeparator = BarItems.separator()
}
