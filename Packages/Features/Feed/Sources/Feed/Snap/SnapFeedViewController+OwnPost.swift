import CoreModels
import PostGrid
import PostSurfaces
import UIKit

/// The viewer's own post in the reader (#3112): what moderation imposes on it,
/// on the page and, for a text post, on its card.
extension SnapFeedViewController {
    /// The store said something new of `id`: its count, or its standing (a
    /// fresher read, a decision reversed).
    func postEntityChanged(_ id: PostID) {
        refreshLikeCount(for: id)
        for case let cell as SnapFeedCell in collectionView.visibleCells where cell.representedPostID == id {
            showStanding(on: cell)
        }
        guard isTextPage(id), let panel = textPagePanel(for: id) else { return }
        for stream in panel.streams {
            stream.captionCardOnScreen?.showStanding(viewModel.standing(of: id), of: id)
        }
    }

    /// Every page as it appears, and again when the store moves: the label for
    /// the viewer's own post, nothing for anyone else's. A text page's is its
    /// card's.
    func showStanding(on cell: SnapFeedCell) {
        guard let id = cell.representedPostID else { return }
        cell.chrome.showStanding(isTextPage(id) ? nil : viewModel.standing(of: id), of: id)
    }
}
