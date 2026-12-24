import CoreModels
import PostGrid
import ProfileInterface
import UIKit

// "View" on a post its author has just published (#3108): its tile, at the top
// of Posts, opened as a tap opens it.
extension ProfileViewController: OwnPostShowing {
    func showOwnPost(_ post: PostID, unshown: @escaping @MainActor () -> Void) {
        loadViewIfNeeded()
        Task { [weak self] in
            // The tab may never have been opened: its posts are being read.
            for _ in 0..<Self.ownPostLooks {
                guard let self else { return }
                if view.window != nil, navigationController?.transitionCoordinator == nil,
                   let stream = ownPosts(from: post), let tile = stream.first {
                    guard navigationController?.topViewController === self else { return }
                    if let index = tabs.firstIndex(of: .format(.activity)), galleryPager.activePageIndex != index {
                        selectTab(at: index)
                    }
                    scrollToTopForTabReselect()
                    view.layoutIfNeeded()
                    return openGalleryPost(tile, stream: stream, showingComments: false)
                }
                try? await Task.sleep(for: Self.ownPostLook)
            }
            unshown()
        }
    }

    /// `post` and the ones after it, as Posts lists them.
    private func ownPosts(from post: PostID) -> [GalleryPost]? {
        guard case .content(let posts)? = lastGallerySnapshot?.activity,
              let index = posts.firstIndex(where: { $0.id == post }) else { return nil }
        return Array(posts[index...])
    }

    /// About 3 s.
    static let ownPostLooks = 60
    static let ownPostLook: Duration = .milliseconds(50)
}
