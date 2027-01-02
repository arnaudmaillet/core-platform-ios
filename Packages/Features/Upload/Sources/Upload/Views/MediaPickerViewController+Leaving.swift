import DesignSystem
import Transitions
import UIKit

// How the picker is left: its ✕, VoiceOver's escape, and a pull down from the
// top of an album (#3279), which ask the same question.
extension MediaPickerViewController {
    /// A flow's way out (#3106): what is picked is a post being made.
    struct WayOut {
        /// Whether leaving now would lose something.
        let losesWork: () -> Bool
        /// ✕: the question when there is, straight out when there is not.
        let leave: () -> Void
        /// Pulled closed, nothing to lose.
        let pulledClosed: () -> Void
    }

    /// ✕ (#1904): nothing picked, the flow closes at once; a selection is
    /// confirmed before it goes.
    func cancel() {
        if let wayOut { return wayOut.leave() }
        guard !selection.isEmpty else {
            closePresentation()
            return
        }
        let count = selection.count
        let alert = UIAlertController(
            title: count == 1 ? "Discard 1 item?" : "Discard \(count) items?",
            message: nil, preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Keep Editing", style: .cancel))
        alert.addAction(UIAlertAction(title: "Discard", style: .destructive) { [weak self] _ in
            self?.closePresentation()
        })
        present(alert, animated: true)
    }

    /// Escape (two-finger Z) is ✕'s.
    override func accessibilityPerformEscape() -> Bool {
        guard navigationItem.leftBarButtonItems?.isEmpty == false else { return false }
        cancel()
        return true
    }
}

extension MediaPickerViewController: PagePullClosing {
    var pagePull: PagePull {
        (wayOut.map { $0.losesWork() } ?? !selection.isEmpty) ? .asks : .closes
    }

    func askBeforeClosing() { cancel() }
    func pagePullDidClose() { wayOut?.pulledClosed() }
}
