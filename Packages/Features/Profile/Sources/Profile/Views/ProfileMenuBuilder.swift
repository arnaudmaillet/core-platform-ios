import DesignSystem
import MapsInterface
import PostGrid
import ProfileData
import UIKit

/// Builds the profile screen's menus from plain inputs (#846): the see-more
/// menu, its map favourite row, the mute bell's menu, and a gallery card's
/// "..." rows.
///
/// Every input is a value the controller reads off the view model at OPEN time
/// (the menus are deferred, uncached elements), and every action is a handler
/// the controller hands in — presenting a sheet, confirming a block, toggling a
/// rail. So which rows exist, in what order, ticked or not, is decided here
/// and tested here, without a view controller.
@MainActor
enum ProfileMenuBuilder {
    // MARK: - See-more menu

    /// What the see-more menu depends on, read when it opens.
    struct MoreMenuState: Equatable {
        /// Sharing needs a loaded handle (`ProfileViewModel.shareCard`).
        var canShare: Bool
        var mapPin: ProfileViewModel.MapPinButton
        /// Someone else's profile, once the relationship says so
        /// (`ProfileViewModel.canModerate`).
        var canModerate: Bool
        /// A guest: no account to block or restrict from.
        var isGuest: Bool
        var canRestrict: Bool
        var isRestricted: Bool
        var isBlocked: Bool
        /// The own profile with a viewing history to clear (#1344).
        var canClearHistory = false
        /// Someone else's profile the viewer follows: Unfollow leads the
        /// menu (#2302) — Following has left the row.
        var isFollowing = false
        /// The viewer's own profile: its QR code is a row here (#2475) — the
        /// header's QR bubble went with the action row. Someone else's QR
        /// stays in their bottom toolbar.
        var showsQRCode = false
    }

    /// What the see-more menu's rows do.
    struct MoreMenuHandlers {
        var share: () -> Void
        var copyLink: () -> Void
        var toggleMapFavorite: () -> Void
        var report: () -> Void
        var toggleRestrict: () -> Void
        var unblock: () -> Void
        var confirmBlock: () -> Void
        var clearHistory: () -> Void = {}
        var unfollow: () -> Void = {}
        var qrCode: () -> Void = {}
    }

    static func moreMenuElements(_ state: MoreMenuState, handlers: MoreMenuHandlers) -> [UIMenuElement] {
        var groups: [UIMenuElement] = []
        // ⚠️ UNFOLLOW LEADS, ONCE FOLLOWED (#2302, the owner 2026-11-11): the
        // header's Following became the bell, so the way back out of a follow
        // is here, first and red (#1562). Withdrawing a request stays on
        // Requested.
        if state.isFollowing {
            groups.append(UIMenu(options: .displayInline, children: [UIAction(
                title: "Unfollow",
                image: UIImage.symbol(named: "core.unfollow"),
                attributes: .destructive
            ) { _ in handlers.unfollow() }]))
        }
        // Sharing needs a loaded handle; until then the menu is honestly empty
        // rather than offering an action that would no-op.
        if state.canShare {
            var rows = [
                UIAction(title: "Share", image: UIImage.symbol(named: PostActionSymbol.share)) { _ in
                    handlers.share()
                },
                UIAction(title: "Copy Link", image: UIImage.symbol(named: "core.link")) { _ in
                    handlers.copyLink()
                }
            ]
            // The own profile's QR code (#2475): the header's bubble went
            // with its action row; the sheet is the share sheet's card.
            if state.showsQRCode {
                rows.append(UIAction(title: "QR Code", image: UIImage.symbol(named: "core.qrcode")) { _ in handlers.qrCode() })
            }
            groups.append(UIMenu(options: .displayInline, children: rows))
        }
        // The History tab's "clear all" (#1344, the owner 2026-10-17): the
        // page has no header of its own, and the profile's menu is the
        // owner's.
        if state.canClearHistory {
            groups.append(UIMenu(options: .displayInline, children: [UIAction(
                title: "Clear History",
                image: UIImage.symbol(named: "core.history.clear"),
                attributes: .destructive
            ) { _ in handlers.clearHistory() }]))
        }
        // The map's favourites (#689, #2703), where the star beside Message
        // used to be.
        if let map = mapFavoriteAction(state.mapPin, onToggle: handlers.toggleMapFavorite) {
            groups.append(UIMenu(options: .displayInline, children: [map]))
        }
        // Own profile (and the pre-relationship window) offers no moderation:
        // you cannot block or report yourself, and guessing is worse than
        // waiting — the menu is rebuilt on the next open either way.
        guard state.canModerate else { return groups }

        let report = UIAction(
            title: "Report",
            image: AppSymbol.reportFlag.image(role: .control),
            attributes: .destructive
        ) { _ in handlers.report() }
        // A guest can report (anyone may flag illegal content, DSA Art. 16)
        // but has no account to block from.
        if state.isGuest {
            groups.append(UIMenu(options: .displayInline, children: [report]))
            return groups
        }

        // Mute is the bell's (#689, `muteMenuElements`), in the header's row
        // since #2302.
        if state.canRestrict {
            let restricted = state.isRestricted
            // Restrict (#416): their comments on your posts are seen only
            // by them and you.
            groups.append(UIMenu(options: .displayInline, children: [UIAction(
                title: restricted ? "Unrestrict" : "Restrict",
                image: (restricted ? AppSymbol.profileCheck : .unfollow).image(role: .control)
            ) { _ in handlers.toggleRestrict() }]))
        }

        let blocked = state.isBlocked
        groups.append(UIMenu(options: .displayInline, children: [
            UIAction(
                title: blocked ? "Unblock" : "Block",
                image: (blocked ? AppSymbol.handRaisedSlash : .handRaised).image(role: .control),
                // Unblocking is a restorative action, so it sheds the
                // destructive red that blocking earns.
                attributes: blocked ? [] : .destructive
            ) { _ in
                // Unblocking is harmless and reversible — it goes straight
                // through; blocking asks first, and asks how far it reaches.
                if blocked {
                    handlers.unblock()
                } else {
                    handlers.confirmBlock()
                }
            },
            report
        ]))
        return groups
    }

    // MARK: - Map favourites

    /// The map favourite's row: "Add to Map Favourites", or "Remove from Map
    /// Favourites" for a profile that is one.
    ///
    /// ⚠️ ONE ROW, NOT A SUBMENU (#2703, my call for the owner to confirm,
    /// 2026-12-04): the "Map" submenu's checklist (Map Dock, Following Filter,
    /// Friends Filter) chose among the map's three people rails, and the rails
    /// merged into one favourites list. With nothing to choose from, the row
    /// says what it does and closes the menu like any other action.
    ///
    /// ⚠️ A PIN, NOT A STAR (#1129): the star is the app's Save glyph (#1128),
    /// and keeping a profile on the map is a different verb. An SF Symbol,
    /// not one of the custom set: it is not a signature verb.
    ///
    /// ⚠️ IN SEE-MORE, NOT A HEADER BUTTON (#689, the owner's call
    /// 2026-10-08): only a followed profile, only when the app wired the
    /// favourites (`ProfileViewModel.MapPinButton`).
    static func mapFavoriteAction(
        _ state: ProfileViewModel.MapPinButton,
        onToggle: @escaping () -> Void
    ) -> UIAction? {
        guard case .shown(let isFavorite) = state else { return nil }
        return UIAction(
            title: mapFavoriteTitle(isFavorite: isFavorite),
            image: (isFavorite ? AppSymbol.mappinCircleSlash : .mappinCircle).image(role: .control),
            identifier: mapFavoriteIdentifier
        ) { _ in onToggle() }
    }

    /// The row's two titles: an offer, then the way back out.
    static func mapFavoriteTitle(isFavorite: Bool) -> String {
        isFavorite ? "Remove from Map Favourites" : "Add to Map Favourites"
    }

    /// The row's identity, so a test or an audit finds it in the menu.
    static let mapFavoriteIdentifier = UIAction.Identifier("profile.map.favorite")

    // MARK: - Mute bell

    /// One toggle per scope: muting is a set of quiet preferences, not one
    /// switch (backend #722). Titled "Mute", or "Muted" over a summary of
    /// what is.
    static func muteMenuElements(
        _ scopes: MuteScopes, onToggle: @escaping (MuteScope) -> Void
    ) -> [UIMenuElement] {
        [UIMenu(
            title: scopes.isEmpty ? "Mute" : "Muted",
            subtitle: scopes.isEmpty ? nil : scopes.summary,
            options: .displayInline,
            children: MuteScope.allCases.map { scope in
                UIAction(
                    title: scope.title,
                    state: scopes.contains(scope) ? .on : .off
                ) { _ in onToggle(scope) }
            }
        )]
    }

    // MARK: - Gallery card

    /// A gallery card's "..." rows.
    ///
    /// The viewer's OWN post offers what a post of one's own is for. Edit is
    /// named before it exists (its handler is empty); Delete sends the post
    /// to Recently Deleted for 30 days (#408). Anyone else's post: Report
    /// only, when the screen can file one.
    ///
    /// Unfollow is deliberately absent: this screen already centralises the
    /// relationship on the toolbar's one control, and a second way to change it
    /// — sitting on a row, worded differently, reachable while the header says
    /// the opposite — is how two truths about one relationship end up on screen
    /// at once.
    ///
    /// `heldPlace`: the post's exact place is still held back (#3104).
    static func galleryMenuActions(
        isViewerPost: Bool,
        canReport: Bool,
        heldPlace: PostCardMenuAction? = nil,
        onDelete: @escaping () -> Void,
        onReport: @escaping () -> Void
    ) -> [PostCardMenuAction] {
        if isViewerPost {
            var own: [PostCardMenuAction] = [.edit {}]
            if let heldPlace { own.append(heldPlace) }
            own.append(.delete(perform: onDelete))
            return own
        }
        guard canReport else { return [] }
        return [.report(perform: onReport)]
    }
}
