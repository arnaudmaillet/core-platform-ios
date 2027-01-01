import CoreModels
import PostGrid
import PostSurfaces
import UIKit

/// What the store says of a post in the reader, drawn wherever it stands: its
/// page, and its card over its comments (a text page's or the sheet's,
/// #3174). The viewer's own (#3112): what moderation imposes on it.
extension SnapFeedViewController {
    /// Posts changed: the bar's star and the card's follow the saved fact.
    func savedFactsChanged(_ changed: (PostID) -> Bool) {
        if let id = commentsSheet?.postID ?? commentsEngagedID, changed(id) {
            let saved = bookmarks.isSaved(id.rawValue)
            for stream in commentsPanel(for: id)?.streams ?? [] {
                guard let card = stream.captionCardOnScreen, card.isBookmarked != saved else { continue }
                card.isBookmarked = saved
            }
        }
        guard let id = toolbarComposer.bookmarkGlyphPostID, changed(id) else { return }
        // The post's counts move here too (a realtime tick): only a
        // changed save re-draws.
        let saved = bookmarks.isSaved(id.rawValue)
        guard SnapToolbarComposer.bookmarkSymbol(saved: saved) != toolbarComposer.drawnBookmarkSymbol else { return }
        toolbarComposer.refreshBookmarkGlyph(for: id)
    }

    /// The store said something new of `id`: its count, or its standing (a
    /// fresher read, a decision reversed).
    func postEntityChanged(_ id: PostID) {
        refreshLikeCount(for: id)
        // Its comment count, in the media page's bar (#3253).
        pageToolbar.refresh(for: id)
        for case let cell as SnapFeedCell in collectionView.visibleCells where cell.representedPostID == id {
            showStanding(on: cell)
            guard let model = modelsByID[id] else { continue }
            SnapPageFooter.showOutwardCounts(
                othersLikes: othersLikes(of: model), shareCount: viewModel.visibleShareCount(for: id),
                of: id, in: cell.chrome
            )
        }
        guard let panel = commentsPanel(for: id) else { return }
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
