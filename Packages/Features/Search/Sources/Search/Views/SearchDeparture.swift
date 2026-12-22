import CoreNavigation
import UIKit

/// What leaving the search screen means (#3092). The pop itself is UIKit's,
/// animator included: ‹, the edge swipe, the full-surface swipe, or the whole
/// stack taken down. This only says WHEN the screen has left.
///
/// ⚠️ A SWIPE HAS LEFT NOTHING YET. While the finger is down the field stays
/// first responder, so UIKit carries the keyboard with the screen and brings
/// both back if the swipe is let go; what leaving means waits for the pop to
/// complete. A tap on ‹ cannot be taken back: the keyboard goes and the answer
/// returns at once, before the slide's first frame.
@MainActor
final class SearchDeparture {
    private let field: UITextField
    private let restoreAnswer: @MainActor () -> Void
    private let stay: @MainActor () -> Void

    /// Its pop is running, or has run: what the view model publishes is for
    /// the screen beneath, and the list slides away as it stood.
    private(set) var isLeaving = false
    private var hasLeft = false
    private var wasEditing = false
    /// Submitted from `.refine`: the answer beneath is the new one, and stays.
    var hasAskedAgain = false

    /// - Parameters:
    ///   - restoreAnswer: puts back the answer underneath, if there is one.
    ///   - stay: a swipe was let go, and the screen beneath had come into view.
    init(field: UITextField, restoreAnswer: @escaping @MainActor () -> Void, stay: @escaping @MainActor () -> Void) {
        self.field = field
        self.restoreAnswer = restoreAnswer
        self.stay = stay
    }

    /// From `viewWillDisappear`: `screen` is being popped by `pop`.
    func screenWillDisappear(_ screen: UIViewController, by pop: (any UIViewControllerTransitionCoordinator)?) {
        SearchResultsViewController.traceNavigation(
            "search popped animated=\(pop?.isAnimated == true) interactive=\(pop?.isInteractive == true) "
                + "delegate=\(screen.navigationController?.delegate.map { "\(type(of: $0))" } ?? "none")"
        )
        popBegan(interactive: pop?.isInteractive == true)
        // Strong on purpose: the stack lets go of the screen as the pop
        // completes, and the answer is put back after that.
        pop?.animate(alongsideTransition: nil) { self.popEnded(cancelled: $0.isCancelled) }
    }

    func popBegan(interactive: Bool) {
        isLeaving = true
        wasEditing = field.isFirstResponder
        if !interactive { leave() }
    }

    /// Completed, or a swipe let go: then the screen is as it was. Its text was
    /// never touched, and the field has its focus back if UIKit did not already
    /// return it.
    func popEnded(cancelled: Bool) {
        SearchResultsViewController.traceNavigation("search pop ended cancelled=\(cancelled)")
        guard cancelled else { return leave() }
        isLeaving = false
        hasLeft = false
        stay()
        if wasEditing, !field.isFirstResponder { field.becomeFirstResponder() }
    }

    private func leave() {
        guard !hasLeft else { return }
        hasLeft = true
        field.resignFirstResponder()
        if !hasAskedAgain { restoreAnswer() }
    }
}
