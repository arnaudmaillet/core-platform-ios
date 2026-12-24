import DesignSystem
import UIKit
import UploadInterface

// The posts published behind the app (#3107): the ring around the Profile
// tab's face while one is on its way, and a word when it is over, wherever the
// author then is. The card at the top of their posts is the profile's
// (`OutgoingPostsCard`).
extension MainTabCoordinator {
    func followOutgoingPosts() {
        // Off the launch's own turn: the outbox reads the drafts when built.
        Task { [weak self] in
            guard let self else { return }
            let outgoing = container.outgoingPosts
            outgoingPostsObservations = [
                outgoing.observePosts { [weak self] in self?.ringTheProfileTab() },
                outgoing.observeOutcomes { [weak self] outcome in self?.say(outcome) },
            ]
            ringTheProfileTab()
        }
    }

    private func ringTheProfileTab() {
        let phases = container.outgoingPosts.posts.map(\.phase)
        // One on its way speaks first; the warning is back once it has landed.
        let share = phases.lazy.compactMap { phase -> Double? in
            switch phase {
            case .posting(let share), .waiting(let share): share
            case .failed: nil
            }
        }.first
        if let share {
            profileTab?.setOutgoing(.posting(share))
        } else {
            profileTab?.setOutgoing(phases.isEmpty ? nil : .failed)
        }
    }

    private func say(_ outcome: OutgoingPostOutcome) {
        switch outcome {
        case .waiting:
            Feedback.info("Waiting for network. Your post goes out when it's back", from: tabBarController)
        case .published(_, copyFailed: false):
            Feedback.success("Posted", symbol: AppSymbol.send.name(role: .mark), from: tabBarController)
        case .published(_, copyFailed: true):
            Feedback.warning("Posted, but the copy couldn't be saved to Photos", from: tabBarController)
        case .failed(let id):
            // The author is looking at something else: it stays longer (#1459).
            let outgoing = container.outgoingPosts
            guard outgoing.posts.first(where: { $0.id == id })?.canRetry != false else {
                // Sent again as it is, it would fail again: the card says why.
                Feedback.failure("Couldn't publish your post. See why on your profile", from: tabBarController)
                return
            }
            Feedback.failure(
                "Couldn't publish your post", from: tabBarController,
                action: ToastView.Action("Retry") { outgoing.retry(id) }, length: .long
            )
        case .cancelled:
            Feedback.info("Post cancelled. It's in your drafts", from: tabBarController)
        }
    }
}
