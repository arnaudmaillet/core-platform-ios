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
    private func makeToolbar() -> (ProfileRelationToolbar, UIViewController) {
        let toolbar = ProfileRelationToolbar(actions: .init(
            follow: {}, message: {}, qrCode: {}, muteScopes: { .none }, toggleMute: { _ in }
        ))
        return (toolbar, UIViewController())
    }

    private func apply(_ state: ProfileViewModel.FollowButton, _ toolbar: ProfileRelationToolbar, to screen: UIViewController) {
        toolbar.apply(ProfileRelationToolbar.items(for: state), muteScopes: .none, to: screen, animated: false)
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
}
