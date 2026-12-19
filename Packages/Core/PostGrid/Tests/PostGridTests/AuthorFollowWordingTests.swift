import CoreModels
import DesignSystem
import Testing
import UIKit
@testable import PostGrid

/// THE FOLLOW BESIDE THE LINE UNDER AN AUTHOR'S NAME (#3035): worded per
/// host — "Follow" where the line says "Follows you" — and on glass over
/// media. The line itself: `AuthorContextLineTests` (CoreModels) and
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

    // MARK: - Follow over media

    /// Dark glass, its words in the primary, no ground of its own over it.
    @Test func overMediaFollowStandsOnDarkGlassInThePrimary() {
        let button = AuthorFollowButton.overMedia(size: .row, wording: .follow)
        #expect(button.wearsGlass)
        #expect(button.currentGround == nil, "a fill drawn over the glass")
        #expect(button.inkColor == AuthorFollowButton.glassInk)
        #expect(AuthorFollowButton.glassInk == Palette.tint, "the words are not the primary")
        #expect(!AuthorFollowButton(size: .row).wearsGlass, "the band's Follow lost its tinted ground")
        button.show(.requested, animated: false)
        #expect(button.content.title == "Requested")
        #expect(button.isSelected)
        #expect(button.currentGround == nil)
    }

    /// The glass is made once in a window, on the ground's rect, under the
    /// words.
    @Test func theGlassIsMadeInAWindowUnderTheWords() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.isHidden = false
        defer { window.isHidden = true }
        let button = AuthorFollowButton.overMedia(size: .row, wording: .follow)
        let glass = try #require(button.subviews.first as? UIVisualEffectView)
        #expect(glass.effect == nil, "a glass made off screen")
        button.show(.follow, animated: false)
        window.addSubview(button)
        button.frame = CGRect(x: 20, y: 20, width: 90, height: 34)
        button.layoutIfNeeded()
        let effect = try #require(glass.effect as? UIGlassEffect)
        // Plain native glass, the sound record's (owner, 2026-12-19: the
        // dark, tinted one read "trop foncé").
        #expect(effect.tintColor == nil)
        #expect(glass.overrideUserInterfaceStyle == .unspecified)
        #expect(button.subviews.first === glass, "the glass is not under the words")
        #expect(glass.frame == button.groundRect)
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
