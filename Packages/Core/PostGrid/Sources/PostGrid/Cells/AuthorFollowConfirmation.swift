import DesignSystem
import UIKit

/// THE FOLLOW'S CONFIRMATION AND THE REQUEST'S MENU (#2419, #3035). The
/// confirmation's beat is the lists' and the text page's Follow's
/// (`AuthorFollowButton`); the media page's (`AuthorFollowGlassButton`)
/// shows none — it goes at once (the owner, 2026-12-19). What a tap on
/// Requested offers is both buttons', written once (`cancelRequestMenu`).
/// Their words and VoiceOver labels are the offer's
/// (`AuthorFollowOffer+Button`).
///
/// The confirmation: a follow made from the button's own invitation, seen
/// on screen, shows for `AuthorFollowOffer.confirmationDuration`, then the
/// button folds; what a host asked to run at the fold (`atFold`) runs then
/// — "Follows you" becomes "Friends" in the same beat. A confirmation that
/// gives way (Requested, an unfollow, a reuse) runs that work at once.
@MainActor
final class AuthorFollowConfirmation {
    /// Whether the confirmation is on show, waiting for its fold.
    private(set) var isConfirming = false
    private var timer: LoadingTimer?
    /// The button's fold, told whether it is seen (false from `foldNow`).
    private var folds: (@MainActor (_ seen: Bool) -> Void)?
    /// What runs as the button settles: the host's line changing in the
    /// fold's beat.
    private var afterFold: (@MainActor () -> Void)?

    /// Runs `work` as the button settles: now, or — while the confirmation
    /// shows — as the button folds. A later call replaces an earlier one
    /// still waiting.
    func atFold(_ work: @escaping @MainActor () -> Void) {
        guard isConfirming else {
            afterFold = nil
            return work()
        }
        afterFold = work
    }

    /// The confirmation starts: `folds` runs after the offer's duration on
    /// `clock`, then what waited for it.
    func begin(on clock: LoadingClock, folds: @escaping @MainActor (_ seen: Bool) -> Void) {
        isConfirming = true
        self.folds = folds
        timer = clock.schedule(AuthorFollowOffer.confirmationDuration) { [weak self] in
            self?.fold(seen: true)
        }
    }

    /// A confirmation given way: no fold, and what waited for it runs now.
    func cancel() {
        timer?.cancel()
        timer = nil
        folds = nil
        isConfirming = false
        runAfterFold()
    }

    /// The fold, now and unseen, if one waits. Tests.
    func foldNow() {
        guard timer != nil else { return }
        timer?.cancel()
        fold(seen: false)
    }

    private func fold(seen: Bool) {
        let work = folds
        timer = nil
        folds = nil
        isConfirming = false
        work?(seen)
        runAfterFold()
    }

    private func runAfterFold() {
        let work = afterFold
        afterFold = nil
        work?()
    }
}

extension AuthorFollowOffer {
    /// Requested's menu (#2419): a tap opens it — the menu is the button's
    /// primary action, so no frame shows the press alone — and it offers to
    /// cancel the request.
    @MainActor
    static func cancelRequestMenu(_ cancel: @escaping @MainActor () -> Void) -> UIMenu {
        let action = UIAction(
            title: "Cancel Request", image: AppSymbol.closeMark.image(role: .control), attributes: .destructive
        ) { _ in cancel() }
        return UIMenu(children: [action])
    }
}
