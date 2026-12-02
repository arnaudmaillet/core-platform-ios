import DesignSystem
import Testing
import UIKit
@testable import MediaCore
@testable import MediaUI

/// THE APP'S ONE PERSON PILL (#1277): the post toolbar, the conversation, the
/// composer and the profile bar all draw it.
@MainActor
struct PersonPillTests {
    private static func laidOut(_ pill: PersonPill) -> PersonPill {
        pill.setName("Ada Lovelace", handle: "@ada")
        pill.frame.size = pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        pill.layoutIfNeeded()
        return pill
    }

    /// In a window, so a change on screen fades: the window is the test's
    /// own, hidden, taken down by the caller's `defer`.
    private static func hosted(_ pill: PersonPill) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
        window.addSubview(pill)
        pill.frame.size = pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        pill.layoutIfNeeded()
        return window
    }

    // MARK: - #2603: the friends mark after the name

    /// No face wears a mark (#2603): no badge, no cutout, no ring, whatever
    /// the relation, and the face neither moves nor resizes.
    @Test(arguments: [PersonRelationMark.none, .friends])
    func theFaceIsWholeWhateverTheRelation(_ relation: PersonRelationMark) {
        let pill = Self.laidOut(PersonPill())
        let before = pill.debugGeometry.face
        pill.setRelationMark(relation, animated: false)
        pill.layoutIfNeeded()
        #expect(!pill.drawsAnythingOnTheFace, "something on the face for \(relation)")
        #expect(pill.debugGeometry.face == before, "the face moved")
    }

    /// A friend's name carries the two people, 4 pt after it, on its line;
    /// anyone else's carries nothing.
    @Test func aFriendsNameCarriesTheGlyphAndNoOneElsesDoes() throws {
        let pill = Self.laidOut(PersonPill())
        #expect(!pill.debugNameLabel.debugShowsGlyph)
        pill.setRelationMark(.friends, animated: false)
        pill.frame.size = pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        pill.layoutIfNeeded()
        let label = pill.debugNameLabel
        #expect(label.debugShowsGlyph)
        let glyph = label.debugGlyphFrame
        #expect(glyph.minX >= label.debugNameRect.maxX + FriendsNameLabel.gap - 0.5, "the glyph is not after the name")
        #expect(glyph.maxX <= label.bounds.maxX + 0.5, "the glyph is cut: \(glyph) in \(label.bounds)")
        pill.setRelationMark(.none, animated: false)
        pill.layoutIfNeeded()
        #expect(!pill.debugNameLabel.debugShowsGlyph)
    }

    /// The glyph never truncates: a 60-character name at the largest text
    /// size gives way at its tail, under the pill's cap, the glyph whole.
    @Test func aLongNameTruncatesAndTheGlyphStaysWhole() {
        let pill = PersonPill(ceiling: 220)
        pill.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        pill.setName(String(repeating: "Alexandra Martin ", count: 4).prefix(60).description, handle: "@alexandra")
        pill.setRelationMark(.friends, animated: false)
        pill.frame.size = pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        pill.layoutIfNeeded()
        let label = pill.debugNameLabel
        #expect(label.debugNameIsTruncated, "a 60-character name fit a 220 pt pill")
        let glyph = label.debugGlyphFrame
        let image = label.debugGlyphImage?.size ?? .zero
        #expect(abs(glyph.width - image.width) < 0.5 && abs(glyph.height - image.height) < 0.5, "the glyph was squeezed")
        #expect(glyph.maxX <= label.bounds.maxX + 0.5 && glyph.minX >= label.debugNameRect.maxX, "the glyph was cut")
    }

    /// The mark fades in when the relation lands on a shown pill, and out
    /// when it goes; a pill filled afresh draws at once.
    @Test func theMarkFadesOnScreenAndDrawsAtOnceOtherwise() {
        let pill = Self.laidOut(PersonPill())
        pill.setRelationMark(.friends, animated: true)
        #expect(!pill.debugNameLabel.debugIsFading, "a pill off screen faded")
        #expect(pill.debugNameLabel.debugGlyphAlpha == 1)
        pill.setRelationMark(.none, animated: false)
        let window = Self.hosted(pill)
        defer { pill.removeFromSuperview(); window.isHidden = true }
        pill.setRelationMark(.friends, animated: true)
        #expect(pill.debugNameLabel.debugIsFading, "the arrival was a cut")
        pill.setRelationMark(.none, animated: true)
        #expect(pill.debugNameLabel.debugIsFading, "the departure was a cut")
        pill.setRelationMark(.friends, animated: false)
        #expect(!pill.debugNameLabel.debugIsFading && pill.debugNameLabel.debugGlyphAlpha == 1)
    }

    /// Over media or a plain ground, the mark wears the name's own ink at
    /// `markOpacity` (#2656): the pill never inks it.
    @Test(arguments: [true, false])
    func theMarkWearsTheNamesInk(overMedia: Bool) {
        let pill = Self.laidOut(PersonPill())
        pill.setOverMedia(overMedia)
        let label = pill.debugNameLabel
        let name = label.textColor.resolvedColor(with: label.traitCollection)
        #expect(label.debugGlyphInk == name.withAlphaComponent(name.cgColor.alpha * FriendsNameLabel.markOpacity))
    }

    /// The mark is information, never a control: no action for VoiceOver;
    /// the pill reads ", friend" after a friend's name, and nothing for
    /// anyone else.
    @Test func theMarkIsReadAfterTheName() {
        let pill = Self.laidOut(PersonPill())
        #expect(pill.accessibilityLabel == "Ada Lovelace, @ada")
        pill.setRelationMark(.friends, animated: false)
        #expect(pill.accessibilityLabel == "Ada Lovelace, friend, @ada")
        #expect(pill.accessibilityCustomActions?.isEmpty ?? true)
    }

    /// The width budget caps the pill under its ceiling, and the cold floor
    /// holds only while no person is set.
    @Test func theBudgetCapsAndTheColdFloorHoldsUntilAPerson() {
        let pill = PersonPill(ceiling: 220, coldWidth: 150)
        #expect(pill.isRedacted)
        #expect(pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width >= 150 - 0.5)
        #expect(pill.setWidthBudget(400) == false, "a budget past the ceiling changed the cap")
        #expect(pill.widthCap == 220, "the ceiling did not hold")
        #expect(pill.setWidthBudget(180))
        #expect(pill.setWidthBudget(180) == false, "an unchanged cap asked for a pass")
        pill.setName("A", handle: "")
        #expect(pill.isRedacted == false)
        #expect(pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width < 150,
                "a hydrated short name kept the cold floor")
    }

    /// Too narrow for a name, the pill is its face alone (#1924, the owner:
    /// "minimum width = avatar"): no labels, a circle the bar draws around
    /// the avatar — never the row crushing the face into an oval. Given room
    /// again, the name comes back.
    @Test func tooNarrowForANameThePillIsItsFace() {
        let pill = Self.laidOut(PersonPill(ceiling: 220))
        pill.setWidthBudget(PersonPill.faceOnlyWidth)
        #expect(pill.showsFaceOnly)
        let face = pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
        #expect(abs(face - PersonPill.faceOnlyWidth) < 0.5, "the face-only pill is \(face) wide")
        #expect(pill.accessibilityLabel?.contains("Ada Lovelace") == true, "VoiceOver lost the name")

        pill.setWidthBudget(180)
        #expect(!pill.showsFaceOnly, "the name did not come back")
        #expect(pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width > PersonPill.faceOnlyWidth + 20)
    }

    // MARK: - The initials' grey

    /// The final initials wear their own grey, apart from the avatar's
    /// ground a loading face wears (#2051), in both appearances.
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func theInitialsGreyIsNotTheAvatarsGround(_ style: UIUserInterfaceStyle) {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let plate = MonogramAvatarView.initialsPlateColor.resolvedColor(with: traits)
        let ground = Surface.avatarGround.resolvedColor(with: traits)
        #expect(plate.cgColor != ground.cgColor, "the initials' grey is the avatar's ground in \(style.rawValue)")
    }

    /// A loading face keeps the avatar's ground; only final initials change.
    @Test func onlyFinalInitialsWearTheirGrey() {
        let monogram = MonogramAvatarView(diameter: 36)
        let ground = monogram.drawnPlateColor.cgColor
        monogram.showsFinalInitials = true
        #expect(monogram.drawnPlateColor.cgColor != ground)
        monogram.showsFinalInitials = false
        #expect(monogram.drawnPlateColor.cgColor == ground)
    }
}
