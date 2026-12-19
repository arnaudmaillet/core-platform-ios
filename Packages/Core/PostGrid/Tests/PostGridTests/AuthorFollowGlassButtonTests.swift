import DesignSystem
import Testing
import UIKit
@testable import PostGrid

/// THE FOLLOW OVER MEDIA (#3035, the owner on device 2026-12-19): UIKit's
/// own glass button, nothing of ours; only "Follow" is a word, Requested is
/// a glyph, a follow with no request hides it at once, and a drag begun on it
/// is its own.
@MainActor
struct AuthorFollowGlassButtonTests {
    /// The button in a window, in a stack in a band — as the author line
    /// holds it — 34 pt tall at the line's priority (`.defaultHigh`).
    private static func hosted(_ button: AuthorFollowGlassButton) -> (UIWindow, UIView) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.isHidden = false
        let stack = UIStackView(arrangedSubviews: [UIView(), button])
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        let band = UIView(frame: CGRect(x: 0, y: 40, width: 360, height: 44))
        band.addSubview(stack)
        let height = button.heightAnchor.constraint(equalToConstant: 34)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: band.leadingAnchor),
            stack.centerYAnchor.constraint(equalTo: band.centerYAnchor),
            height,
        ])
        window.addSubview(band)
        band.layoutIfNeeded()
        return (window, band)
    }

    private static func allSubviews(of view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + allSubviews(of: $0) }
    }

    /// Follow and Follow back say the one word, in the primary's text on
    /// dark.
    @Test func followIsTheOneWord() {
        let button = AuthorFollowGlassButton(wording: .follow)
        button.personName = "Noah Brandt"
        button.show(.followBack, animated: false)
        #expect(!button.isHidden)
        #expect(button.face == .word("Follow"), "a follower's Follow says Follow back")
        #expect(button.configuration?.attributedTitle.map { String($0.characters) } == "Follow")
        #expect(button.configuration?.image == nil)
        #expect(button.configuration?.baseForegroundColor == AuthorFollowGlassButton.ink)
        #expect(AuthorFollowGlassButton.ink == Palette.brandTextOnDark)
        #expect(button.accessibilityLabel == "Follow Noah Brandt")
        #expect(button.menu == nil && !button.showsMenuAsPrimaryAction)
        button.show(.follow, animated: false)
        #expect(button.face == .word("Follow"))
    }

    /// Requested is the profile-clock glyph alone, a round glass; a tap opens
    /// Cancel Request. VoiceOver still says "Requested".
    @Test func requestedIsTheClockGlyphWithItsMenu() throws {
        let button = AuthorFollowGlassButton(wording: .follow)
        let (window, _) = Self.hosted(button)
        defer { window.isHidden = true }
        button.show(.requested, animated: false)
        button.superview?.layoutIfNeeded()
        #expect(button.face == .glyph(.profileClock))
        #expect(button.configuration?.attributedTitle == nil, "Requested in words")
        // In its ink: a template glyph is drawn white on the glass.
        #expect(button.configuration?.image?.renderingMode == .alwaysOriginal)
        #expect(abs(button.bounds.height - 34) < 0.5, "the glyph's glass shrank to the glyph")
        #expect(abs(button.bounds.width - button.bounds.height) < 0.5, "the glyph's glass is not round")
        #expect(button.showsMenuAsPrimaryAction)
        let cancel = try #require(button.menu?.children.first as? UIAction)
        #expect(cancel.title == "Cancel Request")
        #expect(cancel.attributes.contains(.destructive))
        #expect(button.accessibilityLabel == "Requested")
        #expect(button.accessibilityHint == "Offers to cancel your follow request.")
    }

    /// A follow that needs no request, on screen: no confirmation — the
    /// button hides at once, and what waits on the fold runs in that beat
    /// (the owner, 2026-12-19).
    @Test func aFollowWithoutARequestHidesAtOnce() {
        let button = AuthorFollowGlassButton(wording: .follow)
        let (window, band) = Self.hosted(button)
        defer { window.isHidden = true }
        button.show(.followBack, animated: false)
        band.layoutIfNeeded()
        var ran = 0
        let before = button.frame
        button.show(.following, animated: true)
        // ⚠️ IN PLACE (the owner, on device, 2026-12-19: it slid and its
        // word stood out of its glass): the glass dematerializes where the
        // button stands, the line unmoved, and only then does it leave.
        #expect(button.isLeaving && !button.wearsGlass, "the glass did not go first")
        #expect(button.frame == before, "the line moved the button while its glass went")
        #expect(button.face.word == "Follow", "a glyph stood in for the follow")
        button.debugFinishLeaving()
        #expect(button.isHidden && !button.isLeaving, "the button stayed on the line")
        button.atFold { ran += 1 }
        #expect(ran == 1, "the line waited for a fold that never comes")
        #expect(button.accessibilityLabel == "Following")

        // Off screen as on it.
        button.show(.follow, animated: false)
        #expect(!button.isHidden)
        button.show(.following, animated: false)
        #expect(button.isHidden)
    }

    /// A request cancelled from the menu: the button turns back into Follow
    /// only once the menu is home in it (the owner, on device, 2026-12-19:
    /// the two morphs at once threw the glass over the name).
    @Test func aCancelledRequestWaitsForTheMenuToCloseBeforeItMorphs() {
        let button = AuthorFollowGlassButton(wording: .follow)
        let (window, _) = Self.hosted(button)
        defer { window.isHidden = true }
        button.show(.requested, animated: false)
        button.debugMenuWillClose()
        button.show(.follow, animated: true)
        #expect(button.offer == .requested, "the button morphed while the menu closed")
        #expect(button.face == .glyph(.profileClock))
        button.debugMenuDidClose()
        #expect(button.offer == .follow)
        #expect(button.face.word == "Follow")
        #expect(!button.isMenuClosing)
    }

    /// In its slot, the line never moves for the button (the owner, on
    /// device, 2026-12-19: back from Requested the word stood over the name
    /// and slid home): Follow → Requested → Follow keeps the name's frame
    /// and the slot's; only the glass changes inside the slot.
    @Test func inItsSlotTheLineNeverMovesForTheButton() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.isHidden = false
        defer { window.isHidden = true }
        let name = UILabel()
        name.text = "Pavel Novák"
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let slot = AuthorFollowGlassSlot(wording: .follow)
        let stack = UIStackView(arrangedSubviews: [name, slot])
        stack.spacing = 12
        stack.frame = CGRect(x: 0, y: 0, width: 220, height: 34)
        window.addSubview(stack)
        slot.button.heightAnchor.constraint(equalToConstant: 34).isActive = true
        slot.button.show(.follow, animated: false)
        stack.layoutIfNeeded()
        #expect(!slot.isHidden, "the slot did not come with its button")
        let line = (name.frame, slot.frame)
        let word = slot.button.frame.width
        slot.button.show(.requested, animated: false)
        stack.layoutIfNeeded()
        #expect(name.frame == line.0 && slot.frame == line.1, "the line moved for the glyph")
        #expect(slot.button.frame.width < word, "the round glass took the word's width")
        #expect(slot.button.frame.minX == 0, "the glass left the slot's leading edge")
        slot.button.show(.follow, animated: false)
        stack.layoutIfNeeded()
        #expect(name.frame == line.0 && slot.frame == line.1, "the line moved for the word")
        slot.button.show(.following, animated: false)
        #expect(slot.isHidden, "the slot stayed on the line without its button")
    }

    // MARK: - Hermetic

    /// A touch begun on the button is its own: every drag above it — a
    /// pager's pan, a screen's dismiss pan, an edge pan, a long press —
    /// waits for its claim, which fails only as the finger lifts. Its own
    /// recognizers, the window's, a tap and a drag beside it are untouched.
    @Test func aDragBegunOnTheButtonIsNobodyElses() throws {
        let button = AuthorFollowGlassButton(wording: .follow)
        let (window, band) = Self.hosted(button)
        defer { window.isHidden = true }
        let claim = try #require(button.gestureRecognizers?.compactMap { $0 as? TouchClaimRecognizer }.first)
        #expect(!claim.cancelsTouchesInView && !claim.delaysTouchesBegan, "the claim takes the button's touches")
        let pager = UIPanGestureRecognizer()
        band.addGestureRecognizer(pager)
        let system = UIScreenEdgePanGestureRecognizer()
        window.addGestureRecognizer(system)
        let hold = UILongPressGestureRecognizer()
        band.addGestureRecognizer(hold)
        #expect(claim.shouldBeRequiredToFail(by: pager), "the pager's pan begins on the button")
        #expect(claim.shouldBeRequiredToFail(by: hold))
        #expect(!claim.shouldBeRequiredToFail(by: system), "a recogniser on the window")
        let own = UILongPressGestureRecognizer()
        button.addGestureRecognizer(own)
        #expect(!claim.shouldBeRequiredToFail(by: own), "the button's own press")
        #expect(!claim.shouldBeRequiredToFail(by: UITapGestureRecognizer()))
        let beside = UIView()
        band.addSubview(beside)
        let besidePan = UIPanGestureRecognizer()
        beside.addGestureRecognizer(besidePan)
        #expect(!claim.shouldBeRequiredToFail(by: besidePan), "a drag beside the button waits on it")
        #expect(!claim.canPrevent(pager) && !claim.canBePrevented(by: pager), "the claim recognises")
        #expect(button.claimTouchesBegunHere() === claim, "a second claim")
    }

    /// UIKit's own glass button: a `UIButton` on `.glass()` in a window, its
    /// plain twin off one — never our `AppButton`, never a glass view of
    /// ours beside it.
    @Test func itIsUIKitsGlassButtonAndNothingOfOurs() {
        let button = AuthorFollowGlassButton(wording: .follow)
        #expect(!((button as UIButton) is AppButton))
        button.show(.follow, animated: false)
        #expect(!button.wearsGlass, "a glass made off screen")
        #expect(!Self.allSubviews(of: button).contains { $0 is UIVisualEffectView }, "a glass view of ours")
        let (window, _) = Self.hosted(button)
        defer { window.isHidden = true }
        #expect(button.wearsGlass)
        // The glass configuration, built on UIKit's `.glass()`.
        let glass = AuthorFollowGlassButton.configuration(for: button.face, glass: true)
        #expect(glass.background == UIButton.Configuration.glass().background)
        #expect(glass.background != UIButton.Configuration.plain().background)
        // UIKit resolves a configuration it applies: compare with a plain
        // `UIButton` it applied `.glass()` to, in the same window.
        var reference = UIButton.Configuration.glass()
        reference.cornerStyle = .capsule
        let system = UIButton(configuration: reference)
        window.addSubview(system)
        #expect(button.configuration?.background == system.configuration?.background, "not UIKit's glass")
        #expect(button.configuration?.cornerStyle == .capsule)
    }

    /// The touch reaches 44 pt around the 34 pt glass.
    @Test func theTouchReaches44Points() {
        let button = AuthorFollowGlassButton(wording: .follow)
        let (window, _) = Self.hosted(button)
        defer { window.isHidden = true }
        button.show(.follow, animated: false)
        button.superview?.layoutIfNeeded()
        #expect(abs(button.bounds.height - 34) < 0.5)
        #expect(button.point(inside: CGPoint(x: button.bounds.midX, y: -4.5), with: nil))
        #expect(button.point(inside: CGPoint(x: button.bounds.midX, y: 38.5), with: nil))
        #expect(!button.point(inside: CGPoint(x: button.bounds.midX, y: -6), with: nil))
    }
}
