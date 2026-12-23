import DesignSystem
import Testing
import UIKit
@testable import PostGrid

/// THE FOLLOW OVER MEDIA (#3035, bare since #3143): its word or its glyph
/// with no glass and no ground; a follow, a request as much, hides it at
/// once; it comes and goes by a fade that moves nothing; a drag begun on it
/// is its own.
@MainActor
struct AuthorFollowBareButtonTests {
    /// The button in a window, in a stack in a band — as the author line
    /// holds it — 34 pt tall at the line's priority (`.defaultHigh`).
    private static func hosted(_ button: AuthorFollowBareButton) -> (UIWindow, UIView) {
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
        let button = AuthorFollowBareButton(wording: .follow)
        button.personName = "Noah Brandt"
        button.show(.followBack, animated: false)
        #expect(!button.isHidden)
        #expect(button.face == .word("Follow"), "a follower's Follow says Follow back")
        #expect(button.configuration?.attributedTitle.map { String($0.characters) } == "Follow")
        #expect(button.configuration?.image == nil)
        #expect(button.configuration?.baseForegroundColor == AuthorFollowBareButton.ink)
        #expect(AuthorFollowBareButton.ink == Palette.brandTextOnDark)
        #expect(button.accessibilityLabel == "Follow Noah Brandt")
        #expect(button.menu == nil && !button.showsMenuAsPrimaryAction)
        button.show(.follow, animated: false)
        #expect(button.face == .word("Follow"))
    }

    /// ONE STATE (the owner, 2026-12-19): a request to a private account
    /// hides the button as a follow does — no glyph, no menu; the line under
    /// the name says "Requested" and the profile withdraws it.
    @Test func aRequestHidesTheButtonAsAFollowDoes() {
        let button = AuthorFollowBareButton(wording: .follow)
        let (window, _) = Self.hosted(button)
        defer { window.isHidden = true }
        button.show(.follow, animated: false)
        #expect(!button.isHidden)
        button.show(.requested, animated: false)
        #expect(button.isHidden, "a Requested state stayed on the line")
        #expect(button.menu == nil && !button.showsMenuAsPrimaryAction, "a menu on a button that has gone")
        #expect(AuthorFollowBareButton.face(for: .requested, wording: .follow) == nil)
        button.show(.follow, animated: false)
        #expect(!button.isHidden && button.face == .word("Follow"), "a withdrawn request did not bring Follow back")
    }

    /// A follow that needs no request, on screen: no confirmation — the
    /// button hides at once, and what waits on the fold runs in that beat
    /// (the owner, 2026-12-19).
    @Test func aFollowWithoutARequestHidesAtOnce() {
        let button = AuthorFollowBareButton(wording: .follow)
        let (window, band) = Self.hosted(button)
        defer { window.isHidden = true }
        button.show(.followBack, animated: false)
        band.layoutIfNeeded()
        var ran = 0
        let before = button.frame
        button.show(.following, animated: true)
        // ⚠️ IN PLACE (the owner, on device, 2026-12-19: it slid as it
        // went): it fades where it stands, the line unmoved, taking no touch,
        // and only then does it leave.
        #expect(button.isLeaving && button.alpha == 0, "the button did not go at once")
        #expect(button.frame == before, "the line moved the button while it faded")
        let centre = CGPoint(x: button.bounds.midX, y: button.bounds.midY)
        let hit = band.hitTest(button.convert(centre, to: band), with: nil)
        #expect(hit !== button, "a button on its way out takes a tap")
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

    /// In its slot, the line never moves for the button while it shows,
    /// and the slot goes with it.
    @Test func inItsSlotTheLineNeverMovesForTheButton() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.isHidden = false
        defer { window.isHidden = true }
        let name = UILabel()
        name.text = "Pavel Novák"
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let slot = AuthorFollowBareSlot(wording: .follow)
        let stack = UIStackView(arrangedSubviews: [name, slot])
        stack.spacing = 12
        stack.frame = CGRect(x: 0, y: 0, width: 220, height: 34)
        window.addSubview(stack)
        slot.button.heightAnchor.constraint(equalToConstant: 34).isActive = true
        slot.button.show(.follow, animated: false)
        stack.layoutIfNeeded()
        #expect(!slot.isHidden, "the slot did not come with its button")
        #expect(slot.button.frame.minX == 0 && slot.button.frame.width <= slot.frame.width)
        slot.button.show(.requested, animated: false)
        #expect(slot.isHidden, "the slot stayed on the line without its button")
        slot.button.show(.follow, animated: false)
        #expect(!slot.isHidden)
        slot.button.show(.following, animated: false)
        #expect(slot.isHidden)
    }

    // MARK: - Hermetic

    /// A touch begun on the button is its own: every drag above it — a
    /// pager's pan, a screen's dismiss pan, an edge pan, a long press —
    /// waits for its claim, which fails only as the finger lifts. Its own
    /// recognizers, the window's, a tap and a drag beside it are untouched.
    @Test func aDragBegunOnTheButtonIsNobodyElses() throws {
        let button = AuthorFollowBareButton(wording: .follow)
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

    /// NO GLASS (#3143) in either form: UIKit's plain button, in a window as
    /// off one, no effect view in it; the word keeps the frame its glass had,
    /// its own width and one inset each side.
    @Test func neitherFormWearsGlass() {
        let button = AuthorFollowBareButton(wording: .follow)
        let (window, band) = Self.hosted(button)
        defer { window.isHidden = true }
        button.show(.follow, animated: false)
        for folded in [false, true] {
            button.setFolded(folded)
            band.layoutIfNeeded()
            #expect(button.showsGlyph == folded)
            #expect(!Self.allSubviews(of: button).contains { $0 is UIVisualEffectView }, "folded \(folded): a glass")
            let plain = UIButton.Configuration.plain().background
            #expect(button.configuration?.background == plain, "folded \(folded): a ground")
            #expect(button.configuration?.baseForegroundColor == AuthorFollowBareButton.ink)
        }
        #expect(abs(button.bounds.width - button.bounds.height) < 0.5, "the glyph's target is not a square")
        button.setFolded(false)
        let font = UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold)
        let word = ("Follow" as NSString).size(withAttributes: [.font: font]).width
        #expect(abs(button.intrinsicContentSize.width - (word + 2 * Spacing.md)) <= 1, "\(button.intrinsicContentSize)")
    }

    /// Shown again while it fades out (a request withdrawn at once), it
    /// comes back whole, and the first fade's end does not take it away.
    @Test func shownAgainWhileItFadesItStays() {
        let button = AuthorFollowBareButton(wording: .follow)
        let (window, band) = Self.hosted(button)
        defer { window.isHidden = true }
        button.show(.follow, animated: false)
        band.layoutIfNeeded()
        let before = button.frame
        button.show(.requested, animated: true)
        #expect(button.isLeaving)
        button.show(.follow, animated: true)
        #expect(!button.isLeaving && !button.isHidden && button.alpha == 1)
        button.debugFinishLeaving()
        #expect(!button.isHidden && button.frame == before, "the first fade's end hid the button")
        // From nothing, it stands in its place at once: only its opacity runs.
        button.show(.requested, animated: false)
        button.show(.follow, animated: true)
        #expect(button.frame == before && button.layer.animation(forKey: "position") == nil, "the button slid in")
    }

    /// The touch reaches 44 pt around the 34 pt button.
    @Test func theTouchReaches44Points() {
        let button = AuthorFollowBareButton(wording: .follow)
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
