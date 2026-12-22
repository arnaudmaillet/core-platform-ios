import CoreNavigation
import UIKit
import UploadInterface

// "Continue your post?" (#3106): a post cut short by a crash, a kill or a
// route is offered back at the top of the "+" menu, by the upload feature
// that kept it.
extension MainTabCoordinator {
    /// Keeps the menu's offer true: at launch, as posts are begun and ended,
    /// and with each change of profile.
    func followUnfinishedPost() {
        // Off the launch's own turn: the store reads its folder when built.
        Task { [weak self] in
            guard let self else { return }
            unfinishedPostObservation = container.uploadFeature.observeUnfinishedPost { [weak self] in
                self?.offerUnfinishedPost()
            }
            offerUnfinishedPost()
        }
    }

    private func offerUnfinishedPost() {
        createItem.offer(container.uploadFeature.unfinishedPost.map { post in
            CreateBarItem.UnfinishedOffer(
                detail: post.text.isEmpty ? post.itemsText : "\(post.itemsText) \u{00B7} \(post.text)",
                resume: { [weak self] in self?.continueUnfinishedPost() },
                keep: { [weak self] in self?.container.uploadFeature.keepUnfinishedPost() },
                discard: { [weak self] in
                    guard let self else { return }
                    container.uploadFeature.discardUnfinishedPost(from: tabBarController)
                }
            )
        })
    }

    private func continueUnfinishedPost() {
        Task { [weak self] in
            guard let self, tabBarController.presentedViewController == nil else { return }
            do {
                let flow = try await container.uploadFeature.continueUnfinishedPost()
                tabBarController.present(flow, animated: true)
            } catch {
                let alert = UIAlertController(
                    title: "Couldn't open your post", message: error.localizedDescription, preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                tabBarController.present(alert, animated: true)
            }
        }
    }
}
