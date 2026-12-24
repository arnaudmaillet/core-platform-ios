import CoreModels
import CoreStorage
import PostGrid
import PostSurfaces
import UIKit

/// The "..." of a text post's page: its share, its bell's row (#2715), its
/// words, *Edit post* on the viewer's own (#3109), then its author. One set of
/// rows for the reader's page (`SnapFeedViewController+TextPage`) and for the
/// page a new post becomes (`TextPostComposerViewController`, #3108), so the
/// author finds the same menu on both.
@MainActor
struct TextPageMenu {
    let postID: PostID
    /// Nil until the post is known.
    let authorID: ProfileID?
    let caption: String
    /// Whether the viewer wrote it.
    let isOwn: Bool
    let commentFollows: PostCommentFollowStore?
    let share: () -> Void
    let edit: () -> Void
    let viewProfile: () -> Void

    /// `anchor`: any view of the screen the menu opens from.
    func rows(from anchor: UIView) -> [PostCardMenuAction] {
        var rows: [PostCardMenuAction] = [.share(perform: share)]
        if let bell = PostCommentNotifications.menuRow(
            postID: postID.rawValue, authorID: authorID?.rawValue, store: commentFollows, from: anchor
        ) {
            rows.append(bell)
        }
        if !caption.isEmpty { rows.append(.copyText { [caption] in UIPasteboard.general.string = caption }) }
        guard authorID != nil else { return rows }
        if isOwn { rows.append(.edit(perform: edit)) }
        rows.append(.viewProfile(perform: viewProfile))
        return rows
    }
}
