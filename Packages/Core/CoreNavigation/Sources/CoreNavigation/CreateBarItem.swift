import DesignSystem
import UIKit

/// The "+" in the map's top bar (the Home tab's), at the screen's edge, in
/// the primary: `[bell] … (search) (+)` (#3139, the owner 2026-12-23; it stood
/// just inboard of search from #2489 on). A guest's is "Sign in" in its place.
///
/// It was the tab bar's detached trailing item until then, a `UISearchTab`
/// re-dressed as a "+" whose tap was refused and answered by a menu opened
/// from an invisible anchor laid over its bubble. A bar item needs none of
/// that: it is a stock icon item (`BarItems.icon`, the bar contract #1679)
/// whose own `UIMenu` UIKit opens and anchors on a tap. It stands beside
/// search in a bubble of its own (`trailingGroup`, #3093).
///
/// **No hold.** The tab's hold armed the camera; a bar item whose tap opens a
/// menu has no native second gesture, so the camera stays the menu's first
/// entry instead.
///
/// **The screen's one primary action**, so prominent in the primary, as the
/// inbox's ✎ is at the same corner: from Home to Messages, the pink button at
/// the top right writes something new. The bar draws its glass and its white
/// glyph (R1).
///
/// **One item for both viewers, changed in place (R3, #2331):** the "+" with
/// its menu for a member, the owner's login door (#2434) for a guest, on the
/// same colour: in outline (the owner's choice, 2026-12-18, #3013;
/// it was filled, role 4, #2894). A sign-in or a sign-out re-dresses the
/// SAME instance, so the bar redraws this item alone.
@MainActor
public final class CreateBarItem {
    /// By function (R2): the map's create item, a member's or a guest's. The
    /// string kept the tab's old name (Explore, Home since #2617).
    public static let identifier = "explore.create"

    /// The item. The map's trailing group places it (`trailingGroup`).
    public let item: UIBarButtonItem
    /// What the menu offers, in order.
    public let destinations: [CreateDestination]
    /// Whether it is a guest's "Sign in" rather than the "+".
    public private(set) var isSignIn = false

    private let rows: [UIAction]
    private let openDestination: @MainActor (CreateDestination) -> Void
    private var unfinished: UnfinishedOffer?
    private let unfinishedObservers = NSHashTable<UnfinishedObserver>.weakObjects()
    private let signInAction: UIAction

    /// - Parameters:
    ///   - open: a member's pick in the menu.
    ///   - signIn: a guest's tap: the sign-up / sign-in sheet.
    public init(
        destinations: [CreateDestination],
        open: @escaping @MainActor (CreateDestination) -> Void,
        signIn: @escaping @MainActor () -> Void
    ) {
        self.destinations = destinations
        rows = Self.actions(destinations, open: open)
        openDestination = open
        let menu = UIMenu(children: rows)
        // No image on the action: a `UIAction`'s image is re-applied to its
        // item when it fires (R7).
        signInAction = UIAction { _ in signIn() }
        item = BarItems.icon(id: Self.identifier, image: Self.plusImage, label: Self.createLabel, menu: menu)
        item.style = .prominent
        item.tintColor = Palette.prominentGlassTint
    }

    /// The map's trailing group: this item at the screen edge (`[0]`), search
    /// just inboard of it (#3139).
    ///
    /// `sharesBackground = false` on both (#3093, the owner 2026-12-22): iOS 26
    /// draws ONE glass platter behind adjacent items, and a shared pill would
    /// read create and search as one segmented control. Two circles, UIKit's
    /// own gap between them. Set on the items, which stay the same instances:
    /// a sign-in or a sign-out keeps the two bubbles.
    public func trailingGroup(search: UIBarButtonItem) -> [UIBarButtonItem] {
        let items = [item, search]
        for item in items { item.sharesBackground = false }
        return items
    }

    /// Dresses the item as a guest's "Sign in" or a member's "+", in place.
    public func showSignIn(_ signIn: Bool) {
        guard signIn != isSignIn else { return }
        isSignIn = signIn
        // The tap's answer first, its face after: setting an action may
        // carry the action's own (empty) face onto the item.
        if signIn {
            item.menu = nil
            item.primaryAction = signInAction
        } else {
            item.primaryAction = nil
            item.menu = makeMenu()
        }
        item.title = nil
        // ⚠️ Through `AppSymbol`: `UIImage(systemName:)` never finds the
        // app's own symbol, and the item would go blank.
        item.image = BarItems.glyph(signIn ? Self.signInSymbol.image() : Self.plusImage)
        // Said outright: a bar item does not refresh everything one change
        // touches (the #547 family), and VoiceOver read a stale name.
        item.accessibilityLabel = signIn ? Self.signInLabel : Self.createLabel
    }

    // MARK: - "Continue your post?" (#3106)

    /// A post left unfinished, offered back at the top of the menu: a section
    /// of its own, whose title asks, and whose rows are the three answers.
    ///
    /// In the menu rather than in an alert over it: the author who opened "+"
    /// for something else reads past it, and nothing is lost by that: the post
    /// then joins their drafts.
    public struct UnfinishedOffer {
        /// What it is: "3 items · Sunday at the market".
        let detail: String
        let resume: @MainActor () -> Void
        let keep: @MainActor () -> Void
        let discard: @MainActor () -> Void

        public init(
            detail: String, resume: @escaping @MainActor () -> Void,
            keep: @escaping @MainActor () -> Void, discard: @escaping @MainActor () -> Void
        ) {
            self.detail = detail
            self.resume = resume
            self.keep = keep
            self.discard = discard
        }
    }

    /// Offers `post` back, or stops offering one. A guest's Sign in is left
    /// as it is.
    public func offer(_ post: UnfinishedOffer?) {
        unfinished = post
        if !isSignIn { item.menu = makeMenu() }
        unfinishedObservers.allObjects.forEach { $0.onChange() }
    }

    static let unfinishedTitle = "Continue your post?"

    private func makeMenu() -> UIMenu {
        guard let unfinished else { return UIMenu(children: rows) }
        let section = UIMenu(title: Self.unfinishedTitle, options: .displayInline, children: [
            UIAction(
                title: "Continue", subtitle: unfinished.detail,
                image: AppSymbol.continueArrow.image(role: .control)
            ) { _ in unfinished.resume() },
            UIAction(title: "Save to Drafts", image: AppSymbol.draftScheduled.image(role: .control)) { _ in
                unfinished.keep()
            },
            UIAction(
                title: "Discard", image: AppSymbol.trash.image(role: .control), attributes: .destructive
            ) { _ in unfinished.discard() },
        ])
        return UIMenu(children: [section, UIMenu(options: .displayInline, children: rows)])
    }

    /// One action per destination, each opening its own.
    ///
    /// Icon AND label on every row: `preferredElementSize = .small` drops the
    /// labels but keeps the menu's standard width (~247pt of a 402pt
    /// screen), the three glyphs spread across it — measured on the tab's
    /// menu, and nothing public sets a menu's width.
    static func actions(
        _ destinations: [CreateDestination], open: @escaping @MainActor (CreateDestination) -> Void
    ) -> [UIAction] {
        destinations.map { destination in
            UIAction(title: destination.title, image: UIImage.symbol(named: destination.symbolName)) { _ in
                open(destination)
            }
        }
    }

    fileprivate final class UnfinishedObserver {
        let onChange: @MainActor () -> Void
        init(onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    }

    static let createLabel = "Create"
    static let signInLabel = "Sign in"
    /// The plus alone: the bar draws its bubble. No pink of ours behind it
    /// (#3243): the glass darkens with its ground, and a disc shows over space.
    static var plusImage: UIImage? { UIImage.symbol(named: "core.plus") }

    /// A guest's Sign in: the owner's door IN OUTLINE, the arrow coming in
    /// (`core.login`) — the owner's choice of 2026-12-18 (#3013), which
    /// reverses #2894's fill for THIS button only: it is a primary button,
    /// whose role fills, so it asks for the control's shape at rest. Every
    /// other primary keeps its fill, and the role table (#2777) stands;
    /// listed with the inbox's ✎ in `dev/symbols/family/ROLES.md`. The next
    /// role pass leaves it so.
    static let signInSymbol = AppSymbol.login.shape(role: .control)
}

// MARK: - The same way in, from another screen (#3115)

/// The "+" of the map's top bar, for a screen that offers it too: the empty
/// profile's Create. One menu, whose rows open the same screens behind the
/// same gate; no second list of ways to post.
@MainActor
public protocol CreateEntry: AnyObject {
    /// The menu's rows as the "+" shows them now.
    var createRows: [UIMenuElement] { get }
    /// Opens one destination, as its row does.
    func open(_ destination: CreateDestination)
    /// Takes up the post left unfinished (#3106); nil with none.
    var continueUnfinished: (@MainActor () -> Void)? { get }
    /// Calls back when `continueUnfinished` comes or goes, for as long as
    /// what is returned is kept.
    func observeUnfinished(_ onChange: @escaping @MainActor () -> Void) -> AnyObject
}

extension CreateBarItem: CreateEntry {
    public var createRows: [UIMenuElement] { makeMenu().children }

    public func open(_ destination: CreateDestination) { openDestination(destination) }

    public var continueUnfinished: (@MainActor () -> Void)? { unfinished?.resume }

    public func observeUnfinished(_ onChange: @escaping @MainActor () -> Void) -> AnyObject {
        let observer = UnfinishedObserver(onChange: onChange)
        unfinishedObservers.add(observer)
        return observer
    }
}
