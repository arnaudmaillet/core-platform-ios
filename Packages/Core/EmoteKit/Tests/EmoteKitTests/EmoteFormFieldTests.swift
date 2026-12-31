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
}
