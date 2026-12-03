import Testing
import UIKit
@testable import DesignSystem

/// The Paste button in a code field (#2693): the owner's glyph, and a paste
/// that fills the field as typing would.
@MainActor
struct PasteButtonTests {
    @Test func theFieldWearsTheOwnersPasteGlyph() throws {
        let field = UITextField()
        field.addPasteButton()
        let button = try #require(field.rightView as? UIButton)
        #expect(field.rightViewMode == .always)
        #expect(button.accessibilityLabel == "Paste")
        #expect(button.configuration?.image?.pngData() == AppSymbol.paste.image(AppSymbol.textStyle(.body))?.pngData())
    }

    @Test func aPasteFillsTheFieldTrimmedAndSaysSo() {
        let field = UITextField()
        var changes = 0
        field.addAction(UIAction { _ in changes += 1 }, for: .editingChanged)
        let pasteboard = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: pasteboard.name) }
        pasteboard.string = "  123 456\n"
        field.paste(from: pasteboard)
        #expect(field.text == "123 456")
        #expect(changes == 1)
        pasteboard.string = "   "
        field.paste(from: pasteboard)
        #expect(field.text == "123 456", "an empty paste changed the field")
        #expect(changes == 1)
    }
}
