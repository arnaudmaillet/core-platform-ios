import DesignSystem
import ProfileData
import UIKit

/// Someone's relationship actions as the BOTTOM TOOLBAR of someone else's
/// profile (#1542, #1562, #2475, the owner 2026-11-28):
///
/// | Relation                     | Toolbar                      |
/// |------------------------------|------------------------------|
/// | not followed (a guest too)   | `[══Follow══][💬][QR]`       |
/// | requested                    | `[——Requested——][💬][QR]`    |
/// | followed, a member           | `[🔔][══Message══][QR]`      |
/// | followed, no bell            | `[══Message══][QR]`          |
/// | not followable, not read yet | `[——Message——][QR]`          |
/// | the viewer's own             | nothing (its bar's, #2475)   |
///
/// `══` is the bar's `.prominent` style (the primary fill, a white word),
/// `——` the plain bubble.
///
/// - **Each action in its own bubble**: a zero-width space between two
///   items keeps UIKit from joining them in one shared platter.
/// - **The relationship's control** is one rule (`ProfileRelationControl`):
///   Follow, Requested — the same item in two
///   states (#1668) — or the mute bell once followed (#2302).
/// - **Message is our glyph beside Follow or Requested** (`core.message`, #2475
///   §5), Follow then the only word; the word again, across the free width,
///   once followed or when there is nothing to follow.
/// - **One prominent item at a time** (#2650, the owner 2026-12-01): Follow
///   before the follow, Message's word once followed. Where there is nothing
///   to follow, or nothing read yet, the word stays plain (the owner's
///   choice, 2026-12-02).
///
/// ⚠️ ONLY THE ITEM THAT CHANGED MOVES (#2331): every item is kept by
/// identifier (`BarItemStore`) and dressed in place — Follow ↔ Requested is
/// one item whose word and prominence change, the bell takes its new glyph,
/// Message stretches or not, its word turns prominent or plain — and the bar
/// is handed the items only when the list changes. Message's glyph and its word are two variants of ONE
/// identifier: a glyph item cannot become a word item in place, so the bar
/// morphs the one into the other (R3) when Follow becomes the bell. No
/// animation of ours (#1672): the bar draws every bubble.
@MainActor
final class ProfileRelationToolbar {
    /// One place of the toolbar. Pure, for tests.
    nonisolated enum Item: Equatable, Sendable {
        case follow, requested, message, bell, qr
    }

    /// What the items do, and the scopes the bell's menu reads as it opens.
    struct Actions {
        var follow: () -> Void
        var message: () -> Void
        var qrCode: () -> Void
        var muteScopes: () -> MuteScopes
        var toggleMute: (MuteScope) -> Void
    }

    private let actions: Actions
    /// The toolbar's items, kept by identifier (#2331).
    private let toolbarStore = BarItemStore()
    /// The glyph the bell wears now.
    private var shownBellSymbol: String?
    /// What the toolbar last showed: handed to the bar only when it changes.
    private(set) var shownItems: [Item]?

    init(actions: Actions) {
        self.actions = actions
    }

    // MARK: - The rules (pure)

    /// The toolbar's items for a relationship (the table above).
    /// `showsBell`: a member who can mute (`ProfileRelationControl.showsMuteBell`);
    /// `showsQR`: a share card to show (or the profile not loaded yet).
    nonisolated static func items(
        for followButton: ProfileViewModel.FollowButton, showsBell: Bool = true, showsQR: Bool = true
    ) -> [Item] {
        let qr: [Item] = showsQR ? [.qr] : []
        switch followButton {
        // A private profile asked: its request is withdrawn from its item.
        case .follow, .following, .requested:
            let control: [Item] = switch ProfileRelationControl.control(for: followButton, showsBell: showsBell) {
            case .follow?: [.follow]
            case .requested?: [.requested]
            case .bell?: [.bell]
            case nil: []
            }
            return control + [.message] + qr
        // Not followable (#726), or unknown yet: what does not depend on it.
        case .unavailable, .hidden: return [.message] + qr
        // The viewer's own profile: its actions are its bar's (#2475).
        case .edit: return []
        }
    }

    /// The item that takes the toolbar's free width (#1542): Follow while
    /// the viewer does not follow, Requested once asked in the same slot
    /// (#1668), Message once followed or not followable. Nil: nothing
    /// stretches (no items).
    nonisolated static func wideItem(in items: [Item]) -> Item? {
        if items.contains(.follow) { return .follow }
        if items.contains(.requested) { return .requested }
        if items.contains(.message) { return .message }
        return nil
    }

    /// Whether Message is the glyph (#2475 §5): beside Follow or Requested,
    /// which is then the only word. The word otherwise.
    nonisolated static func messageIsGlyph(in items: [Item]) -> Bool {
        items.contains(.follow) || items.contains(.requested)
    }

    /// Whether Message's word wears the bar's `.prominent` style (#2650): once
    /// the viewer follows, with or without the bell. Not where the profile
    /// can't be followed or isn't read yet (the owner's choice, 2026-12-02).
    /// Its glyph beside Follow or Requested never is, so the toolbar has one
    /// prominent item at a time.
    nonisolated static func messageIsProminent(for followButton: ProfileViewModel.FollowButton) -> Bool {
        followButton == .following
    }

    /// The identity UIKit matches an item by across a rebuild: by what it
    /// DOES, so Follow and Requested are one item in two states, Message
    /// stays Message as a glyph or a word, and Follow is never taken for the
    /// bell that replaces it once followed (#1678). One identifier per
    /// action (R2).
    nonisolated static func barIdentifier(for item: Item) -> String {
        switch item {
        case .follow, .requested: "profile.relation.follow"
        case .message: "profile.relation.message"
        case .bell: "profile.relation.bell"
        case .qr: "profile.relation.qr"
        }
    }

    // MARK: - The bar

    /// Hands `items` to `controller`'s toolbar, each item kept and dressed
    /// for now — Message's word prominent or not (`messageIsProminent`), the
    /// bell for `muteScopes`, enabled or not. The bar is told only when the
    /// list changed (`BarItemStore.apply`).
    func apply(
        _ items: [Item], messageProminent: Bool, muteScopes: MuteScopes, bellEnabled: Bool = true,
        to controller: UIViewController, animated: Bool
    ) {
        shownItems = items
        var bar: [UIBarButtonItem] = []
        let wide = Self.wideItem(in: items)
        let glyph = Self.messageIsGlyph(in: items)
        // Never beside a prominent Follow: the glyph is always plain.
        let message = MessageDress(glyph: glyph, prominent: messageProminent && !glyph)
        for kind in items {
            // Each in its own bubble: the zero-width fixed space, kept with
            // the item it stands before.
            let id = Self.barIdentifier(for: kind)
            if !bar.isEmpty { bar.append(toolbarStore.separator(before: id)) }
            bar.append(item(
                for: kind, wide: kind == wide, message: message, muteScopes: muteScopes, bellEnabled: bellEnabled
            ))
        }
        toolbarStore.apply(toolbar: bar, to: controller, animated: animated)
    }

    /// How Message is drawn now: its glyph or its word, and the word's
    /// prominence.
    private struct MessageDress {
        var glyph: Bool
        var prominent: Bool
    }

    /// The kept item for `kind`, dressed for now.
    private func item(
        for kind: Item, wide: Bool, message: MessageDress, muteScopes: MuteScopes, bellEnabled: Bool
    ) -> UIBarButtonItem {
        let id = Self.barIdentifier(for: kind)
        switch kind {
        case .follow, .requested:
            // One item in two states (#1668): its word and its prominence
            // change in place. It always takes the free width (`wideItem`).
            return toolbarStore.item(id) {
                let made = BarItems.stretched(id: id, title: "Follow", prominent: true) { [actions] in actions.follow() }
                made.label.accessibilityIdentifier = id
                return made.item
            } update: { item in
                BarItems.update(stretched: item, title: kind == .follow ? "Follow" : "Requested", prominent: kind == .follow)
                (item.customView as? StretchedBarLabel)?.stretches = wide
                item.customView?.accessibilityHint = kind == .requested ? "Withdraws your follow request." : nil
            }
        case .message:
            // Beside Follow or Requested: our glyph, a native icon (R1) in
            // its own bubble. Otherwise the word, a plain view in the bar's
            // bubble (`StretchedBarLabel`), taking the free width or not.
            // Two variants of one identifier: the bar morphs one into the
            // other (R3), and Follow ↔ Requested leaves it alone.
            // ⚠️ THE WORD ARRIVES IN ITS FINAL PROMINENCE: made prominent and
            // dressed before the bar gets it, so following never shows a
            // plain frame and then the tint; a kept word turns in place.
            if message.glyph {
                return toolbarStore.item(id, variant: "glyph") {
                    BarItems.icon(id: id, image: AppSymbol.message.image(), label: "Message") { [actions] in
                        actions.message()
                    }
                }
            }
            return toolbarStore.item(id, variant: "word") {
                let made = BarItems.stretched(id: id, title: "Message", prominent: message.prominent) { [actions] in
                    actions.message()
                }
                made.label.accessibilityIdentifier = id
                return made.item
            } update: { item in
                BarItems.update(stretched: item, title: "Message", prominent: message.prominent)
                (item.customView as? StretchedBarLabel)?.stretches = wide
            }
        case .bell:
            return toolbarStore.item(id) {
                BarItems.icon(id: id, image: nil, label: "Notifications", menu: UIMenu(children: [
                    UIDeferredMenuElement.uncached { [actions] completion in
                        completion(ProfileMenuBuilder.muteMenuElements(actions.muteScopes()) { scope in
                            actions.toggleMute(scope)
                        })
                    },
                ]))
            } update: { [self] item in
                // Its glyph in place (R7), written only when the scope moves
                // it; the menu reads the scopes as it opens.
                let symbol = ProfileRelationControl.bellSymbol(for: muteScopes)
                if item.image == nil || shownBellSymbol != symbol {
                    item.image = BarItems.glyph(UIImage.symbol(named: symbol))
                    shownBellSymbol = symbol
                }
                item.accessibilityValue = ProfileRelationControl.bellAccessibilityValue(for: muteScopes)
                // A handle or link route has no one to mute until its read
                // names someone else.
                if item.isEnabled != bellEnabled { item.isEnabled = bellEnabled }
            }
        case .qr:
            return toolbarStore.item(id) {
                BarItems.icon(id: id, image: UIImage.symbol(named: "core.qrcode"), label: "QR Code") { [actions] in
                    actions.qrCode()
                }
            }
        }
    }

    /// Shows the stack's toolbar for `screen` — riding the push or pop that
    /// brings it in.
    static func show(for screen: UIViewController, animated: Bool) {
        screen.navigationController?.setToolbarHidden(false, animated: animated)
    }

    /// Puts the stack's toolbar away as `screen` leaves, unless the screen
    /// taking over brings items of its own (it adopts the shared bar in its
    /// own `viewWillAppear`) — the full-screen media post has none (#2667),
    /// so the bar leaves with the pop instead of standing over the post.
    ///
    /// A back swipe let go brings the bar back as the screen slides back in
    /// (filmed: not in one frame at the cancel's end). ⚠️ AND STAYS: after a
    /// cancelled custom pop, UIKit puts the bar back to hidden as the
    /// transition completes, after the screen's `viewWillAppear` showed it
    /// (measured in `ProfilePopToolbarTests`); the completion shows it again.
    static func hide(leaving screen: UIViewController, animated: Bool) {
        guard let navigation = screen.navigationController,
              navigation.topViewController?.toolbarItems?.isEmpty ?? true
        else { return }
        navigation.setToolbarHidden(true, animated: animated)
        guard let coordinator = screen.transitionCoordinator else { return }
        coordinator.notifyWhenInteractionChanges { [weak navigation] context in
            guard context.isCancelled else { return }
            navigation?.setToolbarHidden(false, animated: true)
        }
        coordinator.animate(alongsideTransition: nil) { [weak navigation, weak screen] context in
            guard context.isCancelled, let navigation, let screen, navigation.topViewController === screen,
                  screen.toolbarItems?.isEmpty == false, navigation.isToolbarHidden else { return }
            navigation.setToolbarHidden(false, animated: false)
        }
    }

    #if DEBUG
    /// How many times the toolbar was handed its items. Tests.
    var debugWrites: Int { toolbarStore.debugWrites }
    /// The glyph the bell wears, while the toolbar shows it. Tests.
    var debugBellSymbol: String? { shownItems?.contains(.bell) == true ? shownBellSymbol : nil }
    #endif
}

extension UIViewController {
    /// The toolbar's item for `kind` (`ProfileRelationToolbar`), when it
    /// shows one — what a test and a QA probe read.
    func relationToolbarItem(_ kind: ProfileRelationToolbar.Item) -> UIBarButtonItem? {
        let id = ProfileRelationToolbar.barIdentifier(for: kind)
        return (toolbarItems ?? []).first { $0.identifier == id }
    }

    /// The item taking the toolbar's free width, its view.
    var relationToolbarWideLabel: StretchedBarLabel? {
        (toolbarItems ?? []).lazy.compactMap { $0.customView as? StretchedBarLabel }.first { $0.stretches }
    }
}
