import CoreStorage
import DesignSystem
import UIKit
import UploadInterface

// The posts on their way, on the author's own profile (#3107).
extension UploadFeatureBuilder {
    public func makeOutgoingPostsCard() -> any OutgoingPostsCard {
        OutgoingPostsView(outgoing: outbox, actions: OutgoingPostActions(
            cancel: { [outbox] id in outbox.cancel(id) },
            retry: { [outbox] id in outbox.retry(id) },
            edit: { [self] id, view in edit(id, from: view) },
            delete: { [drafts] id, view in
                guard let screen = view.screen else { return }
                let removal = drafts.media.remove([id])
                Feedback.undoable(
                    "Post deleted", symbol: AppSymbol.trash.name(role: .mark), from: screen,
                    commit: { removal.commit() }, undo: { removal.undo() }
                )
            }
        ))
    }

    private func edit(_ id: String, from view: UIView) {
        guard let screen = view.screen, screen.presentedViewController == nil else { return }
        Task {
            do {
                screen.present(try await makeDraftViewController(id), animated: true)
            } catch {
                let alert = UIAlertController(
                    title: "Couldn't open this draft", message: error.localizedDescription, preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                screen.present(alert, animated: true)
            }
        }
    }
}

private extension UIView {
    /// The screen this view is on.
    var screen: UIViewController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let controller = current as? UIViewController { return controller }
            responder = current.next
        }
        return nil
    }
}
