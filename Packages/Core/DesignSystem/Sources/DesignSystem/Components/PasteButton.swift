import UIKit

/// A Paste button in a field the viewer pastes a code into (#2693, the
/// owner's choice, 2026-12-03): the owner's paste glyph (`AppSymbol.paste`)
/// at the field's trailing end. A tap puts the pasteboard's text in the field,
/// trimmed, and tells the field's listeners as typing would
/// (`.editingChanged`). iOS asks the viewer once to allow the paste.
public extension UITextField {
    /// Adds the button as the field's right view, always shown.
    func addPasteButton(accessibilityLabel: String = "Paste") {
        rightView = makePasteButton(accessibilityLabel: accessibilityLabel)
        rightViewMode = .always
    }

    /// The button alone, for a field that places it itself (`FormField`).
    internal func makePasteButton(accessibilityLabel: String = "Paste") -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.image = AppSymbol.paste.image(AppSymbol.textStyle(.body))
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 10)
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = accessibilityLabel
        button.addAction(UIAction { [weak self] _ in self?.paste(from: .general) }, for: .primaryActionTriggered)
        return button
    }

    /// Puts `pasteboard`'s text in the field, trimmed, as typing would; an
    /// empty pasteboard leaves the field as it is.
    func paste(from pasteboard: UIPasteboard) {
        guard let pasted = pasteboard.string?.trimmingCharacters(in: .whitespacesAndNewlines), !pasted.isEmpty else { return }
        text = pasted
        sendActions(for: .editingChanged)
    }
}
