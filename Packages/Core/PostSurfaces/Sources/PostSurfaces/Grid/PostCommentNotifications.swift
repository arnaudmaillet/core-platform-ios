import CoreStorage
import DesignSystem
import PostGrid
import UIKit

/// A post's "new comments" switch, said the same way wherever it is flipped
/// (#2715): the text page's bell, a card's ⋯, the media page's share sheet.
/// The state is the store's (`PostCommentFollowStore`), one per post; this
/// is the words.
///
/// - **A tap** changes the state at once (every bell and menu hears the
///   store) and says so once the server has answered: "You'll be notified
///   of new comments" or "Notifications off for this post". A refusal takes
///   the change back, with an error toast.
/// - **A comment** turns the bell on, unless the viewer turned it off on that
///   post, and says so once, with "Turn off".
@MainActor
public enum PostCommentNotifications {
    static let turnedOn = "You'll be notified of new comments"
    static let turnedOff = "Notifications off for this post"
    /// What VoiceOver calls the bell.
    public static let accessibilityLabel = "Notify me of new comments"

    /// The bell's glyph for a state: a control's, outline at rest and filled
    /// when on (#2777, asked by role).
    public static func symbol(isOn: Bool) -> AppSymbol { AppSymbol.bell.shape(role: .control, isOn: isOn) }

    /// The menus' row for `postID` (`PostCardMenuAction.commentNotifications`),
    /// or nil where the viewer can follow nothing (a guest).
    public static func menuRow(
        postID: String, authorID: String?, store: PostCommentFollowStore?, from anchor: UIView
    ) -> PostCardMenuAction? {
        guard let store, store.appliesToViewer else { return nil }
        let isOn = store.isFollowing(postID, authorID: authorID)
        return .commentNotifications(isOn: isOn) { [weak anchor] in
            set(!isOn, postID: postID, in: store, from: anchor.flatMap(PostMenuRows.screen(of:)))
        }
    }

    /// Sets the state, and says what happened from `screen`.
    @discardableResult
    public static func set(
        _ isOn: Bool, postID: String, in store: PostCommentFollowStore, from screen: UIViewController?
    ) -> Task<Bool, Never> {
        Task { @MainActor [weak screen] in
            let landed = await store.setFollowing(isOn, postID: postID)
            guard let screen else { return landed }
            if landed {
                Feedback.success(
                    isOn ? turnedOn : turnedOff,
                    // A toast's glyph is a mark: filled (#2777).
                    symbol: (isOn ? AppSymbol.bell : .bellSlash).name(role: .mark),
                    from: screen, id: "post-comment-notifications"
                )
            } else {
                Feedback.failure(
                    isOn ? "Couldn't turn on notifications" : "Couldn't turn off notifications",
                    from: screen, id: "post-comment-notifications"
                )
            }
            return landed
        }
    }

    /// The viewer commented on `postID`: the bell turns on unless they turned
    /// it off there, and the toast says so once, with "Turn off".
    @discardableResult
    public static func didComment(
        on postID: String, authorID: String?, store: PostCommentFollowStore?, from screen: UIViewController?
    ) -> Task<PostCommentFollowStore.CommentOutcome, Never>? {
        guard let store, store.appliesToViewer else { return nil }
        return Task { @MainActor [weak screen] in
            let outcome = await store.didComment(on: postID, authorID: authorID)
            guard outcome == .turnedOn, let screen else { return outcome }
            Feedback.success(
                turnedOn, symbol: AppSymbol.bell.name(role: .mark), from: screen,
                action: ToastView.Action("Turn off") { [weak screen] in
                    set(false, postID: postID, in: store, from: screen)
                },
                id: "post-comment-notifications"
            )
            return outcome
        }
    }
}
