import CoreModels
import ThreadKit
import UIKit

/// A FOLLOWED POST'S NOTIFICATION LANDS ON ITS FIRST UNSEEN COMMENT (#2715):
/// "Lena Klein and 2 others commented on Wes Bramley's post" opens the text
/// page on Recent, scrolled to the comment where those three start.
///
/// The notification carries no comment id (notification.v1 names people, not
/// comments; backend#1002 asks for one), so the comment is found the way the
/// row was built: counting back from the newest top-level comment by someone
/// other than the viewer, the one that brings the row's number of people.
/// Until Recent holds that many commenters the landing waits; the reader's
/// own scroll cancels it (`readerDidScroll`).
extension PostDetailViewController {
    /// Opens on Recent and lands on the first unseen comment once Recent holds it.
    func landOnUnseenComments(newCommenters: Int) {
        guard newCommenters > 0 else { return }
        unseenLanding = newCommenters
        // The opening tab is chosen: Popular arriving later leaves Recent.
        hasChosenOpeningTab = true
        if showsPopular, isViewLoaded { showStream(.recent, animated: false) }
        landOnUnseenIfPending()
    }

    /// Lands now when Recent holds the comment the landing waits for.
    func landOnUnseenIfPending() {
        guard let people = unseenLanding, isViewLoaded,
              let id = Self.firstUnseenCommentID(
                  in: recent.latestComments, newCommenters: people, viewer: viewModel.shownIdentity?.profileID
              )
        else { return }
        unseenLanding = nil
        // After this render's apply: the row is in the list on the next turn.
        // Landed mid-list, the list scrolls (#2844, the owner 2026-12-11).
        DispatchQueue.main.async { [weak self] in
            self?.textPage.unlock(.landing)
            self?.recent.reveal(commentID: id)
        }
    }

    /// The comment a row of `newCommenters` people starts at: counting back
    /// from the newest top-level comment not by `viewer`, the one that brings
    /// the `newCommenters`th person. Nil while `newestFirst` holds fewer. Pure.
    static func firstUnseenCommentID(
        in newestFirst: [CommentDisplayModel], newCommenters: Int, viewer: ProfileID?
    ) -> String? {
        var people = Set<ProfileID>()
        for comment in newestFirst where comment.parentID == nil && comment.authorID != viewer && !comment.isHeld {
            people.insert(comment.authorID)
            if people.count == newCommenters { return comment.id }
        }
        return nil
    }
}

extension CommentStream {
    /// Scrolls `id`'s row a third of the way down the visible stream, and
    /// washes it once (`ThreadRowCell.flash`) so the eye finds it (#2715).
    /// Off the end, the stream no longer holds its rest.
    func reveal(commentID id: String) {
        collectionView.layoutIfNeeded()
        guard let path = streamDataSource?.indexPath(for: .comment(id)),
              let row = collectionView.layoutAttributesForItem(at: path) else { return }
        let insets = collectionView.adjustedContentInset
        let visible = collectionView.bounds.height - insets.top - insets.bottom
        let minY = -insets.top
        let maxY = max(minY, collectionView.contentSize.height - collectionView.bounds.height + insets.bottom)
        let y = min(max(row.frame.minY - insets.top - visible / 3, minY), maxY)
        holdsRest = y >= maxY - 0.5
        collectionView.setContentOffset(CGPoint(x: collectionView.contentOffset.x, y: y), animated: false)
        collectionView.layoutIfNeeded()
        // Longer than a quote's wash: the page has just opened, the eye is
        // still finding it (the owner 2026-12-09).
        (collectionView.cellForItem(at: path) as? ThreadRowCell)?.flash(hold: 0.8, fade: 1.0)
    }
}
