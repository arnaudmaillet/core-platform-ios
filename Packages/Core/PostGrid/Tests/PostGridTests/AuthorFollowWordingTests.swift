import CoreModels
import DesignSystem
import Testing
import UIKit
@testable import PostGrid

/// THE FOLLOW BESIDE THE LINE UNDER AN AUTHOR'S NAME (#3035): worded per
/// host — "Follow" where the line says "Follows you" (over media, a badge:
/// `SnapAuthorFollowBadgeTests` in Feed). The line itself: `AuthorContextLineTests` (CoreModels) and
/// `AuthorContextLineViewTests` (MediaUI), since #3041.
@MainActor
struct AuthorFollowWordingTests {
    // MARK: - Follow, worded per host

    /// "Follow back" is the offer's own words; a host whose line says
    /// "Follows you" says "Follow". Requested is the same everywhere.
    @Test func followBackIsWordedPerHost() {
        #expect(AuthorFollowOffer.followBack.buttonTitle == "Follow back", "the offer's title changed for everyone")
        #expect(AuthorFollowOffer.followBack.buttonTitle(.offer) == "Follow back")
        #expect(AuthorFollowOffer.followBack.buttonTitle(.follow) == "Follow")
        #expect(AuthorFollowOffer.follow.buttonTitle(.follow) == "Follow")
        #expect(AuthorFollowOffer.requested.buttonTitle(.follow) == "Requested")
        #expect(AuthorFollowOffer.following.buttonTitle(.follow) == nil)
        // Where the line says "Requested", no Requested button (2026-12-19).
        #expect(!AuthorFollowOffer.requested.showsButton(wording: .follow), "a Requested button where the line says it")
        #expect(AuthorFollowOffer.requested.showsButton(wording: .offer), "the caption row lost its Requested")
        #expect(AuthorFollowOffer.follow.showsButton(wording: .follow) && AuthorFollowOffer.followBack.showsButton(wording: .follow))
    }

    @Test func theButtonSaysItsHostsWord() {
        let caption = AuthorFollowButton(size: .compact)
        caption.personName = "Noah Brandt"
        caption.show(.followBack, animated: false)
        #expect(caption.content.title == "Follow back", "the caption row lost its Follow back")
        #expect(caption.accessibilityLabel == "Follow Noah Brandt back")

        let line = AuthorFollowButton(wording: .follow)
        line.personName = "Noah Brandt"
        line.show(.followBack, animated: false)
        #expect(line.content.title == "Follow")
        #expect(line.accessibilityLabel == "Follow Noah Brandt")
    }

    // MARK: - The fold's beat

    /// What waits on the fold runs as "✓ Following" folds: at once when
    /// nothing confirms, at the fold otherwise, and at once when the
    /// confirmation gives way.
    @Test func workWaitsForTheFold() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.isHidden = false
        defer { window.isHidden = true }
        let button = AuthorFollowButton(wording: .follow)
        let host = UIStackView(arrangedSubviews: [button])
        let band = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 40))
        band.addSubview(host)
        window.addSubview(band)
        let clock = ManualLoadingClock()
        button.loadClock = clock.clock
        var ran = 0
        button.atFold { ran += 1 }
        #expect(ran == 1, "nothing confirmed, yet the work waited")

        button.show(.followBack, animated: false)
        band.layoutIfNeeded()
        button.show(.following, animated: true)
        #expect(button.isConfirming)
        button.atFold { ran += 1 }
        #expect(ran == 1, "the line changed before the fold")
        clock.advance(AuthorFollowButton.confirmationDuration + 0.1)
        #expect(ran == 2, "the line never changed at the fold")

        button.show(.follow, animated: false)
        button.show(.following, animated: true)
        button.atFold { ran += 1 }
        button.show(.requested, animated: true)
        #expect(ran == 3, "the work was lost when the confirmation gave way")
    }
}
