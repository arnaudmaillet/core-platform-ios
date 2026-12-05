import UIKit

/// While the message is written, a tap anywhere else — on the sheet, or on the
/// post above it — puts the keyboard away (the owner 2026-12-05). The faces,
/// Send and the field itself keep their taps.
///
/// Armed with the keyboard (`setComposing`) and only then: the sheet cannot be
/// dismissed meanwhile (`isModalInPresentation`), so the first tap on the post
/// is the keyboard's, not the sheet's; the next one, keyboard gone, closes the
/// sheet as before.
@MainActor
final class ShareKeyboardTap: NSObject, UIGestureRecognizerDelegate {
    private unowned let sheet: ShareSheetViewController
    private lazy var recognizer: UITapGestureRecognizer = {
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        return tap
    }()

    init(sheet: ShareSheetViewController) {
        self.sheet = sheet
    }

    /// Listens on the presentation's container — the sheet and the dimmed post
    /// above it — while `armed`.
    func setArmed(_ armed: Bool) {
        sheet.isModalInPresentation = armed || sheet.isSearching
        if armed, let container = sheet.presentationController?.containerView {
            guard recognizer.view !== container else { return }
            container.addGestureRecognizer(recognizer)
        } else {
            recognizer.view?.removeGestureRecognizer(recognizer)
        }
    }

    @objc private func tapped() {
        guard sheet.sendSection.isEditingNote else { return }
        sheet.sendSection.endEditing()
    }

    // MARK: - UIGestureRecognizerDelegate

    /// Not on a control (a face, Send) nor in a text view (the field): those
    /// are taps of their own.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let current = view {
            if current is UIControl || current is UITextView { return false }
            view = current.superview
        }
        return true
    }

    /// Alongside the sheet's own recognisers and the post's.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }

    #if DEBUG
    /// Whether the tap is listening. Tests.
    var debugIsArmed: Bool { recognizer.view != nil }
    #endif
}
