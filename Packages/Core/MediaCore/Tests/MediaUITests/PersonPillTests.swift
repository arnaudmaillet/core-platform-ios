import CoreModels
import DesignSystem
import Testing
import UIKit
@testable import MediaCore
@testable import MediaUI

/// THE APP'S ONE PERSON PILL (#1277): the post toolbar, the conversation, the
/// composer and the profile bar all draw it — the name over who the person
/// is to the viewer (#3041).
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

    // MARK: - #3041: who the person is, under the name

    /// No face wears a mark (#2603): no badge, no cutout, no ring, whatever
    /// the line, and the face neither moves nor resizes.
    @Test(arguments: [AuthorContextLine.handle, .friends, .followsYou])
    func theFaceIsWholeWhateverTheRelation(_ line: AuthorContextLine) {
        let pill = Self.laidOut(PersonPill())
        let before = pill.debugGeometry.face
        pill.setContextLine(line, handle: "ada", animated: false)
        pill.layoutIfNeeded()
        #expect(!pill.drawsAnythingOnTheFace, "something on the face for \(line)")
        #expect(pill.debugGeometry.face == before, "the face moved")
    }

    /// #3035's line in the second line's place: "👥 Friends", "Follows
    /// you", "@handle" — and the name wears no mark (#3041). Nil gives the
    /// place back to the plain words (a group's subtitle).
    @Test(arguments: [
        (AuthorContextLine.friends, "Friends"),
        (.followsYou, "Follows you"),
        (.handle, "@ada"),
    ])
    func thePersonsLineStandsUnderTheName(_ line: AuthorContextLine, _ words: String) {
        let pill = Self.laidOut(PersonPill())
        pill.setContextLine(line, handle: "ada", animated: false)
        pill.layoutIfNeeded()
        #expect(pill.debugShownLines == ["Ada Lovelace", words])
        #expect(!pill.debugNameLabel.debugShowsGlyph, "the name wears a mark")
        #expect(pill.debugContextLine.debugShowsGlyph == (line == .friends))
        pill.setContextLine(nil, handle: "ada", animated: false)
        #expect(pill.debugShownLines == ["Ada Lovelace", "@ada"], "the words did not come back")
    }

    /// The name gives way first: a 60-character name at the largest text
    /// size truncates at its tail under the pill's cap, the line whole.
    @Test func aLongNameTruncatesBeforeTheLine() {
        let pill = PersonPill(ceiling: 220)
        pill.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        pill.setName(String(repeating: "Alexandra Martin ", count: 4).prefix(60).description, handle: "@alexandra")
        pill.setContextLine(.followsYou, handle: "alexandra", animated: false)
        pill.frame.size = pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        pill.layoutIfNeeded()
        #expect(pill.debugNameLabel.debugNameIsTruncated, "a 60-character name fit a 220 pt pill")
        #expect(!pill.debugContextLine.debugWordsAreTruncated, "the line gave way before the name")
        #expect(pill.bounds.width <= 220 + 0.5)
    }

    /// The relation landing on a shown pill cross-fades the line; a pill
    /// filled afresh, or off screen, draws it at once.
    @Test func theLineCrossFadesOnScreenAndDrawsAtOnceOtherwise() {
        let pill = Self.laidOut(PersonPill())
        pill.setContextLine(.handle, handle: "ada", animated: false)
        pill.setContextLine(.friends, handle: "ada", animated: true)
        #expect(!pill.debugContextLine.debugIsCrossFading, "a pill off screen faded")
        pill.setContextLine(.handle, handle: "ada", animated: false)
        let window = Self.hosted(pill)
        defer { pill.removeFromSuperview(); window.isHidden = true }
        pill.setContextLine(.followsYou, handle: "ada", animated: true)
        #expect(pill.debugContextLine.debugIsCrossFading, "the arrival was a cut")
        pill.setContextLine(.friends, handle: "ada", animated: false)
        #expect(!pill.debugContextLine.debugIsCrossFading)
        // Another person's handle is a new line, drawn at once.
        pill.setContextLine(.followsYou, handle: "ben", animated: true)
        #expect(!pill.debugContextLine.debugIsCrossFading, "a new person's line faded")
    }

    /// The line is information, never a control: no action for VoiceOver;
    /// the pill reads the name, then "friend", "follows you" or the handle
    /// (`AuthorContextLine.spoken`).
    @Test func theLineIsReadAfterTheName() {
        let pill = Self.laidOut(PersonPill())
        #expect(pill.accessibilityLabel == "Ada Lovelace, @ada")
        pill.setContextLine(.friends, handle: "ada", animated: false)
        #expect(pill.accessibilityLabel == "Ada Lovelace, friend")
        pill.setContextLine(.followsYou, handle: "ada", animated: false)
        #expect(pill.accessibilityLabel == "Ada Lovelace, follows you")
        pill.setContextLine(.handle, handle: "ada", animated: false)
        #expect(pill.accessibilityLabel == "Ada Lovelace, @ada")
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
