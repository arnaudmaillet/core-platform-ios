import CoreModels
import DesignSystem
import Testing
import UIKit
@testable import EmoteKit

/// The form's lines with emotes in them (#3185): the shared field's height and
/// placeholder, the caption's words.
@MainActor
struct EmoteFormFieldTests {
    private func caption() throws -> (FormField, EmoteFormLines) {
        let field = FormField.emotes(.init(
            kind: .lines(minimum: 4, maximum: 10), name: "Caption", placeholder: "Write a caption", ground: .row
        ))
        field.frame = CGRect(x: 0, y: 0, width: 320, height: 0)
        field.frame.size.height = field.systemLayoutSizeFitting(
            CGSize(width: 320, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        field.layoutIfNeeded()
        return (field, try #require(Self.lines(in: field)))
    }

    private static func lines(in view: UIView) -> EmoteFormLines? {
        if let lines = view as? EmoteFormLines { return lines }
        return view.subviews.lazy.compactMap { Self.lines(in: $0) }.first
    }

    /// The link is what is sent; the field shows the handle.
    @Test func itsTextIsTheCaptionAsItIsSent() throws {
        let (field, lines) = try caption()
        let link = MentionedPerson(handle: "ann", profileID: ProfileID("prof-9")).link
        field.text = "With \(link)"
        #expect(lines.plainText == "With @ann")
        #expect(field.text == "With \(link)")
        var told: [String] = []
        field.onChange = { told.append($0) }
        lines.plainText = "Still with @ann"
        lines.delegate?.textViewDidChange?(lines)
        #expect(told == ["Still with \(link)"])
    }

    @Test func anEmoteIsOneCharacterOfTheFieldAndItsOwnInTheText() throws {
        let (field, lines) = try caption()
        field.text = "Cold \u{1F976}"
        #expect(field.text == "Cold \u{1F976}")
        #expect(lines.textStorage.length == 6)
    }

    /// The smiley is the panel's own button, in the field's corner.
    @Test func thePanelsButtonStandsInTheCorner() throws {
        let (field, lines) = try caption()
        let toggle = lines.keyboard.toggleButton
        #expect(toggle.isDescendant(of: field))
        #expect(toggle.frame.maxX == lines.frame.maxX)
        #expect(lines.textContainerInset.right == toggle.frame.width)
        #expect(!lines.isScrollEnabled)
    }

    /// The screen shows the keyboard's buttons itself (#3272): none in the
    /// field, and the words have its whole width.
    @Test func aFieldCanLeaveItsButtonsToTheScreen() throws {
        let (field, keyboard) = FormField.emotesWithKeyboard(.init(
            kind: .lines(minimum: 1), name: "Your post", placeholder: "Write", ground: .page
        ))
        field.frame = CGRect(x: 0, y: 0, width: 320, height: 200)
        field.layoutIfNeeded()
        let lines = try #require(Self.lines(in: field))
        #expect(lines.keyboard === keyboard && !keyboard.toggleButton.isDescendant(of: field))
        #expect(lines.textContainerInset.right == 0)
    }

    /// @ opens a word of its own, wherever the writing stopped.
    @Test(arguments: [("", "@"), ("With", "With @"), ("With ", "With @")])
    func naming(_ before: String, _ after: String) throws {
        let (field, lines) = try caption()
        field.text = before
        lines.keyboard.startMention()
        #expect(lines.plainText == after)
    }
}
