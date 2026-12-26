import UIKit

/// A released grab's commit, reported to UIKit once: a main-queue turn after
/// the release (#1950), or right before the end when the landing gets there
/// first.
///
/// ⚠️ THE LANDING CAN BEAT THE QUEUE. It is watched by a display link, which
/// ticks as soon as a held main thread runs again, before the queue's next
/// block; so it does inside a nested run loop. The report was then dropped,
/// and UIKit was told of an end whose commit it had never heard of.
@MainActor
final class CommitReport {
    private var owed: (any UIViewControllerContextTransitioning)?

    /// Reports `transition`'s commit on the main queue's next turn.
    func reportNextTurn(_ transition: any UIViewControllerContextTransitioning) {
        owed = transition
        DispatchQueue.main.async { [weak self] in
            guard let self, self.owed === transition else { return }
            self.reportNow()
        }
    }

    /// Reports the commit still owed, if any.
    func reportNow() {
        guard let transition = owed else { return }
        owed = nil
        transition.finishInteractiveTransition()
    }
}
