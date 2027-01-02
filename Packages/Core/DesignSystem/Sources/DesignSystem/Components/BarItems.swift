import UIKit

/// THE BAR CONTRACT (#1679, the owner 2026-10-24) — the one way a toolbar or
/// navigation bar item is made. `dev/BAR_CONTRACT.md` states the rules; this
/// is what makes them the easy path:
///
/// - **R1 — icons are native.** `icon(id:…)` is a `UIBarButtonItem(image:)`
///   with an action or a menu: the bar draws its glass, its press, its menu.
///   Never a `UIButton` in a custom view.
/// - **R2 — every item has an identifier**, by function, so UIKit matches
///   items across rebuilds and pushes and animates them itself. Every maker
///   here takes one but `morphingContainer`, whose new instances the bar
///   morphs because it matches them by their place (#2878, measured).
/// - **R3 — UIKit animates, and only what changed (#2331).** An item that
///   stays keeps its INSTANCE (`BarItemStore`): a matched but new item gets
///   the bar's content transition — the blur out and back — even with the
///   same word or glyph. A state change updates its item in place; the group
///   is set (`setToolbarItems(_:animated:)` / `set…BarButtonItems(_:animated:)`,
///   `setOwnTrailingBarItems` for the trailing group) only when its list of
///   items changes, and the staying items are the same instances then too.
/// - **R5 — wide items** are `stretched(…)`: a plain view whose bubble the
///   BAR draws (glass, press, `.prominent` tint), stretched to the free width
///   — never a `UIButton` with a glass of its own (`hidesSharedBackground`).
///   A field that opens a composer is one too, its words leading
///   (`field(…)`, #3090).
/// - **R6 — complex containers** (a person pill, the wallet badge, a
///   selector strip, a search field) are `container(id:view:)`, and only
///   those: a view a stock item cannot draw.
@MainActor
public enum BarItems {
    /// Identifiers an item keeps on every screen it appears on, so a push
    /// carries it across instead of fading one out and another in.
    public enum SharedID {
        public static let walletBalance = "shell.wallet-balance"
        public static let search = "foryou.search"
        public static let notificationsBell = "shell.notifications-bell"
    }

    /// An icon-only control (R1): a stock image item running `action`.
    /// `label` is what VoiceOver says. The action carries no image — a
    /// `UIAction`'s image is re-applied to its item when it fires, which
    /// would undo a toggled glyph set on the item.
    public static func icon(
        id: String, image: UIImage?, label: String, action: @escaping () -> Void
    ) -> UIBarButtonItem {
        let item = UIBarButtonItem(image: glyph(image), primaryAction: UIAction { _ in action() })
        item.identifier = id
        item.accessibilityLabel = label
        return item
    }

    /// A glyph as an icon item wears it: centred for the eye in the bar's
    /// bubble (`OpticalCentre`, #3165). `icon(…)` applies it; a glyph set on
    /// an item later (a toggle, a bell) goes through here too, or it would
    /// jump.
    public static func glyph(_ image: UIImage?) -> UIImage? { image?.standingAlone(drawnAt: symbolConfiguration) }

    /// The size a bar draws a symbol item at, whatever the image's own.
    public static let symbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .large)

    /// An icon-only control opening `menu` (R1).
    public static func icon(id: String, image: UIImage?, label: String, menu: UIMenu) -> UIBarButtonItem {
        let item = UIBarButtonItem(image: glyph(image), menu: menu)
        item.identifier = id
        item.accessibilityLabel = label
        return item
    }

    /// A titled control — `prominent` for the screen's one primary action.
    /// It is as wide as its word: a title item's `width` is ignored on
    /// iOS 27 (prominent and plain alike, measured 2026-10-24); for the free
    /// width, `stretched(…)`.
    public static func title(
        id: String, title: String, prominent: Bool = false, action: @escaping () -> Void
    ) -> UIBarButtonItem {
        let item = UIBarButtonItem(title: title, primaryAction: UIAction { _ in action() })
        item.identifier = id
        if prominent { item.style = .prominent }
        return item
    }

    /// "Drafts (3)", on every screen that makes a post: a NEW item for each
    /// count, under one identifier, so the bar morphs it (R3).
    public static func drafts(id: String, count: Int, action: @escaping () -> Void) -> UIBarButtonItem {
        title(id: id, title: count == 0 ? "Drafts" : "Drafts (\(count))", action: action)
    }

    /// A titled control opening `menu` — a quiet state that offers to undo
    /// itself (the full-screen page's Requested, #2409).
    public static func title(id: String, title: String, menu: UIMenu) -> UIBarButtonItem {
        let item = UIBarButtonItem(title: title, menu: menu)
        item.identifier = id
        return item
    }

    /// A control that takes the bar's free width (R5): `StretchedBarLabel` in
    /// an item whose bubble the bar draws — `prominent` tints it as the
    /// bar's own `.prominent` style does. It hugs nothing and asks, at the
    /// lowest priority, for more room than any bar has, so the bar gives it
    /// exactly what the other items leave (#304, #1678).
    ///
    /// An `image` leads the word (a glyph that says what the tap does, e.g.
    /// the notifications' bell).
    ///
    /// `busy` (#1775): the control at work — the kit's loader in the glyph's
    /// place, and no tap. A host keeping the item (`BarItemStore`) turns it
    /// in place (`update(stretched:…)`, #2331).
    ///
    /// Two of them side by side: `StretchedBarLabel.sharesWidth(with:)` gives
    /// each half of the bar, and `maximumTextSize` stops their words where
    /// half a narrow bar would cut them (#3164).
    public static func stretched(
        id: String, title: String, image: UIImage? = nil, prominent: Bool = false,
        busy: Bool = false, maximumTextSize: UIContentSizeCategory? = nil, height: CGFloat = bubbleHeight,
        action: @escaping () -> Void
    ) -> (item: UIBarButtonItem, label: StretchedBarLabel) {
        let label = StretchedBarLabel(
            title: title, image: image, ink: prominent ? .white : .label, busy: busy,
            maximumTextSize: maximumTextSize, action: action
        )
        label.stretches = true
        // 999, never required: the bar's first pass pins its item wrapper to
        // the raw intrinsic size.
        let tall = label.heightAnchor.constraint(equalToConstant: height)
        tall.priority = .init(999)
        tall.isActive = true
        let item = UIBarButtonItem(customView: label)
        item.identifier = id
        if prominent { item.style = .prominent }
        return (item, label)
    }

    /// A field that opens a composer (#3090): the bar's stretched item
    /// reading as one — its placeholder leading, regular, in the ink of the
    /// `ground` under the bar (`PlaceholderInk`); a bar that passes from a
    /// page to a picture gives the label that ground's (`ink`). It never
    /// takes the keyboard itself.
    ///
    /// ⚠️ IT LEAVES THE SCREEN'S LEADING EDGE TO THE BACK SWIPE: the item
    /// leads the bar, so on a narrow phone it reaches into the edge a back
    /// swipe starts from (`StretchedBarLabel.backSwipeEdge`).
    public static func field(
        id: String, placeholder: String, on ground: PlaceholderInk.Ground = .page,
        height: CGFloat = bubbleHeight, action: @escaping () -> Void
    ) -> (item: UIBarButtonItem, label: StretchedBarLabel) {
        let label = StretchedBarLabel(
            title: placeholder, ink: PlaceholderInk.color(on: ground), weight: .regular, action: action
        )
        label.stretches = true
        label.leadsItsWords = true
        label.leavesBackSwipeEdge = true
        let tall = label.heightAnchor.constraint(equalToConstant: height)
        tall.priority = .init(999)
        tall.isActive = true
        let item = UIBarButtonItem(customView: label)
        item.identifier = id
        label.item = item
        return (item, label)
    }

    /// A kept stretched item's new state, IN PLACE (#2331): its word, its
    /// glyph, its loader, and its prominence — the bar's `.prominent` tint on
    /// the item, the ink on the label, as `stretched(…)` makes them. No new
    /// item, so the bar redraws nothing else. A property already right is
    /// not written again.
    public static func update(
        stretched item: UIBarButtonItem, title: String, image: UIImage? = nil, prominent: Bool = false,
        busy: Bool = false
    ) {
        if let label = item.customView as? StretchedBarLabel {
            label.title = title
            label.image = image
            label.ink = prominent ? .white : .label
            label.isBusy = busy
        }
        let style: UIBarButtonItem.Style = prominent ? .prominent : .plain
        if item.style != style { item.style = style }
    }

    /// A word with its glyph, as wide as they are — what a stock item cannot
    /// draw (given an image and a title it shows only the image): the same
    /// plain view as `stretched`, not stretched, in an item whose bubble the
    /// BAR draws. Never a `UIButton` in a custom view (R1).
    public static func labeled(
        id: String, title: String, image: UIImage?, ink: UIColor = .label,
        textStyle: UIFont.TextStyle = .body, height: CGFloat = bubbleHeight, action: @escaping () -> Void
    ) -> (item: UIBarButtonItem, label: StretchedBarLabel) {
        let label = StretchedBarLabel(
            title: title, image: image, ink: ink, textStyle: textStyle, weight: .regular, action: action
        )
        // As wide as its content and margins (`intrinsicContentSize`): a
        // view with no width of its own is stretched by the bar. Its glyph
        // alone (an empty word) stands in an icon's round bubble, the bar's
        // glass running past the view on each side.
        label.minimumWidth = bubbleHeight - 2 * SelectorCapsuleMetrics.platterOverhang
        label.setContentHuggingPriority(.required, for: .horizontal)
        let tall = label.heightAnchor.constraint(equalToConstant: height)
        tall.priority = .init(999)
        tall.isActive = true
        let item = UIBarButtonItem(customView: label)
        item.identifier = id
        label.item = item
        return (item, label)
    }

    /// A word at a bar's corner that must never push its neighbours out
    /// (#2475, the owner 2026-11-28): as wide as its word, up to
    /// `maximumWidth`, the word truncated past it — a translation longer
    /// than the English never sweeps the bar into a `•••`. The plain view
    /// `labeled` uses, in an item whose bubble the BAR draws (R5), so the
    /// width a bar budget reads (`BarSelectorBudget.width(of:)`) is the one
    /// drawn, not a stock title item's estimate. `prominent`: the bar's
    /// `.prominent` bubble, the word white; the caller tints the item.
    ///
    /// The item's `title` is the word too: what UIKit's overflow menu and
    /// VoiceOver's item list read.
    public static func word(
        id: String, title: String, prominent: Bool = false, maximumWidth: CGFloat,
        height: CGFloat = bubbleHeight, action: @escaping () -> Void
    ) -> (item: UIBarButtonItem, label: StretchedBarLabel) {
        let label = StretchedBarLabel(title: title, ink: prominent ? .white : .label, action: action)
        label.maximumWidth = maximumWidth
        label.setContentHuggingPriority(.required, for: .horizontal)
        let tall = label.heightAnchor.constraint(equalToConstant: height)
        tall.priority = .init(999)
        tall.isActive = true
        let item = UIBarButtonItem(customView: label)
        item.identifier = id
        item.title = title
        if prominent { item.style = .prominent }
        return (item, label)
    }

    /// A complex container (R6): a view a stock item cannot draw, under its
    /// identifier. Not for an icon (`icon`) nor a wide word (`stretched`).
    ///
    /// `ownBackground`: the view is a control that draws its own capsule (a
    /// `UISegmentedControl`), so the bar draws none around it — no bubble in
    /// a bubble. Only for such a control: a word or a glyph takes the bar's
    /// bubble (`stretched`, `labeled`, `icon`).
    public static func container(id: String, view: UIView, ownBackground: Bool = false) -> UIBarButtonItem {
        let item = UIBarButtonItem(customView: view)
        item.identifier = id
        if ownBackground { item.hidesSharedBackground = true }
        return item
    }

    /// A container whose every new instance is a NEW VALUE the bar morphs
    /// into (#2878): the one item made without an identifier (R2's measured
    /// exception), so the bar matches the old and the new by their position.
    ///
    /// Measured on the iOS 27 simulator (2026-12-13), the top bar's "1/12"
    /// replaced by "1/4" through `setRightBarButtonItems(_:animated: true)`:
    /// - no identifier on either: the old value blurs out, the bubble's width
    ///   morphs, the new value blurs in (~0.3 s), the bar's own transition;
    /// - the SAME identifier, a new instance: one frame, width and value;
    /// - two identifiers: the old item gone in one frame, the new one blurs
    ///   in, its bubble's width jumps.
    ///
    /// For a value the bar shows alone at its place, made again only when it
    /// changes in kind (another post's count); a change of the same thing (a
    /// page turned) is made in place on the kept instance (R3).
    public static func morphingContainer(view: UIView) -> UIBarButtonItem {
        UIBarButtonItem(customView: view)
    }

    /// Puts the kit's loader in an icon item's place and takes it out again,
    /// on the item itself (R3): the same instance, bubble and width (#3162).
    /// The item keeps its image; VoiceOver reads `label` meanwhile, then the
    /// item's own words again.
    public static func setBusy(_ busy: Bool, on item: UIBarButtonItem, label: String) {
        let loader = item.customView as? BarBusyView
        guard busy != (loader != nil) else { return }
        guard let loader else {
            let loader = BarBusyView(label: label, width: iconWidth)
            loader.replacedWords = (item.accessibilityLabel, item.accessibilityHint)
            item.customView = loader
            // The item's words go over its view's.
            item.accessibilityLabel = label
            item.accessibilityHint = nil
            return
        }
        item.customView = nil
        item.accessibilityLabel = loader.replacedWords.label
        item.accessibilityHint = loader.replacedWords.hint
    }

    /// A control at work (#1775, the owner 2026-10-28): the word of a Save,
    /// a Confirm or a Link becomes the kit's loader under the SAME
    /// identifier, so the bar morphs one into the other (R3) — and back to
    /// the word, a new item again, when the work fails. Not tappable.
    /// `label` is what VoiceOver says ("Saving").
    ///
    /// The loader turns at once, without the loader's grace: the word giving
    /// way is the tap's answer, and an empty bubble for the grace would read
    /// as a glitch.
    public static func busy(id: String, label: String) -> UIBarButtonItem {
        let item = UIBarButtonItem(customView: BarBusyView(label: label))
        item.identifier = id
        return item
    }

    /// Two items' own bubbles: a zero-width space keeps UIKit from joining
    /// adjacent items in one shared platter.
    public static func separator() -> UIBarButtonItem {
        .fixedSpace()
    }

    /// The bar's glass bubbles' height on iOS 27 (iPhone 18 Pro), which a
    /// stretched item matches.
    public static let bubbleHeight: CGFloat = 48
    /// The width the bar gives an icon item inside its round bubble, measured
    /// on iOS 27.0: what a view in its place takes to keep that bubble.
    static let iconWidth: CGFloat = 36
}

/// THE BAR KEEPS WHAT STAYS (#2331, the owner 2026-11-11) — one group's
/// items (a toolbar, a leading or a trailing run), kept by identifier.
///
/// Filmed on a profile's toolbar: Requested turning back into Follow made
/// Message and the QR blur out and back for three frames. Every item was a
/// new instance under its old identifier, and UIKit runs its content
/// transition on a matched NEW item even when its word and glyph are the
/// same. So:
///
/// - **an item that stays keeps its instance**: `item(_:make:update:)` makes
///   it once, then hands back the same one;
/// - **a state change is made in place** by `update`, which runs on every
///   pass (on a new item too, so `make` builds and `update` dresses);
/// - **the group is set only when its list changes** (`apply(…)`): an item
///   comes or goes, or the order changes — and the staying items are still
///   the same instances. A list unchanged is not handed to the bar again,
///   which would restart a transition already running (#756).
///
/// An item that leaves the list is dropped, and comes back new. `variant`
/// re-mints an item that cannot change in place — a title item whose word
/// changes its width, which a bar measures on a NEW item only — under the
/// same identifier, so the bar morphs it (R3).
@MainActor
public final class BarItemStore {
    private struct Kept {
        let item: UIBarButtonItem
        let variant: AnyHashable?
    }

    private var kept: [String: Kept] = [:]
    private var separators: [String: UIBarButtonItem] = [:]

    public init() {}

    /// The item for `id`: `make`'s, made once and identified as `id`, then
    /// the same instance on every pass while it stays in the group (and its
    /// `variant` with it); `update` dresses it for the state on every pass.
    public func item(
        _ id: String, variant: AnyHashable? = nil, make: () -> UIBarButtonItem,
        update: (UIBarButtonItem) -> Void = { _ in }
    ) -> UIBarButtonItem {
        if let entry = kept[id], entry.variant == variant {
            update(entry.item)
            return entry.item
        }
        let item = make()
        item.identifier = id
        kept[id] = Kept(item: item, variant: variant)
        update(item)
        return item
    }

    /// The zero-width space before the item `id` (`BarItems.separator`),
    /// kept as the item is: a fresh one would make an unchanged list look
    /// changed.
    public func separator(before id: String) -> UIBarButtonItem {
        if let kept = separators[id] { return kept }
        let made = BarItems.separator()
        separators[id] = made
        return made
    }

    /// The toolbar's items, set only when they changed.
    /// Returns whether the bar was told.
    @discardableResult
    public func apply(toolbar items: [UIBarButtonItem], to controller: UIViewController, animated: Bool) -> Bool {
        commit(items, over: controller.toolbarItems) { controller.setToolbarItems(items, animated: animated) }
    }

    /// The leading run, set only when it changed.
    @discardableResult
    public func apply(leading items: [UIBarButtonItem], to navigationItem: UINavigationItem, animated: Bool) -> Bool {
        commit(items, over: navigationItem.leftBarButtonItems) {
            navigationItem.setLeftBarButtonItems(items, animated: animated)
        }
    }

    /// The trailing run (`setOwnTrailingBarItems`), set only when it changed.
    @discardableResult
    public func apply(trailing items: [UIBarButtonItem], to controller: UIViewController, animated: Bool) -> Bool {
        commit(items, over: controller.ownTrailingBarItems) {
            controller.setOwnTrailingBarItems(items.isEmpty ? nil : items, animated: animated)
        }
    }

    /// Drops what left `items`, then writes them if the bar holds others.
    private func commit(_ items: [UIBarButtonItem], over shown: [UIBarButtonItem]?, write: () -> Void) -> Bool {
        let present = Set(items.map(ObjectIdentifier.init))
        kept = kept.filter { present.contains(ObjectIdentifier($0.value.item)) }
        separators = separators.filter { present.contains(ObjectIdentifier($0.value)) }
        guard !(shown ?? []).elementsEqual(items, by: ===) else { return false }
        #if DEBUG
        debugWrites += 1
        #endif
        write()
        return true
    }

    #if DEBUG
    /// How many times the bar was handed the group. Tests.
    public private(set) var debugWrites = 0
    /// The identifiers kept now. Tests.
    public var debugKeptIdentifiers: Set<String> { Set(kept.keys) }
    #endif
}

/// `BarItems.busy`'s content: the kit's loader, centred in the bubble the
/// bar draws, turning while on screen.
final class BarBusyView: UIView {
    private let loader = AppLoaderView(size: .medium)
    private let width: CGFloat
    /// The words of the item it stands in for (`BarItems.setBusy`).
    var replacedWords: (label: String?, hint: String?) = (nil, nil)

    init(label: String, width: CGFloat = BarItems.bubbleHeight) {
        self.width = width
        super.init(frame: .zero)
        loader.hidesWhenStopped = false
        loader.isAccessibilityElement = false
        loader.constrain(in: self) { parent in
            loader.centerXAnchor.constraint(equalTo: parent.centerXAnchor)
            loader.centerYAnchor.constraint(equalTo: parent.centerYAnchor)
        }
        let tall = heightAnchor.constraint(equalToConstant: BarItems.bubbleHeight)
        tall.priority = .init(999)
        tall.isActive = true
        isAccessibilityElement = true
        accessibilityLabel = label
        accessibilityTraits = [.updatesFrequently, .notEnabled]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Square, as an icon item's bubble.
    override var intrinsicContentSize: CGSize {
        CGSize(width: width, height: UIView.noIntrinsicMetric)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        window != nil ? loader.startAnimating() : loader.stopAnimating()
    }

    /// Takes no taps — `UIBarButtonItem(customView:)` turns interaction back
    /// on, so the view says so itself.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }

    #if DEBUG
    /// Internal for tests: whether the loader turns.
    var debugIsLoading: Bool { loader.isAnimating }
    #endif
}

/// The stretched toolbar item's content (#1678, `BarItems.stretched`): its
/// word, centred — after its glyph, when it has one — and a tap; nothing
/// drawn behind it, the bar's bubble is its background. Read by VoiceOver as
/// the button it stands for.
///
/// ⚠️ ITS STATE CHANGES IN PLACE (#2331, the owner 2026-11-11): a kept item
/// (`BarItemStore`) takes a new word, glyph, ink, loader or stretch here
/// (`BarItems.update(stretched:…)`), and the bar redraws that item alone. A
/// new item under the same identifier — what #1679 did — made every other
/// item of the bar blur out and back with it.
public final class StretchedBarLabel: UIView {
    private let label = UILabel()
    private let glyph = UIImageView()
    private let content = UIStackView()
    private let action: () -> Void
    /// Its glyph's animation on a tap (`animate(_:)`, #3179).
    private var animatedGlyph: AnimatedGlyphIcon?
    private var loader: AppLoaderView?

    /// At work (`BarItems.stretched(busy:)`): the loader in the glyph's
    /// place; a tap does nothing.
    public var isBusy: Bool {
        didSet {
            guard isBusy != oldValue else { return }
            applyBusy()
        }
    }

    /// Its word, which VoiceOver reads too (a host saying more sets
    /// `accessibilityLabel` after it).
    public var title: String {
        get { label.text ?? "" }
        set {
            guard newValue != label.text else { return }
            label.text = newValue
            label.isHidden = newValue.isEmpty
            applyMargins()
            accessibilityLabel = newValue
            invalidateIntrinsicContentSize()
        }
    }

    /// The leading glyph, nil without one.
    public var image: UIImage? {
        get { still }
        set {
            guard newValue !== still else { return }
            still = newValue
            animatedGlyph?.stop()
            glyph.image = newValue
            glyph.isHidden = newValue == nil || isBusy
            invalidateIntrinsicContentSize()
        }
    }

    /// The glyph at rest: what `glyph` shows unless it is moving.
    private var still: UIImage?

    /// The glyph plays `symbol`'s animation when it is tapped (#3179). Its
    /// loader wins: it stops where the glyph would be, at once.
    public func animate(_ symbol: AnimatedIcon.Symbol) {
        let configuration = glyph.preferredSymbolConfiguration ?? .unspecified
        animatedGlyph = AnimatedGlyphIcon(symbol, on: glyph, configuration: { configuration }, rest: { [weak self] in
            guard let self else { return }
            glyph.image = still
        })
    }

    /// An on/off glyph whose other state is a NEW item under the same
    /// identifier, which the bar blurs in over the old one (`BarItemStore`,
    /// #3179). When the viewer tapped `previous`, the new glyph plays the
    /// passage from the state it leaves, once the bar has it.
    public func animate(_ symbol: AnimatedIcon.Symbol, isOn: Bool, onInk: UIColor, inPlaceOf previous: StretchedBarLabel?) {
        let configuration = glyph.preferredSymbolConfiguration ?? .unspecified
        animatedGlyph = AnimatedGlyphIcon(symbol, on: glyph, onInk: onInk, configuration: { configuration }, rest: { [weak self] in
            guard let self else { return }
            glyph.image = still
        })
        let answersTap = previous?.animatedGlyph?.answersTap == true
        animatedGlyph?.show(isOn: answersTap ? !isOn : isOn)
        guard answersTap else { return }
        onHosted = { [weak self] in
            self?.animatedGlyph?.tapped()
            self?.animatedGlyph?.show(isOn: isOn)
        }
    }

    /// Once, when the bar puts it in a window.
    private var onHosted: (() -> Void)?

    /// The word's and the glyph's colour: white on a `.prominent` bubble.
    public var ink: UIColor {
        get { label.textColor }
        set {
            guard newValue != label.textColor else { return }
            label.textColor = newValue
            glyph.tintColor = newValue
        }
    }

    /// Whether it takes the bar's free width (`BarItems.stretched`) or is as
    /// wide as its content (`BarItems.labeled`): it hugs nothing and asks, at
    /// the lowest priority, for more room than any bar has — or hugs its
    /// content. Turned in place when the slot that stretches moves (the
    /// relationship toolbar's Message, #2331).
    public var stretches = false {
        didSet {
            guard stretches != oldValue else { return }
            setContentHuggingPriority(stretches ? .init(1) : .required, for: .horizontal)
            fill.isActive = stretches
            invalidateIntrinsicContentSize()
            superview?.setNeedsLayout()
        }
    }

    private lazy var fill: NSLayoutConstraint = {
        let fill = widthAnchor.constraint(equalToConstant: 10_000)
        fill.priority = .init(2)
        return fill
    }()

    /// One width for this stretched item and `trailing`, which stands right
    /// after it (#3164): half of the room each, whatever their words.
    ///
    /// ⚠️ THE BAR SHARES NOTHING ITSELF (measured on iOS 27, 2026-12-25): of two
    /// stretched items the first gets all the room the second's own width
    /// leaves, and a constraint from one to the other is ignored, the bar
    /// setting each one's frame. So the first is given half of what the two
    /// have, and the second fills the rest, which follows the bar's width.
    public func sharesWidth(with trailing: StretchedBarLabel) {
        // In the place of another (the bar morphs a new item from the old one):
        // its half from the first frame.
        if let before = trailing.sharedBy, before !== self, before.half.isActive {
            half.constant = before.half.constant
            half.isActive = true
        }
        trailing.sharedBy?.sharesWith = nil
        sharesWith = trailing
        trailing.sharedBy = self
    }

    /// The scale its bar is drawn at (#3160): its words, its glyph and its margins
    /// are laid out larger by as much, so they are drawn at their own size.
    public var drawnScale: CGFloat = 1 {
        didSet {
            guard drawnScale != oldValue else { return }
            applyDrawnScale()
            registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (label: StretchedBarLabel, _: UITraitCollection) in
                label.applyDrawnScale()
            }
        }
    }

    private var textStyle: UIFont.TextStyle = .body
    private var textWeight: UIFont.Weight = .semibold

    /// The glyph's size at the viewer's text size, up to its own ceiling.
    private var glyphSize: CGFloat { UIFont.preferredFont(forTextStyle: textStyle, compatibleWith: traitCollection).pointSize }

    private func applyDrawnScale() {
        label.font = UIFont.scaledSystemFont(
            ofSize: UIFont.defaultPointSize(for: textStyle) / drawnScale, weight: textWeight, relativeTo: textStyle
        )
        glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
            pointSize: glyphSize / drawnScale, weight: .regular, scale: .medium
        )
        content.spacing = Spacing.sm / drawnScale
        leading.constant = Spacing.md / drawnScale
        margins[0].constant = Spacing.md / drawnScale
        margins[1].constant = -Spacing.md / drawnScale
        invalidateIntrinsicContentSize()
    }

    private weak var sharesWith: StretchedBarLabel?
    private weak var sharedBy: StretchedBarLabel?
    private var isSharing = false

    private lazy var half: NSLayoutConstraint = {
        let half = widthAnchor.constraint(equalToConstant: 0)
        half.priority = .init(999)
        return half
    }()

    override public func layoutSubviews() {
        super.layoutSubviews()
        (sharedBy ?? self).shareWidth(from: self)
    }

    /// `laidOut`, one of the two, has its width of this pass: the other takes
    /// its own before the two are added up.
    private func shareWidth(from laidOut: StretchedBarLabel) {
        guard let sharesWith, !isSharing, let window, sharesWith.window === window else { return }
        isSharing = true
        defer { isSharing = false }
        (laidOut === self ? sharesWith : self).layOutBranch(apartFrom: laidOut)
        guard bounds.width > 0, sharesWith.bounds.width > 0 else { return }
        let share = (bounds.width + sharesWith.bounds.width) / 2
        guard !half.isActive || abs(half.constant - share) > 0.5 else { return }
        half.constant = share
        half.isActive = true
        // The bar measures an item again only when it says so.
        invalidateIntrinsicContentSize()
    }

    /// Lays out what holds this view, up to where it meets `other`.
    private func layOutBranch(apartFrom other: UIView) {
        var branch: UIView = self
        while let parent = branch.superview, !other.isDescendant(of: parent) { branch = parent }
        branch.layoutIfNeeded()
    }

    /// The most it is ever wide, margins included; nil for no cap. Past it
    /// the word is truncated at its tail (`BarItems.word`).
    public var maximumWidth: CGFloat? {
        didSet {
            guard maximumWidth != oldValue else { return }
            invalidateIntrinsicContentSize()
        }
    }

    /// The least it is ever wide, margins included (`BarItems.labeled`: a
    /// glyph whose word is gone, #3090).
    var minimumWidth: CGFloat = 0 {
        didSet {
            guard minimumWidth != oldValue else { return }
            applyMargins()
            invalidateIntrinsicContentSize()
        }
    }

    /// The word's margins on each side. ⚠️ A GLYPH ALONE HAS NONE (#3156): in
    /// its round bubble they left it 16 pt of the 19 it needs, and it was
    /// drawn squeezed.
    private lazy var margins: [NSLayoutConstraint] = {
        let margins = [
            content.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: Spacing.md),
            content.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Spacing.md),
        ]
        margins.forEach { $0.priority = .init(999) }
        return margins
    }()

    /// Its glyph (or its loader) alone, in a round bubble (`minimumWidth`).
    private var isGlyphAlone: Bool { label.isHidden && minimumWidth > 0 }

    private func applyMargins() {
        margins.forEach { $0.isActive = !isGlyphAlone }
    }

    /// Its words lead, as a field's (`BarItems.field`), instead of standing
    /// centred.
    public var leadsItsWords = false {
        didSet {
            guard leadsItsWords != oldValue else { return }
            centred.isActive = !leadsItsWords
            leading.isActive = leadsItsWords
        }
    }

    private lazy var centred = content.centerXAnchor.constraint(equalTo: centerXAnchor)
    private lazy var leading = content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Spacing.md)

    /// Touches that start on the screen's leading edge are the back swipe's,
    /// never this item's.
    public var leavesBackSwipeEdge = false
    /// How far in from the screen's leading edge a back swipe may start.
    static let backSwipeEdge: CGFloat = 24

    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard super.point(inside: point, with: event) else { return false }
        guard leavesBackSwipeEdge, let window else { return true }
        let x = convert(point, to: nil).x
        let fromLeading = effectiveUserInterfaceLayoutDirection == .rightToLeft ? window.bounds.width - x : x
        return fromLeading >= Self.backSwipeEdge
    }

    /// Off: dimmed, and a tap does nothing — as a disabled control.
    public var isEnabled = true {
        didSet {
            content.alpha = isEnabled ? 1 : Self.disabledAlpha
            applyTraits()
        }
    }

    static let disabledAlpha: CGFloat = 0.4

    /// The bar item it is in, for one whose place may be lent (`isLent`).
    fileprivate(set) weak var item: UIBarButtonItem?

    /// What the bar's glass reached past it as it was lent: hidden since.
    fileprivate var lentReach: CGSize?
    fileprivate var glassReach: CGSize { SelectorHosting.measuredPlatterOverhang(around: self) ?? .zero }

    /// A composer stands in its place (`LentField`, #3170): the bar's glass
    /// under it and its words go, and come back, in one frame.
    public var isLent = false {
        didSet {
            guard isLent != oldValue else { return }
            lentReach = isLent ? glassReach : nil
            UIView.performWithoutAnimation {
                content.isHidden = isLent
                item?.hidesSharedBackground = isLent
                // VoiceOver finds the one that stands in for it.
                isAccessibilityElement = !isLent
            }
        }
    }

    /// The item after it, lent with it to a voice take (`LentField`).
    public weak var neighbour: (any LentField)?

    public init(
        title: String, image: UIImage? = nil, ink: UIColor,
        textStyle: UIFont.TextStyle = .body, weight: UIFont.Weight = .semibold, busy: Bool = false,
        maximumTextSize: UIContentSizeCategory? = nil, action: @escaping () -> Void
    ) {
        self.action = action
        self.isBusy = busy
        super.init(frame: .zero)
        self.textStyle = textStyle
        textWeight = weight
        // The word's and the glyph's alike, both sized from their traits.
        maximumContentSizeCategory = maximumTextSize
        label.text = title
        label.isHidden = title.isEmpty
        label.textColor = ink
        label.font = UIFont.scaledFont(forTextStyle: textStyle, weight: weight)
        label.adjustsFontForContentSizeCategory = true
        // Under a `maximumWidth`, the word gives way, not the margins.
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        still = image
        glyph.image = image
        glyph.isHidden = image == nil
        glyph.tintColor = ink
        glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: textStyle, scale: .medium)
        glyph.setContentHuggingPriority(.required, for: .horizontal)
        // Never distorted, whatever room it is given (#3156): it keeps its
        // width before the margins do, and its picture is not stretched.
        glyph.setContentCompressionResistancePriority(.required, for: .horizontal)
        glyph.contentMode = .center
        content.axis = .horizontal
        content.alignment = .center
        content.spacing = Spacing.sm
        content.isUserInteractionEnabled = false
        content.addArrangedSubview(glyph)
        content.addArrangedSubview(label)
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([centred, content.centerYAnchor.constraint(equalTo: centerYAnchor)])
        applyMargins()
        isAccessibilityElement = true
        accessibilityLabel = title
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        applyBusy()
    }

    /// The loader in the glyph's place while busy, the glyph back after.
    private func applyBusy() {
        if isBusy { animatedGlyph?.stop() }
        if isBusy, loader == nil {
            let loader = AppLoaderView(size: .medium)
            loader.hidesWhenStopped = false
            loader.isAccessibilityElement = false
            loader.setContentHuggingPriority(.required, for: .horizontal)
            content.insertArrangedSubview(loader, at: 1)
            self.loader = loader
            if window != nil { loader.startAnimating() }
        } else if !isBusy, let loader {
            loader.stopAnimating()
            loader.removeFromSuperview()
            self.loader = nil
        }
        glyph.isHidden = glyph.image == nil || isBusy
        applyTraits()
        invalidateIntrinsicContentSize()
    }

    private func applyTraits() {
        var traits: UIAccessibilityTraits = .button
        if !isEnabled || isBusy { traits.insert(.notEnabled) }
        if isBusy { traits.insert(.updatesFrequently) }
        accessibilityTraits = traits
    }

    /// The bar has just hosted this item in a window, so its glass exists: a
    /// screen that lends the bars a look extends it there (#3129).
    public var onJoinedWindow: (() -> Void)?

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            onJoinedWindow?()
            onHosted?()
            onHosted = nil
        }
        guard let loader else { return }
        window != nil ? loader.startAnimating() : loader.stopAnimating()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Its content and the margins either side: what a `labeled` item is
    /// (a `stretched` one asks, at a higher priority than it hugs, for more).
    override public var intrinsicContentSize: CGSize {
        let fitted = content.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        // A glyph alone takes its round bubble (`minimumWidth`), no margins.
        let margins = isGlyphAlone ? 0 : 2 * Spacing.md / drawnScale
        let width = max(ceil(fitted.width) + margins, minimumWidth)
        return CGSize(width: min(width, maximumWidth ?? width), height: UIView.noIntrinsicMetric)
    }

    override public func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            invalidateIntrinsicContentSize()
        }
    }

    @objc private func tapped() {
        guard isEnabled, !isBusy else { return }
        act()
    }

    private func act() {
        animatedGlyph?.tapped()
        action()
    }

    override public func accessibilityActivate() -> Bool {
        guard isEnabled, !isBusy else { return false }
        act()
        return true
    }

    #if DEBUG
    /// The tap's own path, for tests.
    public func debugTap() { tapped() }
    /// Whether the glyph is moving, for tests.
    public var debugGlyphMoves: Bool { animatedGlyph?.isMoving == true }
    /// Whether the loader turns, for tests.
    public var debugIsLoading: Bool { loader?.isAnimating ?? false }
    /// Where the word stands in it, for tests.
    var debugWordFrame: CGRect { label.convert(label.bounds, to: self) }
    /// Whether the word is cut, for tests.
    public var debugWordIsCut: Bool { label.bounds.width + 0.5 < label.intrinsicContentSize.width }
    var debugWordPointSize: CGFloat { label.font.pointSize }
    /// Where the glyph is drawn in it, and the size it has on its own, for
    /// tests.
    var debugGlyphFrame: CGRect { glyph.convert(glyph.bounds, to: self) }
    var debugGlyphNaturalSize: CGSize {
        glyph.frame(forAlignmentRect: CGRect(origin: .zero, size: glyph.intrinsicContentSize)).size
    }
    var debugLoaderSize: CGSize? { loader?.bounds.size }
    #endif
}

/// The bar's field, for the composer that rises from it (#3170).
extension StretchedBarLabel: LentField {
    /// The bar's glass round it, which reaches past the view on each side.
    private var capsule: CGRect {
        let reach = lentReach ?? glassReach
        return bounds.insetBy(dx: -reach.width, dy: -reach.height)
    }

    public var capsuleInWindow: CGRect? { window.map { convert(capsule, to: $0) } }

    /// ⚠️ A FINGER ON A BAR'S ITEM SWELLS IT ABOUT ITS CENTRE (#3170, read in the
    /// view tree on iOS 27.2, 2026-12-25): UIKit scales the glass's view by 4 % or
    /// so and moves its origin with it. Its own size, about the centre it is
    /// drawn at, is where it stands once let go: at the scale its bar is always
    /// drawn at (`drawnScale`), which is no finger's.
    public var capsuleAtRest: CGRect? {
        guard let drawn = capsuleInWindow else { return nil }
        let size = capsule.size.applying(CGAffineTransform(scaleX: drawnScale, y: drawnScale))
        return CGRect(
            x: drawn.midX - size.width / 2, y: drawn.midY - size.height / 2, width: size.width, height: size.height
        )
    }

    public var restingWords: LentFieldWords? {
        guard !title.isEmpty, window != nil else { return nil }
        // Read in this view's own space: in the window's, they are as swollen as
        // the capsule under a finger, 1 pt further in than at rest.
        let words = label.convert(label.bounds, to: self)
        let rightToLeft = effectiveUserInterfaceLayoutDirection == .rightToLeft
        return LentFieldWords(
            text: title, font: label.font, ink: ink,
            leading: (rightToLeft ? capsule.maxX - words.maxX : words.minX - capsule.minX) * drawnScale,
            scale: drawnScale
        )
    }
}
