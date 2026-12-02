import DesignSystem
import Testing
import UIKit
@testable import Profile
@testable import ProfileData

/// Someone else's bottom toolbar (`ProfileRelationToolbar`, #2475): its
/// items are kept by identifier and dressed in place (#2331). Moved here
/// from the profile card's tests when the card went (#2594).
@MainActor
struct ProfileRelationToolbarTests {
    private func makeToolbar() -> (ProfileRelationToolbar, HandOverRecordingScreen) {
        let toolbar = ProfileRelationToolbar(actions: .init(
            follow: {}, message: {}, qrCode: {}, muteScopes: { .none }, toggleMute: { _ in }
        ))
        return (toolbar, HandOverRecordingScreen())
    }

    private func apply(
        _ state: ProfileViewModel.FollowButton, showsBell: Bool = true,
        _ toolbar: ProfileRelationToolbar, to screen: UIViewController
    ) {
        toolbar.apply(
            ProfileRelationToolbar.items(for: state, showsBell: showsBell),
            messageProminent: ProfileRelationToolbar.messageIsProminent(for: state), muteScopes: .none,
            to: screen, animated: false
        )
    }

    /// A screen that records how Message is dressed at the moment the bar is
    /// handed its items: what the bar's first frame draws.
    final class HandOverRecordingScreen: UIViewController {
        private(set) var messageStylesAtHandOver: [UIBarButtonItem.Style] = []

        override func setToolbarItems(_ items: [UIBarButtonItem]?, animated: Bool) {
            let id = ProfileRelationToolbar.barIdentifier(for: .message)
            if let message = items?.first(where: { $0.identifier == id }) {
                messageStylesAtHandOver.append(message.style)
            }
            super.setToolbarItems(items, animated: animated)
        }
    }

    /// The identities UIKit matches items by (#1678): by what the item DOES,
    /// one per action (R2).
    @Test func theBarIdentifiersAreByFunction() {
        typealias Toolbar = ProfileRelationToolbar
        #expect(Toolbar.barIdentifier(for: .follow) == "profile.relation.follow")
        #expect(Toolbar.barIdentifier(for: .requested) == "profile.relation.follow")
        #expect(Toolbar.barIdentifier(for: .message) == "profile.relation.message")
        #expect(Toolbar.barIdentifier(for: .bell) == "profile.relation.bell")
        #expect(Toolbar.barIdentifier(for: .qr) == "profile.relation.qr")
        let kinds: [Toolbar.Item] = [.follow, .message, .bell, .qr]
        #expect(Set(kinds.map(Toolbar.barIdentifier(for:))).count == kinds.count, "two items share an identity")
    }

    /// Follow ↔ Requested changes only that item (#2331, the owner's
    /// recording): the same instances — Message and the QR untouched,
    /// Follow's word and prominence changed in place — and the bar is not
    /// handed the items again. No `UIButton` drawing its own glass (#1678).
    @Test func followToRequestedChangesOnlyThatItem() throws {
        let (toolbar, screen) = makeToolbar()
        apply(.follow, toolbar, to: screen)
        let items = try #require(screen.toolbarItems)
        #expect(items.compactMap(\.identifier) == ["profile.relation.follow", "profile.relation.message", "profile.relation.qr"])
        #expect(items.first?.style == .prominent, "the bar does not draw Follow prominent")
        #expect(!items.contains { $0.customView is UIButton }, "a button in the toolbar")
        let writes = toolbar.debugWrites

        apply(.requested, toolbar, to: screen)
        let requested = try #require(screen.toolbarItems)
        #expect(requested.elementsEqual(items, by: ===), "an item was minted anew: the bar redraws it")
        #expect(toolbar.debugWrites == writes, "the toolbar was handed its items again")
        #expect(screen.relationToolbarWideLabel?.title == "Requested")
        #expect(requested.first?.style == .plain, "Requested kept the prominent bubble")

        apply(.follow, toolbar, to: screen)
        let back = try #require(screen.toolbarItems)
        #expect(back.elementsEqual(items, by: ===))
        #expect(toolbar.debugWrites == writes, "the toolbar was handed its items again")
        #expect(screen.relationToolbarWideLabel?.title == "Follow")
        #expect(back.first?.style == .prominent)
    }

    /// Follow → followed (#2302, #2331, #2475 §5): the bell comes in where
    /// Follow was and Message's glyph becomes its word under the same
    /// identifier, taking the free width — one hand-over — while the QR is
    /// the same instance. Back to Follow, the word becomes the glyph again.
    @Test func followingTurnsMessagesGlyphIntoItsWordAndKeepsTheQR() throws {
        let (toolbar, screen) = makeToolbar()
        apply(.follow, toolbar, to: screen)
        let glyph = try #require(screen.relationToolbarItem(.message))
        let qr = try #require(screen.relationToolbarItem(.qr))
        #expect(glyph.customView == nil && glyph.image != nil, "Message is not the glyph beside Follow")
        let writes = toolbar.debugWrites

        apply(.following, toolbar, to: screen)
        let word = try #require(screen.relationToolbarItem(.message))
        #expect((word.customView as? StretchedBarLabel)?.title == "Message", "Message is not the word once followed")
        #expect(screen.relationToolbarItem(.qr) === qr, "the QR was minted anew")
        #expect(toolbar.debugWrites == writes + 1, "the bell's arrival is one hand-over")
        #expect(screen.relationToolbarWideLabel === word.customView, "Message does not take the free width")

        apply(.follow, toolbar, to: screen)
        let back = try #require(screen.relationToolbarItem(.message))
        #expect(back.customView == nil && back.image != nil, "Message kept its word beside Follow")
        #expect(screen.relationToolbarItem(.qr) === qr)
    }

    // MARK: - Message prominent once followed (#2650)

    /// One row of the toolbar's table: how Message and Follow are dressed.
    private struct Dress: Equatable {
        var messageIsWord: Bool
        var messageProminent: Bool
        var followProminent: Bool?
    }

    private func dress(of screen: UIViewController) throws -> Dress {
        let message = try #require(screen.relationToolbarItem(.message), "no Message")
        let follow = screen.relationToolbarItem(.follow)
        return Dress(
            messageIsWord: message.customView is StretchedBarLabel,
            messageProminent: message.style == .prominent,
            followProminent: follow.map { $0.style == .prominent }
        )
    }

    /// The table (#2650, the owner's choice 2026-12-02): Message's word is
    /// prominent once followed, with or without the bell, with a white word;
    /// plain where there is nothing to follow or nothing read yet; its glyph
    /// beside Follow or Requested is plain. Never two prominent items.
    @Test func messageIsProminentOnlyOnceFollowed() throws {
        let rows: [(ProfileViewModel.FollowButton, Bool, Dress)] = [
            (.follow, true, Dress(messageIsWord: false, messageProminent: false, followProminent: true)),
            (.follow, false, Dress(messageIsWord: false, messageProminent: false, followProminent: true)),
            (.requested, true, Dress(messageIsWord: false, messageProminent: false, followProminent: false)),
            (.following, true, Dress(messageIsWord: true, messageProminent: true, followProminent: nil)),
            (.following, false, Dress(messageIsWord: true, messageProminent: true, followProminent: nil)),
            (.unavailable, true, Dress(messageIsWord: true, messageProminent: false, followProminent: nil)),
            (.hidden, true, Dress(messageIsWord: true, messageProminent: false, followProminent: nil)),
        ]
        for (state, showsBell, expected) in rows {
            let (toolbar, screen) = makeToolbar()
            apply(state, showsBell: showsBell, toolbar, to: screen)
            let shown = try dress(of: screen)
            #expect(shown == expected, "\(state) bell=\(showsBell)")
            let prominent = (screen.toolbarItems ?? []).filter { $0.style == .prominent }
            #expect(prominent.count <= 1, "\(state) bell=\(showsBell): \(prominent.count) prominent items")
            if state == .following {
                let word = try #require(screen.relationToolbarItem(.message)?.customView as? StretchedBarLabel)
                #expect(word.ink == .white, "the prominent word is not white")
            }
        }
    }

    /// Follow → followed (#2650, #2331): the bell comes in where Follow was
    /// and Message's word ARRIVES prominent — the bar is never handed a plain
    /// word to tint later — while the QR keeps its instance. Unfollow (the
    /// bell's menu): Follow is prominent again, Message the plain glyph.
    @Test func followingHandsMessageOverAlreadyProminentAndUnfollowingTurnsItBack() throws {
        let (toolbar, screen) = makeToolbar()
        apply(.follow, toolbar, to: screen)
        let qr = try #require(screen.relationToolbarItem(.qr))
        #expect(screen.messageStylesAtHandOver == [.plain], "the glyph is not plain beside Follow")

        apply(.following, toolbar, to: screen)
        let word = try #require(screen.relationToolbarItem(.message))
        #expect(screen.messageStylesAtHandOver == [.plain, .prominent], "the word reached the bar plain, then tinted")
        #expect(word.style == .prominent)
        #expect(screen.relationToolbarItem(.qr) === qr, "the QR was minted anew")

        // The scopes or the lookup answer again: nothing moves.
        let writes = toolbar.debugWrites
        apply(.following, toolbar, to: screen)
        #expect(screen.relationToolbarItem(.message) === word, "the word was minted anew")
        #expect(toolbar.debugWrites == writes, "the toolbar was handed its items again")

        apply(.follow, toolbar, to: screen)
        let glyph = try #require(screen.relationToolbarItem(.message))
        #expect(glyph.customView == nil && glyph.style == .plain, "Message is not the plain glyph after unfollowing")
        #expect(screen.relationToolbarItem(.follow)?.style == .prominent, "Follow is not prominent again")
        #expect(screen.relationToolbarItem(.qr) === qr)
        #expect(screen.messageStylesAtHandOver.last == .plain)
    }

    /// The read lands on a followed profile with no bell (#2650): Message's
    /// word stays the same instance and turns prominent IN PLACE — the bar
    /// is not handed its items again, so it redraws nothing else — and back.
    @Test func theReadTurnsTheKeptWordProminentInPlace() throws {
        let (toolbar, screen) = makeToolbar()
        apply(.hidden, showsBell: false, toolbar, to: screen)
        let items = try #require(screen.toolbarItems)
        let word = try #require(screen.relationToolbarItem(.message))
        #expect(word.style == .plain, "an unread profile's Message is prominent")
        let writes = toolbar.debugWrites

        apply(.following, showsBell: false, toolbar, to: screen)
        let followed = try #require(screen.toolbarItems)
        #expect(followed.elementsEqual(items, by: ===), "an item was minted anew")
        #expect(toolbar.debugWrites == writes, "the toolbar was handed its items again")
        #expect(word.style == .prominent, "the followed profile's Message is plain")
        #expect((word.customView as? StretchedBarLabel)?.ink == .white)

        apply(.unavailable, showsBell: false, toolbar, to: screen)
        #expect(screen.relationToolbarItem(.message) === word)
        #expect(toolbar.debugWrites == writes)
        #expect(word.style == .plain, "a profile that can't be followed keeps a prominent Message")
        #expect((word.customView as? StretchedBarLabel)?.ink == .label)
    }
}
